package com.rebound.v2;

import static com.rebound.v2.Contracts.*;
import static org.junit.jupiter.api.Assertions.*;

import java.net.URI;
import java.net.http.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.time.Duration;
import java.util.*;
import java.util.concurrent.CompletableFuture;
import java.util.stream.Collectors;
import java.util.stream.StreamSupport;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.*;
import tools.jackson.databind.JsonNode;

/** What reaches the providers, what is kept, and what a tester gets when something goes wrong. */
@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = {
      "rebound.pack=../reviewed-data/identity-2026-12-25.json",
      "rebound.ai-enabled=true",
      "rebound.deepseek-key=mock",
      "rebound.tavily-key=mock",
      "rebound.beta-auth-enabled=true",
      "rebound.requests-per-minute=10000"
    })
@Testcontainers
class ResearchIntegrationTest {
  private static final long SEARCH_COST = 8_000;
  private static final long BUDGET = 50_000_000;

  @Container static PostgreSQLContainer<?> postgres = new PostgreSQLContainer<>("postgres:17.11");
  static MockProviders providers;

  /** Rare known names. Every test takes new ones, so that none is in the cache yet. */
  static Iterator<String> unused;

  @DynamicPropertySource
  static void properties(DynamicPropertyRegistry registry) throws Exception {
    providers = new MockProviders();
    registry.add("spring.datasource.url", postgres::getJdbcUrl);
    registry.add("spring.datasource.username", postgres::getUsername);
    registry.add("spring.datasource.password", postgres::getPassword);
    registry.add("rebound.tavily-url", () -> providers.url("/search"));
    registry.add("rebound.deepseek-url", () -> providers.url("/chat"));
    String pack = Files.readString(Path.of("../reviewed-data/identity-2026-12-25.json"));
    unused =
        Json.MAPPER.readValue(pack, Pack.class).ingredients().stream()
            .map(Ingredient::canonicalName)
            .filter(name -> name.matches("[A-Z][a-z]{6,}"))
            .skip(100) // The common ones, which some tests name.
            .iterator();
  }

  @AfterAll
  static void stop() {
    providers.stop();
  }

  @LocalServerPort int port;
  @Autowired BetaAccess beta;
  @Autowired AiGateway gateway;
  @Autowired JdbcClient db;
  final HttpClient http = HttpClient.newHttpClient();
  BetaAccess.IssuedToken tester;

  @BeforeEach
  void newTester() {
    providers.reset();
    tester = beta.issue();
    db.sql("DELETE FROM ai_budget_reservations").update();
    db.sql("DELETE FROM ai_budget").update();
  }

  static List<String> names(int count) {
    List<String> names = new ArrayList<>();
    while (names.size() < count) names.add(unused.next());
    return names;
  }

  CompletableFuture<HttpResponse<String>> send(String label, Map<String, ?> more) {
    var formula = new ResolveRequest(null, label, "serum", "leave_on", true, "US");
    var profile = new Profile("dry", List.of(), List.of());
    Map<String, Object> body = new HashMap<>(more);
    body.put("assessment", new AssessmentRequest(formula, profile, List.of("hydration"), null));
    return http.sendAsync(
        HttpRequest.newBuilder(
                URI.create("http://localhost:" + port + "/api/v1/assessments/explanation"))
            .header("Content-Type", "application/json")
            .header("Authorization", "Bearer " + tester.token())
            .POST(HttpRequest.BodyPublishers.ofString(Json.MAPPER.writeValueAsString(body)))
            .build(),
        HttpResponse.BodyHandlers.ofString());
  }

  JsonNode explain(String label) {
    return explanation(send(label, Map.of()));
  }

  static JsonNode explanation(CompletableFuture<HttpResponse<String>> pending) {
    var response = pending.join();
    assertEquals(200, response.statusCode(), response.body());
    return Json.MAPPER.readTree(response.body());
  }

  static List<String> texts(JsonNode array) {
    return StreamSupport.stream(array.spliterator(), false).map(JsonNode::asString).toList();
  }

  static List<String> explained(JsonNode explanation) {
    return StreamSupport.stream(explanation.path("claims").spliterator(), false)
        .map(claim -> claim.path("ingredient").asString())
        .toList();
  }

  int callsToday() {
    return db.sql("SELECT coalesce(sum(calls),0) FROM beta_usage WHERE token_id=:id")
        .param("id", tester.id())
        .query(Integer.class)
        .single();
  }

  int count(String table) {
    return db.sql("SELECT count(*) FROM " + table).query(Integer.class).single();
  }

  static List<String> sorted(List<String> names) {
    return names.stream().sorted().toList();
  }

  static void migrate(String version) {
    Flyway.configure()
        .dataSource(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword())
        .schemas("upgrade")
        .target(version)
        .load()
        .migrate();
  }

  void spend(long microUsd) {
    db.sql("INSERT INTO ai_budget(month,spent_micro_usd)"
            + " VALUES(date_trunc('month',now() AT TIME ZONE 'UTC')::date,:spent)")
        .param("spent", microUsd)
        .update();
  }

  @Test
  void aLongLabelIsExplainedWhenEverySourceIsCached() {
    providers.excerptLength = 3000; // Pages are cut to 1,200 characters.
    providers.pages = 2;
    List<String> names = names(40);
    for (int from = 0; from < names.size(); from += 8) {
      explain(String.join(", ", names.subList(from, from + 8)));
    }
    assertEquals(40, providers.searched.size());
    providers.research.clear();
    tester = beta.issue(); // Five requests a minute.

    JsonNode explanation = explain(String.join(", ", names));

    assertEquals("partial", explanation.path("status").asString(), explanation.toString());
    assertEquals(names.subList(0, 12), explained(explanation));
    assertEquals(names.subList(12, 40), texts(explanation.path("uncovered")));
    assertEquals(40, providers.searched.size());
    assertEquals(1, providers.research.size());
    assertTrue(providers.research.getFirst().getBytes(StandardCharsets.UTF_8).length <= 100_000);
    // Every ingredient has a page before any has two.
    List<String> pages =
        StreamSupport.stream(explanation.path("sources").spliterator(), false)
            .map(source -> source.path("title").asString())
            .toList();
    assertEquals(names, pages.subList(0, 40));
    assertTrue(pages.size() > 40 && pages.size() < 80, pages.size() + " pages");
  }

  @Test
  void testersWhoAskAtTheSameMomentBothGetAnExplanation() {
    providers.searchMillis = 1600;
    var first = send(String.join(", ", names(10)), Map.of());
    var second = send(String.join(", ", names(10)), Map.of());
    assertEquals(8, explained(explanation(first)).size());
    assertEquals(8, explained(explanation(second)).size());
    assertEquals(
        providers.searched.size(),
        db.sql("SELECT count(*) FROM ai_budget_reservations WHERE provider='tavily'")
            .query(Integer.class)
            .single());
  }

  @Test
  void slowAnswersFromTheModelDoNotHoldUpSearches() throws Exception {
    providers.chatMillis = 2000;
    List<CompletableFuture<HttpResponse<String>>> pending = new ArrayList<>();
    for (String name : names(5)) pending.add(send(name, Map.of()));
    Thread.sleep(500);
    tester = beta.issue(); // Five requests a minute.
    String name = names(1).getFirst();
    pending.add(send(name, Map.of()));
    for (int i = 0; i < 12 && !providers.searched.contains(name); i++) Thread.sleep(100);
    assertTrue(providers.searched.contains(name));
    for (var response : pending) assertEquals(1, explained(explanation(response)).size());
  }

  @Test
  void anAnswerThatStallsAfterItsHeadersIsCutOff() {
    providers.textMillis = 10_000;
    long start = System.nanoTime();
    assertThrows(
        AiGateway.Unavailable.class,
        () -> gateway.complete("", "{}", new AiRequest(Duration.ofSeconds(3))));
    assertTrue(System.nanoTime() - start < 6_000_000_000L);
  }

  @Test
  void aFailedSearchLosesOnlyItsOwnIngredient() {
    List<String> names = names(4);
    String failing = names.get(1);
    providers.failures.put(failing, 1);
    String label = String.join(", ", names);

    JsonNode partial = explain(label);
    assertEquals("partial", partial.path("status").asString(), partial.toString());
    assertEquals(3, explained(partial).size());
    assertEquals(List.of(failing), texts(partial.path("uncovered")));
    assertTrue(
        db.sql("SELECT expires_at<now()+interval '1 hour' FROM formula_knowledge WHERE revision=:id")
            .param("id", partial.path("knowledgeRevision").asString())
            .query(Boolean.class)
            .single());

    db.sql("UPDATE formula_knowledge SET expires_at=now()-interval '1 second',"
            + " content=jsonb_set(content,'{expiresAt}',to_jsonb('2026-01-01T00:00:00Z'::text))"
            + " WHERE revision=:id")
        .param("id", partial.path("knowledgeRevision").asString())
        .update();
    JsonNode complete = explain(label);
    assertEquals("available", complete.path("status").asString(), complete.toString());
    assertEquals(5, providers.searched.size()); // Only the failed search is repeated.
  }

  @Test
  void aFailedSearchIsNeverShownOrKeptAsNoEvidence() {
    List<String> names = names(2);
    providers.withoutPages.add(names.get(0));
    providers.failures.put(names.get(1), 1);
    int before = count("formula_knowledge");
    JsonNode failed = explain(String.join(", ", names));
    assertEquals("unavailable", failed.path("status").asString(), failed.toString());
    assertEquals(before, count("formula_knowledge"));
    assertEquals(
        "available", explain(names.get(1)).path("status").asString()); // It was not cached.
  }

  @Test
  void searchesDoNotAskForWholePages() {
    explain(names(1).getFirst());
    assertFalse(providers.searchRequests.getFirst().path("include_raw_content").asBoolean());
  }

  @Test
  void textThatIsNotAnIngredientIsNeitherSentNorKept() {
    String product = "Mango Glow Face Cream from Marias Kitchen";
    String address = "Distributed by Glow Haven LLC Austin TX 78701";
    JsonNode explanation =
        explain(product + ", Water, Glycolic Acid (Glow Haven), Panthenoll, " + address);

    assertEquals(List.of("Glycolic Acid", "Panthenol"), sorted(providers.searched));
    assertEquals(List.of("Glycolic Acid"), explained(explanation));
    assertEquals(
        List.of(product, "Panthenoll", address), texts(explanation.path("uncovered")));
    assertEquals("partial", explanation.path("status").asString());
    String stored =
        List.of("formula_knowledge", "ingredient_knowledge", "ai_sources").stream()
            .map(
                table ->
                    db.sql("SELECT coalesce(string_agg(content::text,''),'') FROM " + table)
                        .query(String.class)
                        .single())
            .collect(Collectors.joining());
    for (String text : List.of("Mango", "Marias", "Haven", "78701")) {
      assertFalse(providers.received().contains(text), text);
      assertFalse(stored.contains(text), text);
    }
  }

  @Test
  void otherTextInALongEntryIsNotSent() {
    String names = "Water Glycerin Niacinamide Panthenol Sodium Hyaluronate Butylene Glycol";
    String more = " Phenoxyethanol Ethylhexylglycerin Xanthan Gum Disodium EDTA Tocopherol";
    explain(names + more + " call Maria 512-555-0199");
    explain("EO Herbal Blend [Glycerin, Niacinamide, Panthenol, Sodium Hyaluronate, Squalane]");
    assertEquals(0, providers.searched.size() + providers.research.size());

    explain("Water Allantin Adenosine"); // Water does not count as other text.
    assertEquals(List.of("Adenosine", "Allantoin"), sorted(providers.searched));
  }

  @Test
  void ingredientsThatWereNotSearchedAreNotSaidToBe() {
    JsonNode explanation = explain("Mango Glow Face Cream from Marias Kitchen");
    assertEquals(List.of(), providers.searched);
    assertEquals(
        "We don't have reliable information about these ingredients yet.",
        explanation.path("summary").asString());
  }

  @Test
  void theUpgradeRemovesLabelTextThatWasKept() {
    String text = "Mango Glow Face Cream from Marias Kitchen";
    migrate("5");
    db.sql(
            "INSERT INTO upgrade.formula_knowledge(revision,cache_key,content,expires_at)"
                + " VALUES('r','k',jsonb_build_object('uncovered',jsonb_build_array(:text::text)),"
                + "now())")
        .param("text", text)
        .update();
    migrate("latest");
    assertEquals(0, count("upgrade.formula_knowledge WHERE content::text LIKE '%Mango%'"));
  }

  @Test
  void sharedResearchKeepsItsFactsWhenALabelUsesOtherNames() {
    JsonNode first = explain("Aqua, Parfum, Glycerol, Mineral Oil, Shea Butter");
    JsonNode second =
        explain("Water, Fragrance, Glycerin, Paraffinum Liquidum, Butyrospermum Parkii Butter");
    assertEquals(first.path("knowledgeRevision"), second.path("knowledgeRevision"));
    assertEquals(4, explained(first).size(), first.toString());
    assertEquals(4, explained(second).size(), second.toString());
    assertEquals("available", second.path("status").asString());
  }

  @Test
  void ingredientsThatTheAiSkipsAreListed() {
    List<String> names = names(5);
    providers.skipped.addAll(names.subList(1, 3));
    JsonNode explanation = explain("Water, " + String.join(", ", names));
    assertEquals(3, explained(explanation).size());
    assertEquals(names.subList(1, 3), texts(explanation.path("uncovered")));
    assertEquals("partial", explanation.path("status").asString());
  }

  @Test
  void aWaitingRequestTakesOverWhenTheFirstOneFails() throws Exception {
    providers.searchMillis = 1500;
    String name = names(1).getFirst();
    providers.failures.put(name, 1);
    long start = System.nanoTime();
    var first = send(name, Map.of());
    Thread.sleep(500);
    var second = send(name, Map.of());
    assertEquals("unavailable", explanation(first).path("status").asString());
    assertEquals("available", explanation(second).path("status").asString());
    assertTrue(System.nanoTime() - start < 10_000_000_000L);
    assertEquals(2, providers.searched.size());
  }

  @Test
  void aWaitingRequestSharesTheResultOfTheFirstOne() throws Exception {
    providers.searchMillis = 1500;
    String name = names(1).getFirst();
    var first = send(name, Map.of());
    Thread.sleep(500);
    var second = send(name, Map.of());
    assertEquals(
        explanation(first).path("knowledgeRevision"),
        explanation(second).path("knowledgeRevision"));
    assertEquals(1, providers.searched.size());
    assertEquals(1, providers.research.size());
  }

  @Test
  void anExplanationThatNeverReachesAProviderIsNotCounted() {
    var unknownRevision = send(names(1).getFirst(), Map.of("knowledgeRevision", "unknown")).join();
    assertEquals(400, unknownRevision.statusCode());
    spend(BUDGET);
    assertEquals(429, send(names(1).getFirst(), Map.of()).join().statusCode());
    assertEquals("", providers.received().strip().replaceAll("[\\[\\]\\s]", ""));
    assertEquals(0, callsToday());
  }

  @Test
  void anExplanationThatFailsAfterAPaidCallIsCounted() {
    String name = names(1).getFirst();
    providers.failures.put(name, 1);
    assertEquals("unavailable", explain(name).path("status").asString());
    assertEquals(1, callsToday());
  }

  @Test
  void requestsAtTheSameMomentCannotSpendMoreThanTheBudget() {
    spend(BUDGET - 5 * SEARCH_COST);
    var pending =
        List.of(
            send(String.join(", ", names(8)), Map.of()),
            send(String.join(", ", names(8)), Map.of()));
    for (var response : pending) assertEquals(429, response.join().statusCode());
    assertEquals(5, providers.searched.size());
    assertEquals(
        BUDGET,
        db.sql("SELECT reserved_micro_usd+spent_micro_usd FROM ai_budget")
            .query(Long.class)
            .single());
  }

  @Test
  void aPhotoIsNeitherReadNorCountedUnlessThatIsSwitchedOn() throws Exception {
    byte[] photo = {(byte) 0xFF, (byte) 0xD8, (byte) 0xFF, (byte) 0xE0};
    var request =
        HttpRequest.newBuilder(URI.create("http://localhost:" + port + "/api/v1/labels/read"))
            .header("Authorization", "Bearer " + tester.token());
    assertEquals(
        "{\"available\":false}",
        http.send(request.build(), HttpResponse.BodyHandlers.ofString()).body());
    request
        .header("Content-Type", "image/jpeg")
        .POST(HttpRequest.BodyPublishers.ofByteArray(photo));
    var reading = http.send(request.build(), HttpResponse.BodyHandlers.ofString());
    assertEquals(
        "unavailable", Json.MAPPER.readTree(reading.body()).path("status").asString());
    assertEquals(
        0, db.sql("SELECT count(*) FROM beta_usage WHERE kind='photo'").query(Integer.class).single());
  }
}

package com.rebound.v2;

import static com.rebound.v2.Contracts.*;
import static org.junit.jupiter.api.Assertions.*;

import java.net.URI;
import java.net.http.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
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
      "rebound.pack=../reviewed-data/identity-2026-12-23.json",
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

  /** Known one-word names. Every test takes new ones, so that none is in the cache yet. */
  static Iterator<String> unused;

  @DynamicPropertySource
  static void properties(DynamicPropertyRegistry registry) throws Exception {
    providers = new MockProviders();
    registry.add("spring.datasource.url", postgres::getJdbcUrl);
    registry.add("spring.datasource.username", postgres::getUsername);
    registry.add("spring.datasource.password", postgres::getPassword);
    registry.add("rebound.tavily-url", () -> providers.url("/search"));
    registry.add("rebound.deepseek-url", () -> providers.url("/chat"));
    String pack = Files.readString(Path.of("../reviewed-data/identity-2026-12-23.json"));
    unused =
        Json.MAPPER.readValue(pack, Pack.class).ingredients().stream()
            .map(Ingredient::canonicalName)
            .filter(name -> name.matches("[A-Z][a-z]{6,}"))
            .iterator();
  }

  @AfterAll
  static void stop() {
    providers.stop();
  }

  @LocalServerPort int port;
  @Autowired BetaAccess beta;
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

  private static List<String> sorted(List<String> names) {
    return names.stream().sorted().toList();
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

  private static void migrate(String version) {
    Flyway.configure()
        .dataSource(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword())
        .schemas("upgrade")
        .target(version)
        .load()
        .migrate();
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
}

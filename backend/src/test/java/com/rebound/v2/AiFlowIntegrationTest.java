package com.rebound.v2;

import static com.rebound.v2.Contracts.*;
import static org.junit.jupiter.api.Assertions.*;

import com.sun.net.httpserver.HttpServer;
import java.net.*;
import java.net.http.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.DefaultApplicationArguments;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.scheduling.config.ScheduledTaskHolder;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.*;
import tools.jackson.databind.json.JsonMapper;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = {
    "rebound.ai-enabled=true",
    "rebound.deepseek-key=mock", "rebound.tavily-key=mock",
    "rebound.beta-auth-enabled=true", "rebound.requests-per-minute=10000"})
@Testcontainers
@TestMethodOrder(MethodOrderer.OrderAnnotation.class)
class AiFlowIntegrationTest {
  @Container static PostgreSQLContainer<?> postgres = new PostgreSQLContainer<>("postgres:17.11");
  static final JsonMapper json = JsonMapper.builder().build();
  static final AtomicInteger searches = new AtomicInteger();
  static final AtomicInteger general = new AtomicInteger();
  static final AtomicInteger personal = new AtomicInteger();
  static final AtomicBoolean invalidCitation = new AtomicBoolean();
  static final AtomicBoolean malformedCompletion = new AtomicBoolean();
  static final AtomicBoolean unsafeSummary = new AtomicBoolean();
  static final AtomicBoolean parabenSuggestion = new AtomicBoolean();
  static final String SOURCE_TEXT = "Beta ingredient is an emollient in cosmetic formulations.";
  static final String SOURCE_URL = "https://www.cir-safety.org/example";
  static final String SOURCE_ID = Hashes.of(SOURCE_URL + "|" + Hashes.of(SOURCE_TEXT));
  static final String PARABEN_TEXT = "Methylparaben is a preservative in cosmetic formulations.";
  static final String PARABEN_ID = Hashes.of(SOURCE_URL + "|" + Hashes.of(PARABEN_TEXT));
  static final HttpServer mock = startMock();

  static HttpServer startMock() {
    try {
      HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
      server.createContext("/search", exchange -> {
        String body = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
        assertFalse(body.contains("private-marker"));
        searches.incrementAndGet();
        reply(exchange, Map.of("results", List.of(Map.of("url", SOURCE_URL,
            "title", "Beta ingredient reference",
            "content", parabenSuggestion.get() ? PARABEN_TEXT : SOURCE_TEXT))));
      });
      server.createContext("/chat", exchange -> {
        String body = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
        if (malformedCompletion.get()) {
          reply(exchange, Map.of("choices", List.of("not-an-object")));
          return;
        }
        if (parabenSuggestion.get()) {
          reply(exchange, completion(Map.of("claims", List.of(), "suggestions", List.of(Map.of(
              "tokenIndex", 0, "proposedName", "Methylparaben",
              "sourceIds", List.of(PARABEN_ID))))));
          return;
        }
        boolean isPersonal = body.contains("generalClaims");
        if (isPersonal) personal.incrementAndGet(); else general.incrementAndGet();
        String cited = !isPersonal && invalidCitation.get() ? "fabricated-source" : SOURCE_ID;
        Object generated = isPersonal
            ? Map.of("summary", unsafeSummary.get()
                    ? "This product treats acne and contains 25% active ingredient."
                    : "The listed ingredient may offer emollient properties.",
                "summarySourceIds", List.of(SOURCE_ID),
                "claims", List.of(Map.of("text", "Beta ingredient is described as an emollient.",
                    "ingredient", "Beta ingredent", "sourceIds", List.of(cited))))
            : Map.of("claims", List.of(Map.of("text", "Beta ingredient is associated with an emollient.",
                    "ingredient", "Beta ingredent", "sourceIds", List.of(cited))),
                "suggestions", List.of(Map.of("tokenIndex", 0,
                    "proposedName", "Beta ingredient", "sourceIds", List.of(cited))));
        reply(exchange, completion(generated));
      });
      server.start();
      return server;
    } catch (Exception e) { throw new RuntimeException(e); }
  }

  static Object completion(Object generated) {
    return Map.of("model", "deepseek-flash",
        "usage", Map.of("prompt_tokens", 100, "completion_tokens", 50),
        "choices", List.of(Map.of("finish_reason", "stop",
            "message", Map.of("content", json.writeValueAsString(generated)))));
  }

  static void reply(com.sun.net.httpserver.HttpExchange exchange, Object body)
      throws java.io.IOException {
    byte[] bytes = json.writeValueAsString(body).getBytes(StandardCharsets.UTF_8);
    exchange.getResponseHeaders().set("Content-Type", "application/json");
    exchange.sendResponseHeaders(200, bytes.length);
    try (var out = exchange.getResponseBody()) { out.write(bytes); }
  }

  /** The reviewed pack and "Beta ingredient": only entries close to a known name are researched. */
  static String packWithBetaIngredient() {
    try {
      Pack pack = json.readValue(
          Files.readString(Path.of("../reviewed-data/identity-2026-12-25.json")), Pack.class);
      List<Ingredient> ingredients = new ArrayList<>(pack.ingredients());
      ingredients.add(new Ingredient("beta-ingredient", "Beta ingredient", List.of(), SOURCE_URL));
      Path copy = Files.createTempFile("pack", ".json");
      copy.toFile().deleteOnExit();
      Files.writeString(copy, json.writeValueAsString(new Pack(pack.version(), ingredients,
          pack.evidence(), pack.formulas(), pack.model())));
      return copy.toString();
    } catch (java.io.IOException e) { throw new java.io.UncheckedIOException(e); }
  }

  @DynamicPropertySource
  static void properties(DynamicPropertyRegistry registry) {
    registry.add("rebound.pack", AiFlowIntegrationTest::packWithBetaIngredient);
    registry.add("spring.datasource.url", postgres::getJdbcUrl);
    registry.add("spring.datasource.username", postgres::getUsername);
    registry.add("spring.datasource.password", postgres::getPassword);
    registry.add("rebound.tavily-url", () -> "http://127.0.0.1:" + mock.getAddress().getPort() + "/search");
    registry.add("rebound.deepseek-url", () -> "http://127.0.0.1:" + mock.getAddress().getPort() + "/chat");
  }

  @AfterAll static void stop() { mock.stop(0); }

  @LocalServerPort int port;
  @Autowired BetaAccess beta;
  @Autowired JdbcClient db;
  @Autowired DataCommands commands;
  @Autowired ScheduledTaskHolder scheduled;
  final HttpClient http = HttpClient.newHttpClient();

  HttpResponse<String> post(String route, String token, Object body) throws Exception {
    return http.send(HttpRequest.newBuilder(URI.create("http://localhost:" + port + "/api/v1" + route))
        .header("Content-Type", "application/json")
        .header("Authorization", "Bearer " + token)
        .POST(HttpRequest.BodyPublishers.ofString(json.writeValueAsString(body))).build(),
        HttpResponse.BodyHandlers.ofString());
  }

  @Test @Order(1) void researchIsSharedAndProfilesStayOutOfCache() throws Exception {
    String token = beta.issue().token();
    var formula = new ResolveRequest(
        null, "Beta ingredent", "serum", "leave_on", false, "US");
    assertEquals(401, http.send(HttpRequest.newBuilder(
        URI.create("http://localhost:" + port + "/api/v1/products")).build(),
        HttpResponse.BodyHandlers.ofString()).statusCode());
    var identity = post("/formulas/identify", token, formula);
    assertEquals(200, identity.statusCode(), identity.body());
    assertEquals("Beta ingredient", json.readTree(identity.body())
        .path("suggestions").get(0).path("proposedName").asString());

    var confirmed = new ResolveRequest(
        null, "Beta ingredent", "serum", "leave_on", true, "US");
    var first = new AssessmentRequest(confirmed,
        new Profile("dry", List.of("private-marker"), List.of()),
        List.of("hydration"), null);
    var second = new AssessmentRequest(confirmed,
        new Profile("oily", List.of(), List.of()),
        List.of("hydration"), null);
    var a = post("/assessments/explanation", token, Map.of("assessment", first));
    var b = post("/assessments/explanation", token, Map.of("assessment", second));
    assertEquals(200, a.statusCode(), a.body());
    assertEquals(200, b.statusCode(), b.body());
    assertEquals("available", json.readTree(a.body()).path("status").asString());
    assertEquals(1, searches.get());
    assertEquals(1, general.get());
    assertEquals(2, personal.get());
    assertNotEquals(json.readTree(a.body()).path("explanationId"),
        json.readTree(b.body()).path("explanationId"));
    String stored = db.sql("SELECT content::text FROM formula_knowledge LIMIT 1")
        .query(String.class).single();
    assertFalse(stored.contains("private-marker"));
    assertEquals(1, db.sql("SELECT count(*) FROM formula_knowledge")
        .query(Integer.class).single());
    assertTrue(db.sql("SELECT spent_micro_usd FROM ai_budget")
        .query(Long.class).single() > 0);

    UUID id = db.sql("SELECT id FROM beta_tokens WHERE token_hash=:hash")
        .param("hash", Hashes.of(token)).query(UUID.class).single();
    beta.revoke(id);
    assertEquals(401, post("/formulas/identify", token, formula).statusCode());
  }

  @Test @Order(2) void fabricatedCitationCannotBeCached() throws Exception {
    int before = db.sql("SELECT count(*) FROM formula_knowledge").query(Integer.class).single();
    String token = beta.issue().token();
    invalidCitation.set(true);
    try {
      var formula = new ResolveRequest(
          null, "Beta ingredent, Water", "serum", "leave_on", false, "US");
      var response = post("/formulas/identify", token, formula);
      assertEquals(200, response.statusCode(), response.body());
      assertEquals("unavailable", json.readTree(response.body()).path("status").asString());
      assertEquals(before, db.sql("SELECT count(*) FROM formula_knowledge")
          .query(Integer.class).single());
    } finally {
      invalidCitation.set(false);
    }
  }

  @Test @Order(3) void malformedProviderResponseFallsBackWithoutServerError() throws Exception {
    int before = db.sql("SELECT count(*) FROM formula_knowledge").query(Integer.class).single();
    String token = beta.issue().token();
    malformedCompletion.set(true);
    try {
      var formula = new ResolveRequest(
          null, "Beta ingredent, Glycerin", "serum", "leave_on", false, "US");
      var response = post("/formulas/identify", token, formula);
      assertEquals(200, response.statusCode(), response.body());
      assertEquals("unavailable", json.readTree(response.body()).path("status").asString());
      assertEquals(before, db.sql("SELECT count(*) FROM formula_knowledge")
          .query(Integer.class).single());
    } finally {
      malformedCompletion.set(false);
    }
  }

  @Test @Order(4) void avoidanceThatOnlyACorrectionRevealsIsShown() throws Exception {
    String token = beta.issue().token();
    var formula = new ResolveRequest(
        null, "Beta ingredent, Snail Secretion Filtrate", "serum", "leave_on", true, "US");
    var assessment = new AssessmentRequest(formula,
        new Profile("dry", List.of("Beta Ingredient", "Snail Secretion Filtrate"), List.of()),
        List.of("hydration"), null);
    var response = post("/assessments/explanation", token, Map.of("assessment", assessment));
    assertEquals(200, response.statusCode(), response.body());
    var conflicts = json.readTree(response.body()).path("conflicts");
    assertEquals(1, conflicts.size()); // The label's own conflicts are in the assessment.
    assertTrue(conflicts.get(0).asString().contains("“Beta ingredent” may be a misspelling"));
  }

  @Test @Order(4) void correctionToAMemberOfAnAvoidedGroupIsShown() throws Exception {
    String token = beta.issue().token();
    parabenSuggestion.set(true);
    try {
      var formula = new ResolveRequest(
          null, "Methylparabn", "serum", "leave_on", true, "US");
      var assessment = new AssessmentRequest(formula,
          new Profile("dry", List.of("Parabens"), List.of()), List.of("hydration"), null);
      var response = post("/assessments/explanation", token, Map.of("assessment", assessment));
      assertEquals(200, response.statusCode(), response.body());
      var conflicts = json.readTree(response.body()).path("conflicts");
      assertEquals(1, conflicts.size(), response.body());
      assertTrue(conflicts.get(0).asString().contains("misspelling of “Methylparaben”"));
    } finally {
      parabenSuggestion.set(false);
    }
  }

  @Test @Order(4) void aCorrectionPointsToItsPlaceOnTheLabel() throws Exception {
    // The model is not given the first two entries, so it counts from the third.
    var formula = new ResolveRequest(
        null, "Mango Glow Face Cream, Water, Beta ingredent", "serum", "leave_on", false, "US");
    var response = post("/formulas/identify", beta.issue().token(), formula);
    assertEquals(200, response.statusCode(), response.body());
    var suggestion = json.readTree(response.body()).path("suggestions").get(0);
    assertEquals(2, suggestion.path("tokenIndex").asInt(), response.body());
    assertEquals("Beta ingredent", suggestion.path("raw").asString());
  }

  @Test @Order(5) void historicalRevisionMarksExpiredSourcesAsStale() throws Exception {
    String token = beta.issue().token();
    var formula = new ResolveRequest(
        null, "Beta ingredent", "serum", "leave_on", true, "US");
    var identity = post("/formulas/identify", token, formula);
    String revision = json.readTree(identity.body()).path("knowledgeRevision").asString();
    db.sql("UPDATE formula_knowledge SET content=jsonb_set(content,'{expiresAt}',"
            + " to_jsonb('2000-01-01T00:00:00Z'::text)),"
            + " expires_at='2000-01-01' WHERE revision=:revision")
        .param("revision", revision).update();
    var assessment = new AssessmentRequest(formula,
        new Profile("dry", List.of(), List.of()),
        List.of("hydration"), null);
    var response = post("/assessments/explanation", token,
        Map.of("assessment", assessment, "knowledgeRevision", revision));
    assertEquals(200, response.statusCode(), response.body());
    assertEquals("partial", json.readTree(response.body()).path("status").asString());
    assertEquals("stale_sources", json.readTree(response.body()).path("reason").asString());
  }

  @Test @Order(6) void unsafePersonalSummaryIsNotDisplayed() throws Exception {
    String token = beta.issue().token();
    var formula = new ResolveRequest(
        null, "Beta ingredent", "serum", "leave_on", true, "US");
    var identity = post("/formulas/identify", token, formula);
    String revision = json.readTree(identity.body()).path("knowledgeRevision").asString();
    var assessment = new AssessmentRequest(formula,
        new Profile("dry", List.of(), List.of()),
        List.of("hydration"), null);
    unsafeSummary.set(true);
    try {
      var response = post("/assessments/explanation", token,
          Map.of("assessment", assessment, "knowledgeRevision", revision));
      assertEquals(200, response.statusCode(), response.body());
      assertEquals("unavailable", json.readTree(response.body()).path("status").asString());
      assertFalse(response.body().contains("treats acne"));
    } finally {
      unsafeSummary.set(false);
    }
  }

  @Test @Order(7) void exhaustedQuotaIsRefusedWithoutBeingCharged() throws Exception {
    var formula = new ResolveRequest(
        null, "Beta ingredent", "serum", "leave_on", false, "US");

    // Cover the next period too, so a clock rollover cannot change the outcome.
    var daily = beta.issue();
    db.sql("INSERT INTO beta_usage(token_id,kind,day,calls) SELECT :id,'identify',"
            + "(now() AT TIME ZONE 'UTC')::date+d,10 FROM generate_series(0,1) d")
        .param("id", daily.id()).update();
    var refused = post("/formulas/identify", daily.token(), formula);
    assertEquals(429, refused.statusCode(), refused.body());
    assertEquals("60", refused.headers().firstValue("Retry-After").orElseThrow());
    assertEquals(20, usage("beta_usage", daily.id()));
    beta.charge(daily.id(), "explanation"); // Each kind has its own daily quota.

    var minute = beta.issue();
    db.sql("INSERT INTO beta_minute_usage(token_id,minute,calls) SELECT :id,"
            + "date_trunc('minute',now())+m*interval '1 minute',5 FROM generate_series(0,1) m")
        .param("id", minute.id()).update();
    assertThrows(BetaAccess.QuotaExceeded.class, () -> beta.charge(minute.id(), "identify"));
    assertEquals(10, usage("beta_minute_usage", minute.id()));
    assertEquals(0, usage("beta_usage", minute.id()));
  }

  private void command(String... arguments) throws Exception {
    commands.run(new DefaultApplicationArguments(arguments));
  }

  @Test @Order(8) void aTestersRecordsAreDeletedByKeyOrId() throws Exception {
    var formula = new ResolveRequest(
        null, "Beta ingredent", "serum", "leave_on", false, "US");
    var other = beta.issue();
    beta.charge(other.id(), "identify");
    for (boolean byKey : new boolean[] {true, false}) {
      var tester = beta.issue();
      beta.charge(tester.id(), "identify");
      beta.charge(tester.id(), "explanation");
      if (byKey) beta.revoke(tester.id());
      String delete = "--token=" + (byKey ? tester.token() : tester.id());
      command("--rebound.command=delete-beta-token", delete);
      assertEquals(401, post("/formulas/identify", tester.token(), formula).statusCode());
      for (String table : List.of("beta_usage", "beta_minute_usage"))
        assertEquals(0, usage(table, tester.id()));
      assertEquals(0, db.sql("SELECT count(*) FROM beta_tokens WHERE id=:id")
          .param("id", tester.id()).query(Integer.class).single());
      assertThrows(NoSuchElementException.class,
          () -> command("--rebound.command=delete-beta-token", delete));
    }
    assertEquals(1, usage("beta_usage", other.id()));
    assertEquals(200, post("/formulas/identify", other.token(), formula).statusCode());
  }

  @Test @Order(8) void minutesOfUseAreForgottenAfterADay() {
    var tester = beta.issue();
    db.sql("INSERT INTO beta_minute_usage(token_id,minute,calls)"
            + " VALUES(:id,now()-interval '25 hours',1),(:id,now()-interval '23 hours',1)")
        .param("id", tester.id()).update();
    beta.forgetMinutes();
    assertEquals(1, usage("beta_minute_usage", tester.id()));
    assertTrue(scheduled.getScheduledTasks().stream()
        .anyMatch(task -> task.toString().contains("forgetMinutes")));
  }

  private int usage(String table, UUID token) {
    return db.sql("SELECT coalesce(sum(calls),0) FROM " + table + " WHERE token_id=:id")
        .param("id", token).query(Integer.class).single();
  }
}

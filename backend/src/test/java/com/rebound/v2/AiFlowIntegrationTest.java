package com.rebound.v2;

import static org.junit.jupiter.api.Assertions.*;

import com.sun.net.httpserver.HttpServer;
import java.net.*;
import java.net.http.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.*;
import tools.jackson.databind.json.JsonMapper;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = {
    "rebound.pack=../reviewed-data/bootstrap.json", "rebound.ai-enabled=true",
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
  static final String SOURCE_TEXT = "Beta ingredient is an emollient in cosmetic formulations.";
  static final String SOURCE_URL = "https://www.cir-safety.org/example";
  static final String SOURCE_ID = Hashes.of(SOURCE_URL + "|" + Hashes.of(SOURCE_TEXT));
  static final HttpServer mock = startMock();

  static HttpServer startMock() {
    try {
      HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
      server.createContext("/search", exchange -> {
        String body = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
        assertFalse(body.contains("private-marker"));
        searches.incrementAndGet();
        reply(exchange, Map.of("results", List.of(Map.of("url", SOURCE_URL,
            "title", "Beta ingredient reference", "raw_content", SOURCE_TEXT))));
      });
      server.createContext("/chat", exchange -> {
        String body = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
        if (malformedCompletion.get()) {
          reply(exchange, Map.of("choices", List.of("not-an-object")));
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
                "claims", List.of(Map.of("text", "The ingredient is described as an emollient.",
                    "ingredient", "Beta ingredent", "sourceIds", List.of(cited))))
            : Map.of("claims", List.of(Map.of("text", "This name is associated with an emollient.",
                    "ingredient", "Beta ingredent", "sourceIds", List.of(cited))),
                "suggestions", List.of(Map.of("tokenIndex", 0,
                    "proposedName", "Beta ingredient", "sourceIds", List.of(cited))));
        reply(exchange, Map.of("model", "deepseek-flash",
            "usage", Map.of("prompt_tokens", 100, "completion_tokens", 50),
            "choices", List.of(Map.of("finish_reason", "stop",
                "message", Map.of("content", json.writeValueAsString(generated))))));
      });
      server.start();
      return server;
    } catch (Exception e) { throw new RuntimeException(e); }
  }

  static void reply(com.sun.net.httpserver.HttpExchange exchange, Object body)
      throws java.io.IOException {
    byte[] bytes = json.writeValueAsString(body).getBytes(StandardCharsets.UTF_8);
    exchange.getResponseHeaders().set("Content-Type", "application/json");
    exchange.sendResponseHeaders(200, bytes.length);
    try (var out = exchange.getResponseBody()) { out.write(bytes); }
  }

  @DynamicPropertySource
  static void properties(DynamicPropertyRegistry registry) {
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
    var formula = new com.rebound.v2.Contracts.ResolveRequest(
        null, "Beta ingredent", "serum", "leave_on", false, "US");
    assertEquals(401, http.send(HttpRequest.newBuilder(
        URI.create("http://localhost:" + port + "/api/v1/products")).build(),
        HttpResponse.BodyHandlers.ofString()).statusCode());
    var identity = post("/formulas/identify", token, formula);
    assertEquals(200, identity.statusCode(), identity.body());
    assertEquals("Beta ingredient", json.readTree(identity.body())
        .path("suggestions").get(0).path("proposedName").asText());

    var confirmed = new com.rebound.v2.Contracts.ResolveRequest(
        null, "Beta ingredent", "serum", "leave_on", true, "US");
    var first = new com.rebound.v2.Contracts.AssessmentRequest(confirmed,
        new com.rebound.v2.Contracts.Profile("dry", List.of("private-marker"), List.of()),
        List.of("hydration"), null);
    var second = new com.rebound.v2.Contracts.AssessmentRequest(confirmed,
        new com.rebound.v2.Contracts.Profile("oily", List.of(), List.of()),
        List.of("hydration"), null);
    var a = post("/assessments/explanation", token, Map.of("assessment", first));
    var b = post("/assessments/explanation", token, Map.of("assessment", second));
    assertEquals(200, a.statusCode(), a.body());
    assertEquals(200, b.statusCode(), b.body());
    assertEquals("available", json.readTree(a.body()).path("status").asText());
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
      var formula = new com.rebound.v2.Contracts.ResolveRequest(
          null, "Beta ingredent, Water", "serum", "leave_on", false, "US");
      var response = post("/formulas/identify", token, formula);
      assertEquals(200, response.statusCode(), response.body());
      assertEquals("unavailable", json.readTree(response.body()).path("status").asText());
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
      var formula = new com.rebound.v2.Contracts.ResolveRequest(
          null, "Beta ingredent, Glycerin", "serum", "leave_on", false, "US");
      var response = post("/formulas/identify", token, formula);
      assertEquals(200, response.statusCode(), response.body());
      assertEquals("unavailable", json.readTree(response.body()).path("status").asText());
      assertEquals(before, db.sql("SELECT count(*) FROM formula_knowledge")
          .query(Integer.class).single());
    } finally {
      malformedCompletion.set(false);
    }
  }

  @Test @Order(4) void canonicalAvoidanceIsShownInAiExplanation() throws Exception {
    String token = beta.issue().token();
    var formula = new com.rebound.v2.Contracts.ResolveRequest(
        null, "Beta ingredent, Snail Secretion Filtrate", "serum", "leave_on", true, "US");
    var assessment = new com.rebound.v2.Contracts.AssessmentRequest(formula,
        new com.rebound.v2.Contracts.Profile("dry", List.of("Snail Secretion Filtrate"), List.of()),
        List.of("hydration"), null);
    var response = post("/assessments/explanation", token, Map.of("assessment", assessment));
    assertEquals(200, response.statusCode(), response.body());
    assertTrue(json.readTree(response.body()).path("conflicts").toString()
        .contains("Snail Secretion Filtrate matches an ingredient you avoid"));
  }

  @Test @Order(5) void historicalRevisionMarksExpiredSourcesAsStale() throws Exception {
    String token = beta.issue().token();
    var formula = new com.rebound.v2.Contracts.ResolveRequest(
        null, "Beta ingredent", "serum", "leave_on", true, "US");
    var identity = post("/formulas/identify", token, formula);
    String revision = json.readTree(identity.body()).path("knowledgeRevision").asText();
    db.sql("UPDATE formula_knowledge SET content=jsonb_set(content,'{expiresAt}',"
            + " to_jsonb('2000-01-01T00:00:00Z'::text)),"
            + " expires_at='2000-01-01' WHERE revision=:revision")
        .param("revision", revision).update();
    var assessment = new com.rebound.v2.Contracts.AssessmentRequest(formula,
        new com.rebound.v2.Contracts.Profile("dry", List.of(), List.of()),
        List.of("hydration"), null);
    var response = post("/assessments/explanation", token,
        Map.of("assessment", assessment, "knowledgeRevision", revision));
    assertEquals(200, response.statusCode(), response.body());
    assertEquals("partial", json.readTree(response.body()).path("status").asText());
    assertEquals("stale_sources", json.readTree(response.body()).path("reason").asText());
  }

  @Test @Order(6) void unsafePersonalSummaryIsNotDisplayed() throws Exception {
    String token = beta.issue().token();
    var formula = new com.rebound.v2.Contracts.ResolveRequest(
        null, "Beta ingredent", "serum", "leave_on", true, "US");
    var identity = post("/formulas/identify", token, formula);
    String revision = json.readTree(identity.body()).path("knowledgeRevision").asText();
    var assessment = new com.rebound.v2.Contracts.AssessmentRequest(formula,
        new com.rebound.v2.Contracts.Profile("dry", List.of(), List.of()),
        List.of("hydration"), null);
    unsafeSummary.set(true);
    try {
      var response = post("/assessments/explanation", token,
          Map.of("assessment", assessment, "knowledgeRevision", revision));
      assertEquals(200, response.statusCode(), response.body());
      assertEquals("unavailable", json.readTree(response.body()).path("status").asText());
      assertFalse(response.body().contains("treats acne"));
    } finally {
      unsafeSummary.set(false);
    }
  }
}

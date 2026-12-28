package com.rebound.v2;

import static org.junit.jupiter.api.Assertions.*;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.net.http.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.*;
import org.junit.jupiter.api.*;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.*;
import tools.jackson.databind.JsonNode;

/** What Anthropic is sent when a photo is read, and what the app and the records get from it. */
@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = {
      "rebound.pack=../reviewed-data/identity-2026-12-25.json",
      "rebound.photo-ai-enabled=true",
      "rebound.anthropic-key=mock-key",
      "rebound.beta-auth-enabled=true",
      "rebound.requests-per-minute=10000"
    })
@Testcontainers
@ExtendWith(OutputCaptureExtension.class)
class LabelReadingIntegrationTest {
  private static final byte[] PHOTO = jpeg(2000);

  /** Two attempts with the largest picture and the longest answer. */
  private static final long RESERVED = 2 * (800 + 2048);

  private record Received(String path, Map<String, List<String>> headers, JsonNode body) {}

  @Container static PostgreSQLContainer<?> postgres = new PostgreSQLContainer<>("postgres:17.11");
  static HttpServer anthropic;
  static final List<Received> received = new CopyOnWriteArrayList<>();
  static final Queue<Integer> failures = new ConcurrentLinkedQueue<>();
  static volatile String transcript;
  static volatile String stopReason;

  @DynamicPropertySource
  static void properties(DynamicPropertyRegistry registry) throws Exception {
    anthropic = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
    anthropic.createContext("/", LabelReadingIntegrationTest::answer);
    anthropic.start();
    registry.add("spring.datasource.url", postgres::getJdbcUrl);
    registry.add("spring.datasource.username", postgres::getUsername);
    registry.add("spring.datasource.password", postgres::getPassword);
    registry.add(
        "rebound.anthropic-url", () -> "http://127.0.0.1:" + anthropic.getAddress().getPort());
  }

  private static void answer(HttpExchange exchange) throws IOException {
    JsonNode request = Json.MAPPER.readTree(exchange.getRequestBody().readAllBytes());
    received.add(
        new Received(
            exchange.getRequestURI().getPath(),
            Map.copyOf(exchange.getRequestHeaders()),
            request));
    Integer failure = failures.poll();
    Object reply =
        failure != null
            ? Map.of(
                "type", "error",
                "error", Map.of("type", "api_error", "message", "secret-detail"))
            : Map.of(
                "id", "msg_1",
                "type", "message",
                "role", "assistant",
                "model", request.path("model").asString(),
                "content", List.of(Map.of("type", "text", "text", transcript)),
                "stop_reason", stopReason,
                "usage", Map.of("input_tokens", 5000, "output_tokens", 200));
    byte[] bytes = Json.MAPPER.writeValueAsBytes(reply);
    exchange.getResponseHeaders().set("Content-Type", "application/json");
    exchange.sendResponseHeaders(failure == null ? 200 : failure, bytes.length);
    try (var out = exchange.getResponseBody()) {
      out.write(bytes);
    }
  }

  @AfterAll
  static void stop() {
    anthropic.stop(0);
  }

  @LocalServerPort int port;
  @Autowired BetaAccess beta;
  @Autowired JdbcClient db;
  final HttpClient http = HttpClient.newHttpClient();
  BetaAccess.IssuedToken tester;

  @BeforeEach
  void newTester() {
    received.clear();
    failures.clear();
    stopReason = "end_turn";
    tester = beta.issue();
    db.sql("DELETE FROM ai_budget_reservations").update();
    db.sql("DELETE FROM ai_budget").update();
  }

  /** Starts like a photo, and holds text to look for where it must not be. */
  static byte[] jpeg(int size) {
    byte[] photo = Arrays.copyOf("....photo-marker".getBytes(StandardCharsets.UTF_8), size);
    photo[0] = (byte) 0xFF;
    photo[1] = (byte) 0xD8;
    photo[2] = (byte) 0xFF;
    photo[3] = (byte) 0xE0;
    return photo;
  }

  static void reads(List<String> ingredients, List<String> unsure, boolean complete) {
    transcript =
        Json.MAPPER.writeValueAsString(
            Map.of("ingredients", ingredients, "unsure", unsure, "complete", complete));
  }

  HttpResponse<String> send(byte[] photo, String type) throws Exception {
    return http.send(
        HttpRequest.newBuilder(URI.create("http://localhost:" + port + "/api/v1/labels/read"))
            .header("Content-Type", type)
            .header("Authorization", "Bearer " + tester.token())
            .POST(HttpRequest.BodyPublishers.ofByteArray(photo))
            .build(),
        HttpResponse.BodyHandlers.ofString());
  }

  JsonNode read() throws Exception {
    var response = send(PHOTO, "image/jpeg");
    assertEquals(200, response.statusCode(), response.body());
    return Json.MAPPER.readTree(response.body());
  }

  static List<String> texts(JsonNode array) {
    return array.valueStream().map(JsonNode::asString).toList();
  }

  long spent() {
    return db.sql("SELECT coalesce(sum(spent_micro_usd),0) FROM ai_budget")
        .query(Long.class)
        .single();
  }

  int photosCounted() {
    return db.sql("SELECT coalesce(sum(calls),0) FROM beta_usage WHERE token_id=:id AND kind='photo'")
        .param("id", tester.id())
        .query(Integer.class)
        .single();
  }

  @Test
  void aPhotoIsReadAndPaidForByWhatItCost(CapturedOutput log) throws Exception {
    reads(List.of("Water (Aqua)", "Marker  Extract\n", "1,2-Hexanediol"), List.of(), true);
    JsonNode reading = read();
    assertEquals("available", reading.path("status").asString());
    assertEquals(
        List.of("Water (Aqua)", "Marker Extract", "1,2-Hexanediol"),
        texts(reading.path("ingredients")));
    assertEquals(List.of(), texts(reading.path("unsure")));
    assertTrue(reading.path("complete").asBoolean());
    assertEquals(500 + 100, spent());
    assertEquals(1, photosCounted());
    assertFalse(log.getAll().contains("Marker"), "The list is in the log");
    assertFalse(log.getAll().contains("photo-marker"), "The photo is in the log");
  }

  @Test
  void onlyThePhotoAndTheInstructionsAreSent() throws Exception {
    reads(List.of("Water"), List.of(), true);
    read();
    Received request = received.getFirst();
    assertEquals("/v1/messages", request.path());
    assertEquals(
        Set.of("model", "max_tokens", "messages", "output_config", "system", "thinking"),
        Set.copyOf(request.body().propertyNames()));
    assertEquals("disabled", request.body().path("thinking").path("type").asString());
    JsonNode content = request.body().path("messages").get(0).path("content");
    assertEquals(2, content.size());
    assertEquals(
        Base64.getEncoder().encodeToString(PHOTO),
        content.get(0).path("source").path("data").asString());
    assertEquals(
        "Transcribe the ingredient list in this photo.", content.get(1).path("text").asString());
    String sent = request.headers() + request.body().toString();
    assertFalse(sent.contains(tester.token()));
    assertFalse(sent.contains(tester.id().toString()));
  }

  @Test
  void whatWasNotReadForCertainIsSaid() throws Exception {
    reads(
        List.of("Water", "Cetearyl Alcoh[?]", "Glycerin", "[?]"),
        List.of("Glycerin", "Something else"),
        true);
    JsonNode reading = read();
    assertEquals(
        List.of("Water", "Cetearyl Alcoh[?]", "Glycerin"), texts(reading.path("ingredients")));
    assertEquals(List.of("Cetearyl Alcoh[?]", "Glycerin"), texts(reading.path("unsure")));
    assertFalse(reading.path("complete").asBoolean(), "One name was left out");
  }

  @Test
  void aPhotoWithoutAListHasNoNames() throws Exception {
    reads(List.of(), List.of(), false);
    JsonNode reading = read();
    assertEquals("available", reading.path("status").asString());
    assertEquals(0, reading.path("ingredients").size());
  }

  @Test
  void anAnswerThatIsNotWholeIsNotUsed() throws Exception {
    reads(List.of("Water"), List.of(), true);
    for (String reason : List.of("max_tokens", "refusal")) {
      stopReason = reason;
      JsonNode reading = read();
      assertEquals("unavailable", reading.path("status").asString(), reason);
      assertEquals(0, reading.path("ingredients").size(), reason);
    }
    assertEquals(2 * 600, spent(), "It was paid for all the same");
    stopReason = "end_turn";
    transcript = "{\"ingredients\": [\"Wat";
    assertEquals("unavailable", read().path("status").asString());
  }

  @Test
  void oneFailureIsTriedAgain() throws Exception {
    reads(List.of("Water"), List.of(), true);
    failures.add(529);
    assertEquals("available", read().path("status").asString());
    assertEquals(2, received.size());
  }

  @Test
  void aServiceThatKeepsFailingIsReportedWithoutItsText(CapturedOutput log) throws Exception {
    failures.addAll(List.of(500, 500));
    assertEquals("unavailable", read().path("status").asString());
    assertEquals(2, received.size());
    // A failed call may have been charged, so it keeps its full amount.
    assertEquals(RESERVED, spent());
    assertTrue(log.getAll().contains("status 500"));
    assertFalse(log.getAll().contains("secret-detail"));
  }

  @Test
  void aTesterHasThirtyPhotosADay() throws Exception {
    reads(List.of("Water"), List.of(), true);
    db.sql("INSERT INTO beta_usage(token_id,kind,day,calls) VALUES(:id,'photo',:day,29)")
        .param("id", tester.id())
        .param("day", java.time.LocalDate.now(java.time.ZoneOffset.UTC))
        .update();
    read();
    assertEquals(429, send(PHOTO, "image/jpeg").statusCode());
    assertEquals(1, received.size());
    assertEquals(30, photosCounted());
  }

  @Test
  void aPhotoThatIsNotSentIsNotCounted() throws Exception {
    db.sql(
            "INSERT INTO ai_budget(month,spent_micro_usd)"
                + " VALUES(date_trunc('month',now() AT TIME ZONE 'UTC')::date,:all)")
        .param("all", 1_000_000_000L)
        .update();
    assertEquals(429, send(PHOTO, "image/jpeg").statusCode());
    assertEquals(0, received.size());
    assertEquals(0, photosCounted());
  }

  @Test
  void onlyPhotosOfAReasonableSizeAreAccepted() throws Exception {
    reads(List.of("Water"), List.of(), true);
    assertEquals(400, send("{}  ".getBytes(StandardCharsets.UTF_8), "image/jpeg").statusCode());
    assertEquals(415, send(PHOTO, "application/json").statusCode());
    assertEquals(413, send(jpeg(4 * 1024 * 1024 + 1), "image/jpeg").statusCode());
    assertEquals(0, received.size());
    assertEquals(200, send(jpeg(4 * 1024 * 1024), "image/jpeg").statusCode());
  }

  @Test
  void theServerDoesNotStartWithoutAKeyOrWithAnotherReceiver() {
    String official = "https://api.anthropic.com";
    assertThrows(
        IllegalStateException.class, () -> new LabelReader(null, true, "", official, "local"));
    assertThrows(
        IllegalStateException.class,
        () -> new LabelReader(null, true, "key", "https://example.test", "production"));
    assertTrue(new LabelReader(null, true, "key", official, "production").enabled());
    assertFalse(new LabelReader(null, false, "", official, "production").enabled());
  }

  @Test
  void theAppCanAskWhetherPhotosAreRead() throws Exception {
    var request =
        HttpRequest.newBuilder(URI.create("http://localhost:" + port + "/api/v1/labels/read"));
    assertEquals(
        401, http.send(request.build(), HttpResponse.BodyHandlers.ofString()).statusCode());
    request.header("Authorization", "Bearer " + tester.token());
    assertEquals(
        "{\"available\":true}",
        http.send(request.build(), HttpResponse.BodyHandlers.ofString()).body());
  }
}

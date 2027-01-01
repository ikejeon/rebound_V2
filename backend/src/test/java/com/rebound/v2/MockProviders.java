package com.rebound.v2;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.*;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * Stands in for the search and AI services. A search finds pages about its ingredient, and the AI
 * repeats what they say about every ingredient it was asked about.
 */
final class MockProviders {
  private static final JsonMapper JSON = JsonMapper.builder().build();
  private static final String QUERY = " INCI cosmetic ingredient function evidence";

  /** The ingredients that were searched for, in order, and the bodies sent to each service. */
  final List<String> searched = new CopyOnWriteArrayList<>();
  final List<JsonNode> searchRequests = new CopyOnWriteArrayList<>();
  final List<String> research = new CopyOnWriteArrayList<>();
  final List<String> personal = new CopyOnWriteArrayList<>();

  /** Searches that fail this many times before they work. */
  final Map<String, Integer> failures = new ConcurrentHashMap<>();
  /** Searches that find no page. */
  final Set<String> withoutPages = ConcurrentHashMap.newKeySet();
  /** Ingredients that the AI does not mention although a page was found. */
  final Set<String> skipped = ConcurrentHashMap.newKeySet();
  volatile long searchMillis;
  volatile long chatMillis;
  /** How long the text of an answer comes after its headers. */
  volatile long textMillis;
  volatile int excerptLength;
  volatile int pages;

  private final HttpServer server;

  MockProviders() throws IOException {
    server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
    server.setExecutor(Executors.newCachedThreadPool());
    server.createContext("/search", this::search);
    server.createContext("/chat", this::chat);
    server.start();
    reset();
  }

  void reset() {
    searched.clear();
    searchRequests.clear();
    research.clear();
    personal.clear();
    failures.clear();
    withoutPages.clear();
    skipped.clear();
    searchMillis = 0;
    chatMillis = 0;
    textMillis = 0;
    excerptLength = 100;
    pages = 1;
  }

  String url(String path) {
    return "http://127.0.0.1:" + server.getAddress().getPort() + path;
  }

  void stop() {
    server.stop(0);
  }

  /** Everything both services were sent. */
  String received() {
    return searchRequests + "\n" + research + "\n" + personal;
  }

  private void search(HttpExchange exchange) throws IOException {
    JsonNode request = JSON.readTree(exchange.getRequestBody().readAllBytes());
    String name = request.path("query").asString().replace(QUERY, "");
    searched.add(name);
    searchRequests.add(request);
    pause(searchMillis);
    if (failures.merge(name, -1, Integer::sum) >= 0) {
      reply(exchange, 500, Map.of());
      return;
    }
    String text = name + " is an emollient. ";
    String content = text.repeat(excerptLength / text.length() + 1).substring(0, excerptLength);
    List<Map<String, String>> results = new ArrayList<>();
    for (int page = 1; page <= pages && !withoutPages.contains(name); page++)
      results.add(
          Map.of(
              "url", "https://www.cir-safety.org/" + Hashes.of(name) + "/" + page,
              "title", name,
              "content", content));
    reply(exchange, 200, Map.of("results", results));
  }

  private void chat(HttpExchange exchange) throws IOException {
    JsonNode request = JSON.readTree(exchange.getRequestBody().readAllBytes());
    String user = request.path("messages").get(1).path("content").asString();
    JsonNode material = JSON.readTree(user);
    boolean isPersonal = material.has("generalClaims");
    (isPersonal ? personal : research).add(request.toString());
    pause(chatMillis);
    List<Map<String, Object>> claims =
        isPersonal ? personalClaims(material) : researchClaims(material);
    Map<String, Object> reply = new HashMap<>(Map.of("claims", claims, "suggestions", List.of()));
    if (isPersonal) {
      reply.put("summary", "These ingredients soften skin.");
      reply.put("summarySourceIds", claims.getFirst().get("sourceIds"));
    }
    reply(
        exchange,
        200,
        Map.of(
            "model", "mock",
            "usage", Map.of("prompt_tokens", 100, "completion_tokens", 50),
            "choices",
                List.of(
                    Map.of(
                        "finish_reason", "stop",
                        "message", Map.of("content", JSON.writeValueAsString(reply))))));
  }

  private List<Map<String, Object>> researchClaims(JsonNode material) {
    List<Map<String, Object>> claims = new ArrayList<>();
    for (JsonNode source : material.path("sources"))
      for (JsonNode token : material.path("labelTokens")) {
        String printed = token.path("raw").asString();
        String page = source.path("title").asString();
        String known = token.path("name").asString("");
        // Baicalin is not a misspelled Baicalein.
        boolean about = known.isEmpty() ? NearNames.contains(page, printed) : page.equals(known);
        if (about && !skipped.contains(page) && claims.size() < 12)
          claims.add(claim(page + " is an emollient.", printed, source.path("id").asString()));
      }
    return claims;
  }

  private static List<Map<String, Object>> personalClaims(JsonNode material) {
    List<Map<String, Object>> claims = new ArrayList<>();
    for (JsonNode general : material.path("generalClaims"))
      claims.add(
          claim(
              general.path("text").asString(),
              general.path("ingredient").asString(),
              general.path("sourceIds").get(0).asString()));
    return claims;
  }

  private static Map<String, Object> claim(String text, String ingredient, String source) {
    return Map.of("text", text, "ingredient", ingredient, "sourceIds", List.of(source));
  }

  private void reply(HttpExchange exchange, int status, Object body) throws IOException {
    byte[] bytes = JSON.writeValueAsBytes(body);
    exchange.sendResponseHeaders(status, bytes.length);
    try (var out = exchange.getResponseBody()) {
      out.flush();
      pause(textMillis);
      out.write(bytes);
    }
  }

  private static void pause(long millis) {
    try {
      Thread.sleep(millis);
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
    }
  }
}

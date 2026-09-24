package com.rebound.v2;

import java.net.URI;
import java.net.http.*;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.*;
import java.util.concurrent.Semaphore;
import java.util.concurrent.TimeUnit;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import tools.jackson.databind.json.JsonMapper;

@Component
public class AiGateway {
  private static final Semaphore OUTBOUND = new Semaphore(5);
  private final HttpClient client = HttpClient.newBuilder()
      .connectTimeout(Duration.ofSeconds(4)).build();
  private final JsonMapper json = JsonMapper.builder().build();
  private final AiBudget budget;
  private final boolean enabled;
  private final String deepseekKey;
  private final String tavilyKey;
  private final URI deepseekUrl;
  private final URI tavilyUrl;

  public AiGateway(AiBudget budget,
      @Value("${rebound.ai-enabled:false}") boolean enabled,
      @Value("${rebound.deepseek-key:}") String deepseekKey,
      @Value("${rebound.tavily-key:}") String tavilyKey,
      @Value("${rebound.deepseek-url:https://api.deepseek.com/chat/completions}") String deepseekUrl,
      @Value("${rebound.tavily-url:https://api.tavily.com/search}") String tavilyUrl,
      @Value("${rebound.environment:local}") String environment) {
    this.budget = budget;
    this.enabled = enabled;
    this.deepseekKey = deepseekKey;
    this.tavilyKey = tavilyKey;
    this.deepseekUrl = URI.create(deepseekUrl);
    this.tavilyUrl = URI.create(tavilyUrl);
    if (enabled && (deepseekKey.isBlank() || tavilyKey.isBlank()))
      throw new IllegalStateException("AI requires DeepSeek and Tavily keys");
    if (environment.equals("production") && enabled
        && (!this.deepseekUrl.toString().equals("https://api.deepseek.com/chat/completions")
            || !this.tavilyUrl.toString().equals("https://api.tavily.com/search")))
      throw new IllegalStateException("Production AI endpoints must use the configured providers");
  }

  public boolean enabled() { return enabled; }

  @SuppressWarnings("unchecked")
  public List<Map<String, Object>> search(String ingredient) {
    if (!enabled) return List.of();
    UUID reservation = budget.reserve("tavily", 8_000);
    try {
      String body = json.writeValueAsString(Map.of(
          "query", ingredient + " INCI cosmetic ingredient function evidence",
          "search_depth", "basic", "max_results", 2,
          "include_raw_content", true, "include_answer", false,
          "include_domains", List.of("cir-safety.org", "fda.gov", "aad.org",
              "pubmed.ncbi.nlm.nih.gov", "pmc.ncbi.nlm.nih.gov", "ec.europa.eu")));
      Map<String, Object> response = post(tavilyUrl, tavilyKey, body, 8);
      Object found = response.get("results");
      if (!(found instanceof List<?>)) throw new Unavailable();
      return found instanceof List<?> results
          ? results.stream().filter(Map.class::isInstance)
              .map(v -> (Map<String, Object>) v).limit(2).toList()
          : List.of();
    } finally {
      // A request may be charged even when the connection fails after dispatch.
      budget.settleUncertain(reservation);
    }
  }

  @SuppressWarnings("unchecked")
  public Completion complete(String system, String user, int timeoutSeconds) {
    if (!enabled) throw new Unavailable();
    String body = json.writeValueAsString(Map.of(
        "model", "deepseek-flash", "thinking", Map.of("type", "disabled"),
        "response_format", Map.of("type", "json_object"), "max_tokens", 4096,
        "messages", List.of(Map.of("role", "system", "content", system),
            Map.of("role", "user", "content", user))));
    int bytes = body.getBytes(StandardCharsets.UTF_8).length;
    if (bytes > 100_000) throw new Unavailable();
    // One UTF-8 byte per input token is a deliberately conservative upper bound.
    long maximum = (long) Math.ceil(bytes * 0.30) + 4096L * 1200L / 1000L;
    UUID reservation = budget.reserve("deepseek", maximum);
    try {
      Map<String, Object> response = post(deepseekUrl, deepseekKey, body, timeoutSeconds);
      if (!(response.get("choices") instanceof List<?> choices) || choices.isEmpty()
          || !(choices.getFirst() instanceof Map<?, ?> choice)) throw new Unavailable();
      if ("length".equals(choice.get("finish_reason"))) throw new Unavailable();
      if (!(choice.get("message") instanceof Map<?, ?> message)
          || !(message.get("content") instanceof String content)
          || content.isBlank() || content.length() > 80_000)
        throw new Unavailable();
      Object usageValue = response.get("usage");
      long actual = maximum;
      if (usageValue instanceof Map<?, ?> usage
          && usage.get("prompt_tokens") instanceof Number input
          && usage.get("completion_tokens") instanceof Number output
          && input.longValue() >= 0 && output.longValue() >= 0) {
        actual = (input.longValue() * 300_000L
            + output.longValue() * 1_200_000L) / 1_000_000L;
      }
      budget.settle(reservation, actual);
      return new Completion(content, String.valueOf(response.getOrDefault("model", "deepseek-flash")));
    } catch (RuntimeException e) {
      budget.settleUncertain(reservation);
      throw e;
    }
  }

  @SuppressWarnings("unchecked")
  private Map<String, Object> post(URI url, String key, String body, int seconds) {
    boolean acquired = false;
    try {
      acquired = OUTBOUND.tryAcquire(3, TimeUnit.SECONDS);
      if (!acquired) throw new Unavailable();
      HttpRequest request = HttpRequest.newBuilder(url)
          .timeout(Duration.ofSeconds(seconds))
          .header("Authorization", "Bearer " + key)
          .header("Content-Type", "application/json")
          .POST(HttpRequest.BodyPublishers.ofString(body)).build();
      HttpResponse<String> response = client.send(request, HttpResponse.BodyHandlers.ofString());
      if (response.statusCode() != 200 || response.body().length() > 500_000)
        throw new Unavailable();
      return json.readValue(response.body(), Map.class);
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      throw new Unavailable();
    } catch (Exception e) {
      throw new Unavailable();
    } finally {
      if (acquired) OUTBOUND.release();
    }
  }

  public record Completion(String content, String model) {}
  public static final class Unavailable extends RuntimeException {}
}

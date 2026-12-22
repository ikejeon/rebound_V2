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

/** The only outbound path to paid providers. Every call is reserved against the budget first. */
@Component
public class AiGateway {
  private static final String DEEPSEEK_URL = "https://api.deepseek.com/chat/completions";
  private static final String TAVILY_URL = "https://api.tavily.com/search";
  private static final String MODEL = "deepseek-flash";
  private static final int MAX_OUTPUT_TOKENS = 4096;
  private static final int MAX_PROMPT_BYTES = 100_000;
  private static final int MAX_CONTENT_LENGTH = 80_000;
  private static final int MAX_RESPONSE_LENGTH = 500_000;
  private static final int MAX_SEARCH_RESULTS = 2;
  private static final int SEARCH_TIMEOUT_SECONDS = 8;
  // Peak prices. One USD per million tokens is one micro-USD per token.
  private static final long SEARCH_MICRO_USD = 8_000;
  private static final double INPUT_TOKEN_MICRO_USD = 0.30;
  private static final double OUTPUT_TOKEN_MICRO_USD = 1.20;
  private static final Semaphore OUTBOUND = new Semaphore(5);

  private final HttpClient client =
      HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(4)).build();
  private final AiBudget budget;
  private final boolean enabled;
  private final String deepseekKey;
  private final String tavilyKey;
  private final URI deepseekUrl;
  private final URI tavilyUrl;

  public AiGateway(
      AiBudget budget,
      @Value("${rebound.ai-enabled:false}") boolean enabled,
      @Value("${rebound.deepseek-key:}") String deepseekKey,
      @Value("${rebound.tavily-key:}") String tavilyKey,
      @Value("${rebound.deepseek-url:" + DEEPSEEK_URL + "}") String deepseekUrl,
      @Value("${rebound.tavily-url:" + TAVILY_URL + "}") String tavilyUrl,
      @Value("${rebound.environment:local}") String environment) {
    if (enabled && (deepseekKey.isBlank() || tavilyKey.isBlank()))
      throw new IllegalStateException("AI requires DeepSeek and Tavily keys");
    if (environment.equals("production")
        && enabled
        && !(deepseekUrl.equals(DEEPSEEK_URL) && tavilyUrl.equals(TAVILY_URL)))
      throw new IllegalStateException("Production AI endpoints must use the configured providers");
    this.budget = budget;
    this.enabled = enabled;
    this.deepseekKey = deepseekKey;
    this.tavilyKey = tavilyKey;
    this.deepseekUrl = URI.create(deepseekUrl);
    this.tavilyUrl = URI.create(tavilyUrl);
  }

  public record Completion(String content, String model) {}

  public static final class Unavailable extends RuntimeException {}

  public boolean enabled() {
    return enabled;
  }

  public List<Map<?, ?>> search(String ingredient) {
    if (!enabled) return List.of();
    UUID reservation = budget.reserve("tavily", SEARCH_MICRO_USD);
    try {
      Map<?, ?> response =
          post(
              tavilyUrl,
              tavilyKey,
              Json.MAPPER.writeValueAsString(
                  Map.of(
                      "query", ingredient + " INCI cosmetic ingredient function evidence",
                      "search_depth", "basic",
                      "max_results", MAX_SEARCH_RESULTS,
                      "include_raw_content", true,
                      "include_answer", false,
                      "include_domains", TrustedSources.DOMAINS)),
              SEARCH_TIMEOUT_SECONDS);
      if (!(response.get("results") instanceof List<?> results)) throw new Unavailable();
      List<Map<?, ?>> found = new ArrayList<>();
      for (Object result : results)
        if (result instanceof Map<?, ?> entry && found.size() < MAX_SEARCH_RESULTS)
          found.add(entry);
      return found;
    } finally {
      // A request may be charged even when the connection fails after dispatch.
      budget.settleUncertain(reservation);
    }
  }

  public Completion complete(String system, String user, int timeoutSeconds) {
    if (!enabled) throw new Unavailable();
    String body =
        Json.MAPPER.writeValueAsString(
            Map.of(
                "model", MODEL,
                "thinking", Map.of("type", "disabled"),
                "response_format", Map.of("type", "json_object"),
                "max_tokens", MAX_OUTPUT_TOKENS,
                "messages",
                    List.of(
                        Map.of("role", "system", "content", system),
                        Map.of("role", "user", "content", user))));
    int bytes = body.getBytes(StandardCharsets.UTF_8).length;
    if (bytes > MAX_PROMPT_BYTES) throw new Unavailable();
    // One UTF-8 byte per input token is a deliberately conservative upper bound.
    long maximum = cost(bytes, MAX_OUTPUT_TOKENS);
    UUID reservation = budget.reserve("deepseek", maximum);
    try {
      Map<?, ?> response = post(deepseekUrl, deepseekKey, body, timeoutSeconds);
      String content = content(response);
      budget.settle(reservation, actualCost(response, maximum));
      return new Completion(content, response.get("model") instanceof String m ? m : MODEL);
    } catch (RuntimeException e) {
      budget.settleUncertain(reservation);
      throw e;
    }
  }

  private static String content(Map<?, ?> response) {
    if (response.get("choices") instanceof List<?> choices
        && !choices.isEmpty()
        && choices.getFirst() instanceof Map<?, ?> choice
        && !"length".equals(choice.get("finish_reason"))
        && choice.get("message") instanceof Map<?, ?> message
        && message.get("content") instanceof String content
        && !content.isBlank()
        && content.length() <= MAX_CONTENT_LENGTH) return content;
    throw new Unavailable();
  }

  /** The metered cost, or the full reservation when the provider omits usable token counts. */
  private static long actualCost(Map<?, ?> response, long maximum) {
    if (response.get("usage") instanceof Map<?, ?> usage
        && usage.get("prompt_tokens") instanceof Number input
        && usage.get("completion_tokens") instanceof Number output
        && input.longValue() >= 0
        && output.longValue() >= 0) return cost(input.longValue(), output.longValue());
    return maximum;
  }

  private static long cost(long inputTokens, long outputTokens) {
    return (long)
        Math.ceil(inputTokens * INPUT_TOKEN_MICRO_USD + outputTokens * OUTPUT_TOKEN_MICRO_USD);
  }

  private Map<?, ?> post(URI url, String key, String body, int seconds) {
    boolean acquired = false;
    try {
      acquired = OUTBOUND.tryAcquire(3, TimeUnit.SECONDS);
      if (!acquired) throw new Unavailable();
      HttpRequest request =
          HttpRequest.newBuilder(url)
              .timeout(Duration.ofSeconds(seconds))
              .header("Authorization", "Bearer " + key)
              .header("Content-Type", "application/json")
              .POST(HttpRequest.BodyPublishers.ofString(body))
              .build();
      HttpResponse<String> response = client.send(request, HttpResponse.BodyHandlers.ofString());
      if (response.statusCode() != 200 || response.body().length() > MAX_RESPONSE_LENGTH)
        throw new Unavailable();
      Map<?, ?> parsed = Json.MAPPER.readValue(response.body(), Map.class);
      if (parsed == null) throw new Unavailable(); // The JSON literal null.
      return parsed;
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      throw new Unavailable();
    } catch (Exception e) {
      throw new Unavailable();
    } finally {
      if (acquired) OUTBOUND.release();
    }
  }
}

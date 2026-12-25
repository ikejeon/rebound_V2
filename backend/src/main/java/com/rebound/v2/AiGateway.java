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

/**
 * The only outbound path to paid providers. Every call waits for a free slot and is then reserved
 * against the budget before it is sent.
 */
@Component
public class AiGateway {
  private static final String DEEPSEEK_URL = "https://api.deepseek.com/chat/completions";
  private static final String TAVILY_URL = "https://api.tavily.com/search";
  private static final String MODEL = "deepseek-flash";
  private static final int MAX_OUTPUT_TOKENS = 4096;
  private static final int MAX_PROMPT_BYTES = 100_000;
  private static final int MAX_CONTENT_LENGTH = 80_000;
  private static final int MAX_RESPONSE_LENGTH = 500_000;
  static final int MAX_SEARCH_RESULTS = 2;
  private static final Duration SEARCH_TIMEOUT = Duration.ofSeconds(8);
  private static final Duration COMPLETION_TIMEOUT = Duration.ofSeconds(22);
  // Peak prices. One USD per million tokens is one micro-USD per token.
  private static final long SEARCH_MICRO_USD = 8_000;
  private static final double INPUT_TOKEN_MICRO_USD = 0.30;
  private static final double OUTPUT_TOKEN_MICRO_USD = 1.20;
  // First come, first served. Slow answers from the model do not hold up searches.
  private static final Semaphore SEARCHES = new Semaphore(8, true);
  private static final Semaphore COMPLETIONS = new Semaphore(5, true);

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

  /** Pages about an ingredient. The deadline ends the wait for a free slot, not the search. */
  List<Map<?, ?>> search(String ingredient, AiRequest request, Deadline deadline) {
    if (!enabled) throw new Unavailable();
    String body =
        Json.MAPPER.writeValueAsString(
            Map.of(
                "query", ingredient + " INCI cosmetic ingredient function evidence",
                "search_depth", "basic",
                "max_results", MAX_SEARCH_RESULTS,
                "include_raw_content", false,
                "include_answer", false,
                "include_domains", TrustedSources.DOMAINS));
    try (var call = new PaidCall("tavily", SEARCH_MICRO_USD, SEARCHES, request, deadline)) {
      Map<?, ?> response = call.post(tavilyUrl, tavilyKey, body, SEARCH_TIMEOUT);
      if (!(response.get("results") instanceof List<?> results)) throw new Unavailable();
      List<Map<?, ?>> found = new ArrayList<>();
      for (Object result : results)
        if (result instanceof Map<?, ?> entry && found.size() < MAX_SEARCH_RESULTS)
          found.add(entry);
      return found;
    }
  }

  /** Whether {@link #complete} accepts a prompt of this length. */
  boolean fits(String system, String user) {
    return bytes(prompt(system, user)) <= MAX_PROMPT_BYTES;
  }

  private static String prompt(String system, String user) {
    return Json.MAPPER.writeValueAsString(
        Map.of(
            "model", MODEL,
            "thinking", Map.of("type", "disabled"),
            "response_format", Map.of("type", "json_object"),
            "max_tokens", MAX_OUTPUT_TOKENS,
            "messages",
                List.of(
                    Map.of("role", "system", "content", system),
                    Map.of("role", "user", "content", user))));
  }

  private static int bytes(String text) {
    return text.getBytes(StandardCharsets.UTF_8).length;
  }

  Completion complete(String system, String user, AiRequest request) {
    if (!enabled) throw new Unavailable();
    String body = prompt(system, user);
    int bytes = bytes(body);
    if (bytes > MAX_PROMPT_BYTES) throw new Unavailable();
    // One UTF-8 byte per input token is a deliberately conservative upper bound.
    long maximum = cost(bytes, MAX_OUTPUT_TOKENS);
    try (var call =
        new PaidCall("deepseek", maximum, COMPLETIONS, request, request.deadline())) {
      Map<?, ?> response = call.post(deepseekUrl, deepseekKey, body, COMPLETION_TIMEOUT);
      String content = content(response);
      call.cost = actualCost(response, maximum);
      return new Completion(content, response.get("model") instanceof String m ? m : MODEL);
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

  /**
   * A slot for one call, and the highest cost it can have. A call that is never sent costs nothing;
   * one that was sent may be charged even when it fails, so it keeps the full amount.
   */
  private final class PaidCall implements AutoCloseable {
    private final long maximum;
    private final Semaphore slots;
    private final AiRequest request;
    private final Deadline deadline;
    private final UUID reservation;
    private long cost;

    PaidCall(
        String provider, long maximum, Semaphore slots, AiRequest request, Deadline deadline) {
      this.maximum = maximum;
      this.slots = slots;
      this.request = request;
      this.deadline = deadline;
      try {
        if (!slots.tryAcquire(deadline.remaining().toNanos(), TimeUnit.NANOSECONDS))
          throw new Unavailable();
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
        throw new Unavailable();
      }
      try {
        reservation = budget.reserve(provider, maximum);
      } catch (RuntimeException e) {
        slots.release();
        throw e;
      }
    }

    Map<?, ?> post(URI url, String key, String body, Duration limit) {
      Duration timeout = request.deadline().shorter(limit);
      if (deadline.passed() || timeout.toSeconds() < 1 || !request.callProvider())
        throw new Unavailable();
      cost = maximum;
      try {
        HttpRequest message =
            HttpRequest.newBuilder(url)
                .header("Authorization", "Bearer " + key)
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(body))
                .build();
        // A time limit in the message would end at the headers, and the text can stall after them.
        var pending = client.sendAsync(message, HttpResponse.BodyHandlers.ofString());
        HttpResponse<String> response;
        try {
          response = pending.get(timeout.toNanos(), TimeUnit.NANOSECONDS);
        } finally {
          pending.cancel(true);
        }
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
      }
    }

    @Override
    public void close() {
      try {
        budget.settle(reservation, cost);
      } finally {
        slots.release();
      }
    }
  }
}

package com.rebound.v2;

import com.rebound.v2.AiOutput.InvalidResponse;
import java.util.Map;
import java.util.function.Function;
import org.springframework.stereotype.Component;
import tools.jackson.core.JacksonException;

/** Requests JSON from the model, retrying once while the deadline leaves room for it. */
@Component
class AiGenerator {
  private static final int ATTEMPTS = 2;
  private static final int MAX_ATTEMPT_SECONDS = 22;
  private static final int MIN_RETRY_SECONDS = 10;

  private final AiGateway gateway;

  AiGenerator(AiGateway gateway) {
    this.gateway = gateway;
  }

  record Generated<T>(T value, String model) {}

  <T> Generated<T> generate(
      String system, Object material, Deadline deadline, Function<Map<?, ?>, T> validator) {
    String user = Json.MAPPER.writeValueAsString(material);
    for (int attempt = 1; ; attempt++) {
      try {
        int seconds = (int) Math.min(MAX_ATTEMPT_SECONDS, deadline.remaining().toSeconds());
        if (seconds < 1) throw new AiGateway.Unavailable();
        AiGateway.Completion completion = gateway.complete(system, user, seconds);
        return new Generated<>(validator.apply(parse(completion.content())), completion.model());
      } catch (AiGateway.Unavailable | InvalidResponse e) {
        if (attempt == ATTEMPTS || deadline.remaining().toSeconds() < MIN_RETRY_SECONDS) throw e;
      }
    }
  }

  private static Map<?, ?> parse(String content) {
    Map<?, ?> parsed;
    try {
      parsed = Json.MAPPER.readValue(content, Map.class);
    } catch (JacksonException e) {
      throw new InvalidResponse();
    }
    if (parsed == null) throw new InvalidResponse(); // The JSON literal null.
    return parsed;
  }
}

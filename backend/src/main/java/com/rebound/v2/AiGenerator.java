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
  private static final int MIN_RETRY_SECONDS = 10;

  private final AiGateway gateway;

  AiGenerator(AiGateway gateway) {
    this.gateway = gateway;
  }

  record Generated<T>(T value, String model) {}

  boolean fits(String system, Object material) {
    return gateway.fits(system, Json.MAPPER.writeValueAsString(material));
  }

  <T> Generated<T> generate(
      String system, Object material, AiRequest request, Function<Map<?, ?>, T> validator) {
    String user = Json.MAPPER.writeValueAsString(material);
    for (int attempt = 1; ; attempt++) {
      try {
        AiGateway.Completion completion = gateway.complete(system, user, request);
        return new Generated<>(validator.apply(parse(completion.content())), completion.model());
      } catch (AiGateway.Unavailable | InvalidResponse e) {
        if (attempt == ATTEMPTS
            || request.deadline().remaining().toSeconds() < MIN_RETRY_SECONDS) throw e;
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

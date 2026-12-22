package com.rebound.v2;

import tools.jackson.databind.json.JsonMapper;

/**
 * The mapper for stored and hashed JSON. Content hashes and assessment IDs depend on its exact
 * output, so it is deliberately independent of Spring's configurable web mapper.
 */
final class Json {
  static final JsonMapper MAPPER = JsonMapper.builder().build();

  private Json() {}
}

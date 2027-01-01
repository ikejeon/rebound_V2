package com.rebound.v2;

import static org.junit.jupiter.api.Assertions.*;

import java.time.Instant;
import java.util.*;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.*;

class RequestGuardTest {
  private static final String PROXY = "10.0.0.1";
  private static final Map<String, UUID> KEYS =
      Map.of("first", new UUID(0, 1), "second", new UUID(0, 2));

  private Instant now = Instant.parse("2026-09-22T12:00:30Z");

  private RequestGuard guard(boolean betaEnabled) {
    var beta =
        new BetaAccess(null, null, betaEnabled, "local") {
          @Override
          public UUID authenticate(String authorization) {
            return authorization == null ? null : KEYS.get(authorization);
          }
        };
    return new RequestGuard(2, beta, () -> now);
  }

  private static MockHttpServletResponse get(RequestGuard guard, String key, String address)
      throws Exception {
    var request = new MockHttpServletRequest("GET", "/api/v1/products");
    request.setRemoteAddr(address);
    if (key != null) request.addHeader("Authorization", key);
    var response = new MockHttpServletResponse();
    guard.doFilter(request, response, new MockFilterChain());
    return response;
  }

  @Test
  void testersBehindOneProxyDoNotShareALimit() throws Exception {
    var guard = guard(true);
    assertEquals(200, get(guard, "first", PROXY).getStatus());
    assertEquals(200, get(guard, "first", PROXY).getStatus());
    var limited = get(guard, "first", PROXY);
    assertEquals(429, limited.getStatus());
    assertEquals("60", limited.getHeader("Retry-After"));
    assertEquals(200, get(guard, "second", PROXY).getStatus());
  }

  @Test
  void changingAddressDoesNotResetAKeysLimit() throws Exception {
    var guard = guard(true);
    get(guard, "first", "10.0.0.1");
    get(guard, "first", "10.0.0.2");
    assertEquals(429, get(guard, "first", "10.0.0.3").getStatus());
  }

  @Test
  void rejectedKeysDoNotUseUpATestersLimit() throws Exception {
    var guard = guard(true);
    for (int i = 0; i < 5; i++) assertEquals(401, get(guard, "revoked", PROXY).getStatus());
    assertEquals(401, get(guard, null, PROXY).getStatus());
    assertEquals(200, get(guard, "first", PROXY).getStatus());
  }

  @Test
  void addressesAreLimitedWhenBetaAccessIsDisabled() throws Exception {
    var guard = guard(false);
    // A key is not verified in this mode, so it cannot be used to gain a fresh allowance.
    get(guard, "first", "10.0.0.1");
    get(guard, "second", "10.0.0.1");
    assertEquals(429, get(guard, null, "10.0.0.1").getStatus());
    assertEquals(200, get(guard, null, "10.0.0.2").getStatus());
  }

  @Test
  void limitsResetEachMinute() throws Exception {
    var guard = guard(true);
    for (int i = 0; i < 3; i++) get(guard, "first", PROXY);
    now = now.plusSeconds(30);
    assertEquals(200, get(guard, "first", PROXY).getStatus());
  }

  @Test
  void onlyTheApiHealthAndLocalMetricsAreExposed() throws Exception {
    var guard = guard(false);
    var expected =
        Map.of("/actuator/health", 200, "/actuator/metrics", 404, "/", 404, "/api/v2/x", 404);
    for (String path : expected.keySet()) {
      var request = new MockHttpServletRequest("GET", path);
      request.setRemoteAddr(PROXY);
      var response = new MockHttpServletResponse();
      guard.doFilter(request, response, new MockFilterChain());
      assertEquals(expected.get(path), response.getStatus(), path);
    }
  }

  @Test
  void oversizedBodiesAreRefusedAndAcceptedOnesReachTheApi() throws Exception {
    var limits =
        Map.of("/api/v1/assessments", 64 * 1024, "/api/v1/labels/read", 4 * 1024 * 1024);
    for (String path : limits.keySet()) {
      int limit = limits.get(path);
      for (int size : new int[] {limit, limit + 1}) {
        var request = new MockHttpServletRequest("POST", path);
        request.setContent(new byte[size]);
        var response = new MockHttpServletResponse();
        var chain = new MockFilterChain();
        guard(false).doFilter(request, response, chain);
        if (size > limit) assertEquals(413, response.getStatus());
        else assertEquals(size, chain.getRequest().getInputStream().readAllBytes().length);
      }
    }
  }
}

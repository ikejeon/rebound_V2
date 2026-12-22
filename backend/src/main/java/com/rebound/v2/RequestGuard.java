package com.rebound.v2;

import jakarta.servlet.*;
import jakarta.servlet.http.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

/** Exposes only the API and local actuator, then applies beta access, rate and size limits. */
@Component
public class RequestGuard extends OncePerRequestFilter {
  static final String BETA_TOKEN_ATTRIBUTE = "betaTokenId";
  private static final int MAX_BODY = 65536;
  private static final int MAX_CLIENTS = 10000;
  private static final Set<String> LOOPBACK = Set.of("127.0.0.1", "::1", "0:0:0:0:0:0:0:1");
  private static final Set<String> BODY_METHODS = Set.of("POST", "PUT", "PATCH");

  private final int limit;
  private final BetaAccess beta;
  // Bounded, expiring per-client windows. A shared gateway limit is required for multiple API
  // replicas.
  private final Map<String, Window> windows = new HashMap<>();

  private record Window(long minute, int count) {}

  public RequestGuard(@Value("${rebound.requests-per-minute}") int limit, BetaAccess beta) {
    this.limit = limit;
    this.beta = beta;
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    response.setHeader("X-Content-Type-Options", "nosniff");
    response.setHeader("Cache-Control", "no-store");
    String path = request.getRequestURI();
    if (path.equals("/actuator/health")) {
      chain.doFilter(request, response);
      return;
    }
    boolean api = path.startsWith("/api/v1/");
    boolean localActuator =
        path.startsWith("/actuator/") && LOOPBACK.contains(request.getRemoteAddr());
    if (!api && !localActuator) {
      reject(response, 404, "not_found");
      return;
    }
    if (api && beta.enabled()) {
      UUID token = beta.authenticate(request.getHeader("Authorization"));
      if (token == null) {
        reject(response, 401, "unauthorized");
        return;
      }
      request.setAttribute(BETA_TOKEN_ATTRIBUTE, token);
    }
    if (!allowed(request.getRemoteAddr())) {
      response.setHeader("Retry-After", "60");
      reject(response, 429, "rate_limited");
      return;
    }
    if (!BODY_METHODS.contains(request.getMethod())) {
      chain.doFilter(request, response);
      return;
    }
    byte[] body = request.getInputStream().readNBytes(MAX_BODY + 1);
    if (body.length > MAX_BODY) {
      reject(response, 413, "request_too_large");
      return;
    }
    chain.doFilter(new BufferedRequest(request, body), response);
  }

  private synchronized boolean allowed(String address) {
    long minute = System.currentTimeMillis() / 60000;
    windows.entrySet().removeIf(e -> e.getValue().minute() < minute);
    if (!windows.containsKey(address) && windows.size() >= MAX_CLIENTS) return false;
    Window old = windows.getOrDefault(address, new Window(minute, 0));
    windows.put(address, new Window(minute, old.count() + 1));
    return old.count() < limit;
  }

  private static void reject(HttpServletResponse response, int status, String code)
      throws IOException {
    response.setStatus(status);
    response.setContentType("application/json");
    response
        .getWriter()
        .write("{\"error\":\"" + code + "\",\"message\":\"Request could not be accepted.\"}");
  }

  /** Replays the body that was read to enforce the size limit. */
  private static final class BufferedRequest extends HttpServletRequestWrapper {
    private final byte[] body;

    BufferedRequest(HttpServletRequest request, byte[] body) {
      super(request);
      this.body = body;
    }

    @Override
    public ServletInputStream getInputStream() {
      return new BufferedBody(body);
    }

    @Override
    public BufferedReader getReader() {
      return new BufferedReader(new InputStreamReader(getInputStream(), StandardCharsets.UTF_8));
    }
  }

  private static final class BufferedBody extends ServletInputStream {
    private final ByteArrayInputStream input;

    BufferedBody(byte[] body) {
      input = new ByteArrayInputStream(body);
    }

    @Override
    public int read() {
      return input.read();
    }

    @Override
    public boolean isFinished() {
      return input.available() == 0;
    }

    @Override
    public boolean isReady() {
      return true;
    }

    @Override
    public void setReadListener(ReadListener listener) {
      throw new UnsupportedOperationException();
    }
  }
}

package com.rebound.v2;

import jakarta.servlet.*;
import jakarta.servlet.http.*;
import java.io.*;
import java.util.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

@Component
public class RequestGuard extends OncePerRequestFilter {
  private static final int MAX_BODY = 65536;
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
    if (path.startsWith("/actuator/")
        && !Set.of("127.0.0.1", "::1", "0:0:0:0:0:0:0:1").contains(request.getRemoteAddr())) {
      reject(response, 404, "not_found");
      return;
    }
    if (!path.startsWith("/api/v1/") && !path.startsWith("/actuator/")) {
      reject(response, 404, "not_found");
      return;
    }
    if (path.startsWith("/api/v1/") && beta.enabled()) {
      UUID token = beta.authenticate(request);
      if (token == null) {
        reject(response, 401, "unauthorized");
        return;
      }
      request.setAttribute("betaTokenId", token);
    }
    if (!allowed(request.getRemoteAddr())) {
      response.setHeader("Retry-After", "60");
      reject(response, 429, "rate_limited");
      return;
    }
    if (Set.of("POST", "PUT", "PATCH").contains(request.getMethod())) {
      byte[] bytes = request.getInputStream().readNBytes(MAX_BODY + 1);
      if (bytes.length > MAX_BODY) {
        reject(response, 413, "request_too_large");
        return;
      }
      HttpServletRequestWrapper wrapper =
          new HttpServletRequestWrapper(request) {
            @Override
            public ServletInputStream getInputStream() {
              ByteArrayInputStream input = new ByteArrayInputStream(bytes);
              return new ServletInputStream() {
                public int read() {
                  return input.read();
                }

                public boolean isFinished() {
                  return input.available() == 0;
                }

                public boolean isReady() {
                  return true;
                }

                public void setReadListener(ReadListener listener) {
                  throw new UnsupportedOperationException();
                }
              };
            }

            @Override
            public BufferedReader getReader() {
              return new BufferedReader(
                  new InputStreamReader(getInputStream(), java.nio.charset.StandardCharsets.UTF_8));
            }
          };
      chain.doFilter(wrapper, response);
    } else chain.doFilter(request, response);
  }

  private synchronized boolean allowed(String address) {
    long minute = System.currentTimeMillis() / 60000;
    windows.entrySet().removeIf(e -> e.getValue().minute() < minute);
    if (!windows.containsKey(address) && windows.size() >= 10000) return false;
    Window old = windows.getOrDefault(address, new Window(minute, 0));
    windows.put(address, new Window(minute, old.count() + 1));
    return old.count() < limit;
  }

  private void reject(HttpServletResponse response, int status, String code) throws IOException {
    response.setStatus(status);
    response.setContentType("application/json");
    response
        .getWriter()
        .write("{\"error\":\"" + code + "\",\"message\":\"Request could not be accepted.\"}");
  }
}

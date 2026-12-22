package com.rebound.v2;

import java.net.URI;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.WebApplicationType;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class ReboundApplication {
  public static void main(String[] args) {
    configureRenderDatabase();
    var application = new SpringApplication(ReboundApplication.class);
    boolean command = Arrays.stream(args).anyMatch(a -> a.startsWith("--rebound.command="));
    if (command) application.setWebApplicationType(WebApplicationType.NONE);
    var context = application.run(args);
    if (command) context.close();
  }

  static void configureRenderDatabase() {
    String configured = System.getenv("RENDER_DATABASE_URL");
    if (configured == null || configured.isBlank()) return;
    DatabaseConnection connection = parseRenderDatabaseUrl(configured);
    System.setProperty("spring.datasource.url", connection.url());
    System.setProperty("spring.datasource.username", connection.username());
    System.setProperty("spring.datasource.password", connection.password());
  }

  static DatabaseConnection parseRenderDatabaseUrl(String configured) {
    URI uri = URI.create(configured);
    if (!("postgresql".equals(uri.getScheme()) || "postgres".equals(uri.getScheme()))
        || uri.getHost() == null || uri.getRawUserInfo() == null
        || uri.getPort() == 0 || uri.getPort() > 65535 || uri.getRawFragment() != null
        || uri.getRawPath() == null || uri.getRawPath().length() < 2)
      throw new IllegalStateException("Invalid Render PostgreSQL connection URL");
    String[] credentials = uri.getRawUserInfo().split(":", 2);
    if (credentials.length != 2) throw new IllegalStateException("Missing database credentials");
    int port = uri.getPort() == -1 ? 5432 : uri.getPort();
    String host = uri.getHost();
    if (host.contains(":") && !host.startsWith("[")) host = "[" + host + "]";
    String query = uri.getRawQuery() == null ? "" : "?" + uri.getRawQuery();
    return new DatabaseConnection("jdbc:postgresql://" + host + ":" + port
        + uri.getRawPath() + query, decode(credentials[0]), decode(credentials[1]));
  }

  record DatabaseConnection(String url, String username, String password) {}

  private static String decode(String value) {
    return URLDecoder.decode(value.replace("+", "%2B"), StandardCharsets.UTF_8);
  }
}

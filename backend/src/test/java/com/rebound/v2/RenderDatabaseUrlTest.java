package com.rebound.v2;

import static org.junit.jupiter.api.Assertions.*;

import org.junit.jupiter.api.Test;

class RenderDatabaseUrlTest {
  @Test
  void defaultsToPostgresPortWhenRenderOmitsIt() {
    var connection = ReboundApplication.parseRenderDatabaseUrl(
        "postgresql://test%2Buser:p%40ss@internal-host/rebound_v2");
    assertEquals("jdbc:postgresql://internal-host:5432/rebound_v2", connection.url());
    assertEquals("test+user", connection.username());
    assertEquals("p@ss", connection.password());
  }

  @Test
  void retainsExplicitPortAndConnectionOptions() {
    var connection = ReboundApplication.parseRenderDatabaseUrl(
        "postgres://tester:secret@internal-host:6432/rebound_v2?sslmode=require");
    assertEquals("jdbc:postgresql://internal-host:6432/rebound_v2?sslmode=require",
        connection.url());
  }

  @Test
  void rejectsZeroPort() {
    assertThrows(IllegalStateException.class, () -> ReboundApplication.parseRenderDatabaseUrl(
        "postgresql://tester:secret@internal-host:0/rebound_v2"));
  }
}

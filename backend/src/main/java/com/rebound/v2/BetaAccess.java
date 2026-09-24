package com.rebound.v2;

import jakarta.servlet.http.HttpServletRequest;
import java.security.SecureRandom;
import java.time.*;
import java.util.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

@Component
public class BetaAccess {
  private final JdbcClient db;
  private final TransactionTemplate transactions;
  private final boolean enabled;
  private final SecureRandom random = new SecureRandom();

  public BetaAccess(
      JdbcClient db,
      TransactionTemplate transactions,
      @Value("${rebound.beta-auth-enabled:false}") boolean enabled,
      @Value("${rebound.environment:local}") String environment) {
    if (environment.equals("production") && !enabled)
      throw new IllegalStateException("Production requires beta bearer authentication");
    this.db = db;
    this.transactions = transactions;
    this.enabled = enabled;
  }

  public boolean enabled() {
    return enabled;
  }

  public IssuedToken issue() {
    byte[] bytes = new byte[32];
    random.nextBytes(bytes);
    String token = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    UUID id = UUID.randomUUID();
    db.sql("INSERT INTO beta_tokens(id,token_hash) VALUES(:id,:hash)")
        .param("id", id)
        .param("hash", Hashes.of(token))
        .update();
    return new IssuedToken(id, token);
  }

  public void revoke(UUID id) {
    if (db.sql("UPDATE beta_tokens SET revoked_at=now() WHERE id=:id AND revoked_at IS NULL")
            .param("id", id)
            .update()
        != 1) throw new NoSuchElementException("Active beta token not found");
  }

  public UUID authenticate(HttpServletRequest request) {
    if (!enabled) return null;
    String header = request.getHeader("Authorization");
    if (header == null || !header.startsWith("Bearer ") || header.length() > 100)
      return null;
    String token = header.substring(7);
    if (!token.matches("[A-Za-z0-9_-]{43}")) return null;
    return db.sql("SELECT id FROM beta_tokens WHERE token_hash=:h AND revoked_at IS NULL")
        .param("h", Hashes.of(token))
        .query(UUID.class)
        .optional()
        .orElse(null);
  }

  public void charge(UUID token, String kind) {
    if (!enabled) return;
    if (token == null || !Set.of("identify", "explanation").contains(kind))
      throw new IllegalArgumentException("Invalid beta request");
    transactions.executeWithoutResult(
        ignored -> {
          // Serialize the two quota writes for this token, even across API replicas.
          db.sql("SELECT id FROM beta_tokens WHERE id=:id AND revoked_at IS NULL FOR UPDATE")
              .param("id", token)
              .query(UUID.class)
              .optional()
              .orElseThrow(QuotaExceeded::new);
          LocalDate day = LocalDate.now(ZoneOffset.UTC);
          OffsetDateTime minute = OffsetDateTime.ofInstant(
              Instant.now().truncatedTo(java.time.temporal.ChronoUnit.MINUTES), ZoneOffset.UTC);
          int dailyLimit = 10;
          if (db.sql("SELECT calls FROM beta_usage WHERE token_id=:id AND kind=:kind AND day=:day")
                  .param("id", token)
                  .param("kind", kind)
                  .param("day", day)
                  .query(Integer.class)
                  .optional()
                  .orElse(0)
              >= dailyLimit) throw new QuotaExceeded();
          if (db.sql("SELECT calls FROM beta_minute_usage WHERE token_id=:id AND minute=:minute")
                  .param("id", token)
                  .param("minute", minute)
                  .query(Integer.class)
                  .optional()
                  .orElse(0)
              >= 5) throw new QuotaExceeded();
          db.sql("INSERT INTO beta_usage(token_id,kind,day,calls) VALUES(:id,:kind,:day,1)"
                  + " ON CONFLICT(token_id,kind,day) DO UPDATE SET calls=beta_usage.calls+1")
              .param("id", token).param("kind", kind).param("day", day).update();
          db.sql("INSERT INTO beta_minute_usage(token_id,minute,calls) VALUES(:id,:minute,1)"
                  + " ON CONFLICT(token_id,minute) DO UPDATE SET calls=beta_minute_usage.calls+1")
              .param("id", token).param("minute", minute).update();
        });
  }

  public static final class QuotaExceeded extends RuntimeException {}
  public record IssuedToken(UUID id, String token) {}
}

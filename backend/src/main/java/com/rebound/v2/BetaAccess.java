package com.rebound.v2;

import java.security.SecureRandom;
import java.time.*;
import java.time.temporal.ChronoUnit;
import java.util.*;
import java.util.concurrent.TimeUnit;
import java.util.regex.Pattern;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.scheduling.annotation.*;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

@Component
@EnableScheduling
public class BetaAccess {
  /** The kinds of AI calls, with how many of each a tester has per day. */
  private static final Map<String, Integer> CALLS_PER_DAY =
      Map.of("identify", 10, "explanation", 10, "photo", 30);

  private static final int CALLS_PER_MINUTE = 5;
  private static final String BEARER = "Bearer ";
  private static final Pattern TOKEN = Pattern.compile("[A-Za-z0-9_-]{43}");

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
    int revoked =
        db.sql("UPDATE beta_tokens SET revoked_at=now() WHERE id=:id AND revoked_at IS NULL")
            .param("id", id)
            .update();
    if (revoked != 1) throw new NoSuchElementException("Active beta token not found");
  }

  /** Deletes a tester's key and usage records, given the key or its ID. */
  public void delete(String keyOrId) {
    transactions.executeWithoutResult(
        ignored -> {
          // Locks out calls that are being counted, as they lock the same row.
          UUID id =
              db.sql("SELECT id FROM beta_tokens WHERE token_hash=:hash OR id::text=:id FOR UPDATE")
                  .param("hash", Hashes.of(keyOrId))
                  .param("id", keyOrId.toLowerCase(Locale.ROOT))
                  .query(UUID.class)
                  .optional()
                  .orElseThrow(() -> new NoSuchElementException("Beta token not found"));
          db.sql("DELETE FROM beta_minute_usage WHERE token_id=:id").param("id", id).update();
          db.sql("DELETE FROM beta_usage WHERE token_id=:id").param("id", id).update();
          db.sql("DELETE FROM beta_tokens WHERE id=:id").param("id", id).update();
        });
  }

  /** The minutes of use only serve the limit per minute, so they are deleted after a day. */
  @Scheduled(initialDelay = 1, fixedDelay = 60, timeUnit = TimeUnit.MINUTES)
  void forgetMinutes() {
    db.sql("DELETE FROM beta_minute_usage WHERE minute<now()-interval '1 day'").update();
  }

  /** Returns the active token's ID, or null when the header does not hold a valid key. */
  public UUID authenticate(String authorization) {
    if (!enabled || authorization == null || !authorization.startsWith(BEARER)) return null;
    String token = authorization.substring(BEARER.length());
    if (!TOKEN.matcher(token).matches()) return null;
    return db.sql("SELECT id FROM beta_tokens WHERE token_hash=:h AND revoked_at IS NULL")
        .param("h", Hashes.of(token))
        .query(UUID.class)
        .optional()
        .orElse(null);
  }

  /**
   * Counts one AI call against the token's daily and per-minute quotas, or refuses it. Returns the
   * day that it counts for.
   */
  public LocalDate charge(UUID token, String kind) {
    LocalDate day = LocalDate.now(ZoneOffset.UTC);
    if (!enabled) return day;
    if (token == null || !CALLS_PER_DAY.containsKey(kind))
      throw new IllegalArgumentException("Invalid beta request");
    transactions.executeWithoutResult(
        ignored -> {
          // Serialize the two quota writes for this token, even across API replicas.
          db.sql("SELECT id FROM beta_tokens WHERE id=:id AND revoked_at IS NULL FOR UPDATE")
              .param("id", token)
              .query(UUID.class)
              .optional()
              .orElseThrow(QuotaExceeded::new);
          chargeDay(token, kind, day);
          chargeMinute(token);
        });
    return day;
  }

  /**
   * Gives back a daily call that cost nothing. The call still counts for its minute, so a request
   * that keeps failing cannot be repeated without limit.
   */
  public void refund(UUID token, String kind, LocalDate day) {
    if (!enabled) return;
    db.sql(
            "UPDATE beta_usage SET calls=calls-1"
                + " WHERE token_id=:id AND kind=:kind AND day=:day AND calls>0")
        .param("id", token)
        .param("kind", kind)
        .param("day", day)
        .update();
  }

  private void chargeDay(UUID token, String kind, LocalDate day) {
    int calls =
        db.sql(
                "INSERT INTO beta_usage(token_id,kind,day,calls) VALUES(:id,:kind,:day,1)"
                    + " ON CONFLICT(token_id,kind,day) DO UPDATE SET calls=beta_usage.calls+1"
                    + " RETURNING calls")
            .param("id", token)
            .param("kind", kind)
            .param("day", day)
            .query(Integer.class)
            .single();
    if (calls > CALLS_PER_DAY.get(kind)) throw new QuotaExceeded(); // Rolls back the increment.
  }

  private void chargeMinute(UUID token) {
    int calls =
        db.sql(
                "INSERT INTO beta_minute_usage(token_id,minute,calls) VALUES(:id,:minute,1)"
                    + " ON CONFLICT(token_id,minute)"
                    + " DO UPDATE SET calls=beta_minute_usage.calls+1 RETURNING calls")
            .param("id", token)
            .param("minute", OffsetDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MINUTES))
            .query(Integer.class)
            .single();
    if (calls > CALLS_PER_MINUTE) throw new QuotaExceeded(); // Rolls back both increments.
  }

  public static final class QuotaExceeded extends RuntimeException {}

  public record IssuedToken(UUID id, String token) {}
}

package com.rebound.v2;

import io.micrometer.core.instrument.MeterRegistry;
import java.time.*;
import java.util.UUID;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

/** A monthly spending ledger, in micro-USD, shared by every API replica. */
@Component
public class AiBudget {
  private static final Logger log = LoggerFactory.getLogger(AiBudget.class);
  private final JdbcClient db;
  private final TransactionTemplate transactions;
  private final MeterRegistry metrics;
  private final long cap;
  private final long alertLevel;

  public AiBudget(JdbcClient db, TransactionTemplate transactions, MeterRegistry metrics,
      @Value("${rebound.ai-budget-usd:50}") long dollars) {
    this.db = db;
    this.transactions = transactions;
    this.metrics = metrics;
    if (dollars < 1 || dollars > 1000) throw new IllegalArgumentException("Invalid AI budget");
    this.cap = dollars * 1_000_000;
    this.alertLevel = cap * 8 / 10;
  }

  /** Holds the highest possible cost before a paid call, or refuses it at the cap. */
  public UUID reserve(String provider, long microUsd) {
    if (microUsd < 1 || microUsd > cap) throw new IllegalArgumentException("Invalid reservation");
    LocalDate month = LocalDate.now(ZoneOffset.UTC).withDayOfMonth(1);
    return transactions.execute(
        ignored -> {
          db.sql("INSERT INTO ai_budget(month) VALUES(:month) ON CONFLICT DO NOTHING")
              .param("month", month).update();
          long used = db.sql("SELECT reserved_micro_usd+spent_micro_usd FROM ai_budget"
                  + " WHERE month=:month FOR UPDATE")
              .param("month", month).query(Long.class).single();
          if (used + microUsd > cap) {
            metrics.counter("rebound.ai.budget_exhausted").increment();
            throw new BudgetExceeded();
          }
          UUID id = UUID.randomUUID();
          db.sql("UPDATE ai_budget SET reserved_micro_usd=reserved_micro_usd+:cost"
                  + " WHERE month=:month")
              .param("cost", microUsd).param("month", month).update();
          db.sql("INSERT INTO ai_budget_reservations(id,month,reserved_micro_usd,provider)"
                  + " VALUES(:id,:month,:cost,:provider)")
              .param("id", id).param("month", month).param("cost", microUsd)
              .param("provider", provider).update();
          if (used < alertLevel && used + microUsd >= alertLevel)
            log.warn("AI and search budget reached 80 percent for {}", month);
          return id;
        });
  }

  /** Replaces a reservation with its actual cost. Settling twice has no effect. */
  public void settle(UUID id, long actualMicroUsd) {
    transactions.executeWithoutResult(
        ignored -> {
          var row = db.sql("SELECT month,reserved_micro_usd FROM ai_budget_reservations"
                  + " WHERE id=:id AND actual_micro_usd IS NULL FOR UPDATE")
              .param("id", id)
              .query((rs, n) -> new Reservation(rs.getDate(1).toLocalDate(), rs.getLong(2)))
              .optional();
          if (row.isEmpty()) return;
          long charged = Math.max(0, actualMicroUsd);
          if (charged > row.get().amount())
            log.error(
                "Provider charge exceeded its reserved maximum;"
                    + " paid calls will stop at the budget cap");
          db.sql("UPDATE ai_budget SET reserved_micro_usd=reserved_micro_usd-:reserved,"
                  + " spent_micro_usd=spent_micro_usd+:actual WHERE month=:month")
              .param("reserved", row.get().amount()).param("actual", charged)
              .param("month", row.get().month()).update();
          db.sql("UPDATE ai_budget_reservations SET actual_micro_usd=:actual WHERE id=:id")
              .param("actual", charged).param("id", id).update();
        });
  }

  /** A failed or uncertain provider request retains its full reservation as spend. */
  public void settleUncertain(UUID id) {
    long amount = db.sql("SELECT reserved_micro_usd FROM ai_budget_reservations WHERE id=:id")
        .param("id", id).query(Long.class).single();
    settle(id, amount);
  }

  private record Reservation(LocalDate month, long amount) {}

  public static final class BudgetExceeded extends RuntimeException {}
}

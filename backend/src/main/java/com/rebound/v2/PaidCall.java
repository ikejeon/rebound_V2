package com.rebound.v2;

import java.time.Duration;
import java.util.UUID;
import java.util.concurrent.Semaphore;
import java.util.concurrent.TimeUnit;

/**
 * A slot for one call to a paid provider, and the highest cost it can have. A call that is never
 * sent costs nothing; one that was sent may be charged even when it fails, so it keeps the full
 * amount until {@link #charge} says what it cost.
 */
final class PaidCall implements AutoCloseable {
  private final AiBudget budget;
  private final long maximum;
  private final Semaphore slots;
  private final AiRequest request;
  private final Deadline deadline;
  private final UUID reservation;
  private long cost;

  /** Waits for a free slot until the deadline, then reserves the cost. */
  PaidCall(
      AiBudget budget,
      String provider,
      long maximum,
      Semaphore slots,
      AiRequest request,
      Deadline deadline) {
    this.budget = budget;
    this.maximum = maximum;
    this.slots = slots;
    this.request = request;
    this.deadline = deadline;
    try {
      if (!slots.tryAcquire(deadline.remaining().toNanos(), TimeUnit.NANOSECONDS))
        throw new AiGateway.Unavailable();
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      throw new AiGateway.Unavailable();
    }
    try {
      reservation = budget.reserve(provider, maximum);
    } catch (RuntimeException e) {
      slots.release();
      throw e;
    }
  }

  /** Records that the call is about to be sent. Returns how long it may take. */
  Duration send(Duration limit) {
    Duration timeout = request.deadline().shorter(limit);
    if (deadline.passed() || timeout.toSeconds() < 1 || !request.callProvider())
      throw new AiGateway.Unavailable();
    cost = maximum;
    return timeout;
  }

  void charge(long microUsd) {
    cost = microUsd;
  }

  @Override
  public void close() {
    try {
      budget.settle(reservation, cost);
    } finally {
      slots.release();
    }
  }
}

package com.rebound.v2;

import java.time.Duration;

/** A monotonic time limit shared by every step of one request. */
record Deadline(long nanoTime) {
  static Deadline after(Duration limit) {
    return new Deadline(System.nanoTime() + limit.toNanos());
  }

  /** The same time limit, or an earlier one for a step that must leave time for the next. */
  Deadline within(Duration limit) {
    return after(shorter(limit));
  }

  /** The given limit, or the time that remains if that is less. */
  Duration shorter(Duration limit) {
    return limit.compareTo(remaining()) < 0 ? limit : remaining();
  }

  Duration remaining() {
    return Duration.ofNanos(Math.max(0, nanoTime - System.nanoTime()));
  }

  boolean passed() {
    return remaining().isZero();
  }
}

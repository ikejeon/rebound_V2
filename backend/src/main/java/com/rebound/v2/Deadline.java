package com.rebound.v2;

import java.time.Duration;

/** A monotonic time limit shared by every step of one request. */
record Deadline(long nanoTime) {
  static Deadline after(Duration limit) {
    return new Deadline(System.nanoTime() + limit.toNanos());
  }

  Duration remaining() {
    return Duration.ofNanos(Math.max(0, nanoTime - System.nanoTime()));
  }

  boolean passed() {
    return remaining().isZero();
  }
}

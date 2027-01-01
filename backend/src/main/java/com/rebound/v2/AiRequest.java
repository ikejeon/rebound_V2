package com.rebound.v2;

import java.time.Duration;

/** What every step of one AI request shares: its time limit, and whether it called a provider. */
final class AiRequest {
  private final Deadline deadline;
  private boolean calledProvider;
  private boolean ended;

  AiRequest(Duration limit) {
    deadline = Deadline.after(limit);
  }

  Deadline deadline() {
    return deadline;
  }

  /** Records a paid call that is about to be sent. False once the request has ended. */
  synchronized boolean callProvider() {
    if (!ended) calledProvider = true;
    return !ended;
  }

  /** Ends the request, so that it can no longer pay for a call. Returns whether it made one. */
  synchronized boolean end() {
    ended = true;
    return calledProvider;
  }
}

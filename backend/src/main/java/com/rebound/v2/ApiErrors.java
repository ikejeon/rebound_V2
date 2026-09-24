package com.rebound.v2;

import java.util.*;
import org.springframework.http.*;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.*;

@RestControllerAdvice
public class ApiErrors {
  @ExceptionHandler({BetaAccess.QuotaExceeded.class, AiBudget.BudgetExceeded.class})
  ResponseEntity<?> limited(RuntimeException e) {
    return ResponseEntity.status(429)
        .header("Retry-After", "60")
        .body(Map.of("error", "rate_limited", "message", "AI is at its beta limit. Basic findings remain available."));
  }
  @ExceptionHandler(IllegalArgumentException.class)
  ResponseEntity<?> badInput(IllegalArgumentException e) {
    return ResponseEntity.badRequest()
        .body(Map.of("error", "invalid_input", "message", e.getMessage()));
  }

  @ExceptionHandler({MethodArgumentNotValidException.class, HttpMessageNotReadableException.class})
  ResponseEntity<?> invalidBody(Exception e) {
    return ResponseEntity.badRequest()
        .body(
            Map.of(
                "error", "invalid_input", "message", "Check the request fields and size limits."));
  }

  @ExceptionHandler(NoSuchElementException.class)
  ResponseEntity<?> missing(NoSuchElementException e) {
    return ResponseEntity.status(404).body(Map.of("error", "not_found", "message", e.getMessage()));
  }
}

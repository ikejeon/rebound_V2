package com.rebound.v2;

import java.util.*;
import org.springframework.http.*;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.*;

@RestControllerAdvice
public class ApiErrors {
  private record ErrorBody(String error, String message) {}

  @ExceptionHandler({BetaAccess.QuotaExceeded.class, AiBudget.BudgetExceeded.class})
  ResponseEntity<?> limited(RuntimeException e) {
    return ResponseEntity.status(HttpStatus.TOO_MANY_REQUESTS)
        .header(HttpHeaders.RETRY_AFTER, "60")
        .body(
            new ErrorBody(
                "rate_limited",
                "AI is at its beta limit. Basic findings remain available."));
  }

  @ExceptionHandler(IllegalArgumentException.class)
  ResponseEntity<?> badInput(IllegalArgumentException e) {
    return ResponseEntity.badRequest().body(new ErrorBody("invalid_input", e.getMessage()));
  }

  @ExceptionHandler({MethodArgumentNotValidException.class, HttpMessageNotReadableException.class})
  ResponseEntity<?> invalidBody(Exception e) {
    return ResponseEntity.badRequest()
        .body(new ErrorBody("invalid_input", "Check the request fields and size limits."));
  }

  @ExceptionHandler(NoSuchElementException.class)
  ResponseEntity<?> missing(NoSuchElementException e) {
    return ResponseEntity.status(HttpStatus.NOT_FOUND)
        .body(new ErrorBody("not_found", e.getMessage()));
  }
}

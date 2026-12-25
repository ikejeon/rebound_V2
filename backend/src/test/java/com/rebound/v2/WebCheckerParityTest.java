package com.rebound.v2;

import static com.rebound.v2.Contracts.*;
import static org.junit.jupiter.api.Assertions.*;

import java.nio.file.*;
import java.util.*;
import org.junit.jupiter.api.Test;

/**
 * The website checks labels in the browser with a copy of this matching. Both are tested against
 * the same recorded results, so a change here that would make them disagree fails.
 *
 * <p>After an intended change, record the results again with {@code mvn test
 * -Dtest=WebCheckerParityTest -Drebound.record=true}, and copy the file to {@code
 * rebound-landing/tests/recorded-results.json}, where the test of the copy reads it.
 */
class WebCheckerParityTest {
  private static final Path RESULTS = Path.of("../reviewed-data/web-checker-results.json");
  private static final Path PACK = Path.of("../reviewed-data/identity-2026-12-23.json");
  private static final Map<String, String> KINDS =
      Map.of(
          "avoidance_conflict", "conflict",
          "possible_avoidance", "possible",
          "unresolved_preference", "unknown");

  record Entry(String raw, String id) {}

  record Found(String kind, String detail) {}

  record Case(
      String label,
      List<String> avoid,
      List<Entry> ingredients,
      List<String> unresolved,
      List<NameSuggestion> suggestions,
      List<Found> findings) {}

  record Results(String version, List<Case> cases) {}

  @Test
  void theWebsiteGetsTheSameResults() throws Exception {
    Pack pack = Json.MAPPER.readValue(Files.readString(PACK), Pack.class);
    Normalizer names = new Normalizer(pack.ingredients(), pack.version());
    Results recorded = Json.MAPPER.readValue(Files.readString(RESULTS), Results.class);
    List<Case> now = recorded.cases().stream().map(c -> check(c, names)).toList();
    if (Boolean.getBoolean("rebound.record")) {
      Files.writeString(RESULTS, written(new Results(pack.version(), now)));
      return;
    }
    assertEquals(pack.version(), recorded.version());
    for (int i = 0; i < now.size(); i++) assertEquals(recorded.cases().get(i), now.get(i));
  }

  private static Case check(Case c, Normalizer names) {
    var label =
        names.resolve(
            new ResolveRequest(null, c.label(), "unknown", "unknown", true, "US"), null);
    return new Case(
        c.label(),
        c.avoid(),
        label.ingredients().stream().map(t -> new Entry(t.raw(), t.ingredientId())).toList(),
        label.unresolved(),
        label.suggestions(),
        AssessmentService.avoidanceFindings(
                new Profile("unknown", c.avoid(), List.of()), label, names)
            .stream()
            .map(f -> new Found(KINDS.get(f.kind()), f.detail()))
            .toList());
  }

  /** One case per line keeps the file reviewable. */
  private static String written(Results results) {
    return "{\"version\": "
        + Json.MAPPER.writeValueAsString(results.version())
        + ",\n\"cases\": [\n"
        + String.join(
            ",\n", results.cases().stream().map(Json.MAPPER::writeValueAsString).toList())
        + "\n]}\n";
  }
}

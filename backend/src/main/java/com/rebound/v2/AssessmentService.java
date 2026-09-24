package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import io.micrometer.core.instrument.MeterRegistry;
import java.time.Instant;
import java.util.*;
import org.springframework.stereotype.Service;
import tools.jackson.databind.json.JsonMapper;

@Service
public class AssessmentService {
  private final CatalogStore store;
  private final MeterRegistry metrics;

  public AssessmentService(CatalogStore store, MeterRegistry metrics) {
    this.store = store;
    this.metrics = metrics;
  }

  public FormulaSnapshot resolve(ResolveRequest request) {
    return resolve(request, store.currentModel());
  }

  private FormulaSnapshot resolve(ResolveRequest request, Model model) {
    Formula catalog =
        request.formulaId() == null || request.formulaId().isBlank()
            ? null
            : store.formula(request.formulaId());
    return new Normalizer(
            store.ingredients(model.normalizationVersion()), model.normalizationVersion())
        .resolve(request, catalog);
  }

  public Assessment assess(AssessmentRequest request) {
    if (!GOALS.containsAll(request.goals()))
      throw new IllegalArgumentException("Unknown skin goal");
    Model model =
        request.modelVersion() == null ? store.currentModel() : store.model(request.modelVersion());
    FormulaSnapshot formula = resolve(request.formula(), model);
    Normalizer dictionary =
        new Normalizer(
            store.ingredients(model.normalizationVersion()), model.normalizationVersion());
    Profile profile = normalizeProfile(request.profile(), dictionary);
    List<Finding> findings = new ArrayList<>();
    Set<String> present = new HashSet<>();
    for (IngredientToken token : formula.ingredients())
      if (token.ingredientId() != null) present.add(token.ingredientId());
    List<String> unmatchedAvoids = new ArrayList<>();
    for (String avoid : profile.avoidIngredients()) {
      Ingredient ingredient = dictionary.identify(avoid);
      if (ingredient == null) {
        unmatchedAvoids.add(avoid);
        findings.add(
            new Finding(
                "unresolved_preference",
                "Avoidance needs clarification",
                "We could not identify “" + avoid + "”. Its absence cannot be established.",
                null,
                List.of()));
      } else if (present.contains(ingredient.id()))
        findings.add(
            new Finding(
                "avoidance_conflict",
                "An ingredient you avoid is listed",
                ingredient.canonicalName()
                    + " is on the confirmed ingredient declaration. This conflicts with your saved"
                    + " preference.",
                ingredient.id(),
                List.of()));
    }
    if (!formula.unresolved().isEmpty())
      findings.add(
          new Finding(
              "incomplete_identity",
              "Some ingredient names need review",
              String.join(", ", formula.unresolved()),
              null,
              List.of()));
    if (!formula.confirmed())
      findings.add(
          new Finding(
              "confirmation_required",
              "Confirm the complete label",
              "Review the ingredient declaration before interpreting an assessment.",
              null,
              List.of()));
    findings.add(
        new Finding(
            "evidence_limit",
            "A label does not describe the entire formulation",
            "Ingredient order does not establish exact concentrations. Formulation and use affect"
                + " which conclusions apply.",
            null,
            List.of("fda-labeling-2026-09")));
    if (!model.status().equals("approved"))
      findings.add(
          new Finding(
              "review_pending",
              "Suitability scores are awaiting scientific review",
              "Ingredient identification and explicit avoidance checks are available. No approved"
                  + " suitability model has been published.",
              null,
              List.of()));

    boolean outside = Set.of("sunscreen", "drug").contains(formula.category());
    List<String> goals = request.goals().stream().distinct().sorted().toList();
    List<GoalAssessment> results = new ArrayList<>();
    for (String goal : goals) {
      GoalAssessment result;
      if (outside)
        result =
            new GoalAssessment(
                goal,
                "outside_scope",
                null,
                "Drug efficacy and sunscreen protection require a separate assessment method.",
                List.of());
      else if (!formula.confirmed()
          || !formula.unresolved().isEmpty()
          || !unmatchedAvoids.isEmpty()
          || formula.category().equals("unknown")
          || formula.useType().equals("unknown")
          || formula.provenance().equals("candidate"))
        result =
            new GoalAssessment(
                goal,
                "insufficient_information",
                null,
                "Confirm the formula, ingredient identities, product category, and how it is used.",
                List.of());
      else if (!model.status().equals("approved"))
        result =
            new GoalAssessment(
                goal,
                "insufficient_information",
                null,
                "Scientific review of the scoring model is pending.",
                List.of());
      else {
        Optional<ScoreRule> match =
            model.rules().stream()
                .filter(
                    r ->
                        r.goal().equals(goal)
                            && r.formulaHash().equals(formula.hash())
                            && r.skinType().equals(profile.skinType())
                            && new TreeSet<>(r.avoidIngredients())
                                .equals(new TreeSet<>(profile.avoidIngredients()))
                            && new TreeSet<>(r.observationKeys()).equals(observationKeys(profile)))
                .findFirst();
        result =
            match
                .map(
                    r ->
                        new GoalAssessment(
                            goal, "assessable", r.score(), r.rationale(), r.evidenceIds()))
                .orElseGet(
                    () ->
                        new GoalAssessment(
                            goal,
                            "insufficient_information",
                            null,
                            "The reviewed model has no applicable assessment for this formula and"
                                + " profile. We do not extrapolate an ingredient score.",
                            List.of()));
      }
      results.add(result);
    }
    boolean complete = !results.isEmpty() && results.stream().allMatch(r -> r.score() != null);
    boolean conflict = findings.stream().anyMatch(f -> f.kind().equals("avoidance_conflict"));
    Integer overall =
        complete && !conflict && model.aggregation().equals("mean_all_selected")
            ? (int)
                Math.round(results.stream().mapToInt(GoalAssessment::score).average().orElseThrow())
            : null;
    String status =
        outside
            ? "outside_scope"
            : conflict ? "conditional" : complete ? "assessable" : "insufficient_information";
    String profileHash = Hashes.of(JsonMapper.builder().build().writeValueAsString(profile));
    String id =
        Hashes.of(
            (formula.formulaId() == null
                    ? "label:" + Normalizer.key(formula.name())
                    : formula.formulaId())
                + "|"
                + formula.hash()
                + "|"
                + profileHash
                + "|"
                + goals
                + "|"
                + model.version()
                + "|"
                + formula.confirmed()
                + "|"
                + formula.provenance());
    metrics.counter("rebound.assessments", "status", status).increment();
    metrics.summary("rebound.unresolved_ingredients").record(formula.unresolved().size());
    return new Assessment(
        id,
        Instant.now().toString(),
        formula,
        profile,
        profileHash,
        model.version(),
        model.evidenceVersion(),
        status,
        overall,
        List.copyOf(results),
        List.copyOf(findings),
        Map.of(
            "identifiedIngredients",
            present.size(),
            "labelEntries",
            formula.ingredients().size(),
            "unresolvedIngredients",
            formula.unresolved().size(),
            "scoredGoals",
            results.stream().filter(r -> r.score() != null).count(),
            "requestedGoals",
            goals.size(),
            "scientificReview",
            model.status()));
  }

  static TreeSet<String> observationKeys(Profile p) {
    return p.observations().stream()
        .map(o -> o.kind() + "=" + o.value())
        .collect(java.util.stream.Collectors.toCollection(TreeSet::new));
  }

  static Profile normalizeProfile(Profile input, Normalizer dictionary) {
    if (input == null) return new Profile("unknown", List.of(), List.of());
    String skinType = input.skinType() == null ? "unknown" : input.skinType();
    if (!Set.of("unknown", "dry", "oily", "combination", "normal").contains(skinType))
      throw new IllegalArgumentException("Unknown skin type");
    List<String> avoids =
        (input.avoidIngredients() == null ? List.<String>of() : input.avoidIngredients())
            .stream()
                .map(
                    a -> {
                      Ingredient i = dictionary.identify(a);
                      return i == null ? Normalizer.key(a) : i.id();
                    })
                .distinct()
                .sorted()
                .toList();
    List<SkinObservation> observations =
        (input.observations() == null ? List.<SkinObservation>of() : input.observations())
            .stream()
                .sorted(
                    Comparator.comparing(SkinObservation::kind)
                        .thenComparing(SkinObservation::value)
                        .thenComparing(SkinObservation::observedAt))
                .toList();
    for (SkinObservation o : observations) {
      if (!o.source().equals("self_report"))
        throw new IllegalArgumentException("Camera-derived observations are not supported yet");
      try {
        Instant.parse(o.observedAt());
      } catch (Exception e) {
        throw new IllegalArgumentException("Observation time must be an ISO timestamp");
      }
    }
    return new Profile(skinType, avoids, observations);
  }
}

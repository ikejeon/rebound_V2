package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import io.micrometer.core.instrument.MeterRegistry;
import java.time.Instant;
import java.time.format.DateTimeParseException;
import java.util.*;
import java.util.stream.Collectors;
import org.springframework.stereotype.Service;

@Service
public class AssessmentService {
  private static final Set<String> SKIN_TYPES =
      Set.of("unknown", "dry", "oily", "combination", "normal");
  private static final Set<String> OUTSIDE_SCOPE_CATEGORIES = Set.of("sunscreen", "drug");

  private final CatalogStore store;
  private final MeterRegistry metrics;

  public AssessmentService(CatalogStore store, MeterRegistry metrics) {
    this.store = store;
    this.metrics = metrics;
  }

  public FormulaSnapshot resolve(ResolveRequest request) {
    return resolve(request, dictionary(store.currentModel()));
  }

  private FormulaSnapshot resolve(ResolveRequest request, Normalizer dictionary) {
    boolean custom = request.formulaId() == null || request.formulaId().isBlank();
    return dictionary.resolve(request, custom ? null : store.formula(request.formulaId()));
  }

  private Normalizer dictionary(Model model) {
    return new Normalizer(
        store.ingredients(model.normalizationVersion()), model.normalizationVersion());
  }

  public Assessment assess(AssessmentRequest request) {
    if (!GOALS.containsAll(request.goals()))
      throw new IllegalArgumentException("Unknown skin goal");
    Model model =
        request.modelVersion() == null ? store.currentModel() : store.model(request.modelVersion());
    Normalizer dictionary = dictionary(model);
    FormulaSnapshot formula = resolve(request.formula(), dictionary);
    Profile profile = normalizeProfile(request.profile(), dictionary);
    Set<String> present =
        formula.ingredients().stream()
            .map(IngredientToken::ingredientId)
            .filter(Objects::nonNull)
            .collect(Collectors.toSet());

    List<Finding> findings = new ArrayList<>(avoidanceFindings(profile, present, dictionary));
    boolean conflict = findings.stream().anyMatch(f -> f.kind().equals("avoidance_conflict"));
    boolean unmatchedAvoid =
        findings.stream().anyMatch(f -> f.kind().equals("unresolved_preference"));
    findings.addAll(labelFindings(formula, model));

    List<String> goals = request.goals().stream().distinct().sorted().toList();
    List<GoalAssessment> results =
        goals.stream()
            .map(goal -> assessGoal(goal, formula, profile, model, unmatchedAvoid))
            .toList();
    long scored = results.stream().filter(r -> r.score() != null).count();
    boolean complete = !results.isEmpty() && scored == results.size();
    String status = status(formula, conflict, complete);
    String profileHash = Hashes.of(Json.MAPPER.writeValueAsString(profile));

    metrics.counter("rebound.assessments", "status", status).increment();
    metrics.summary("rebound.unresolved_ingredients").record(formula.unresolved().size());
    return new Assessment(
        assessmentId(formula, profileHash, goals, model),
        Instant.now().toString(),
        formula,
        profile,
        profileHash,
        model.version(),
        model.evidenceVersion(),
        status,
        complete && !conflict ? overallScore(results, model) : null,
        results,
        List.copyOf(findings),
        Map.of(
            "identifiedIngredients", present.size(),
            "labelEntries", formula.ingredients().size(),
            "unresolvedIngredients", formula.unresolved().size(),
            "scoredGoals", scored,
            "requestedGoals", goals.size(),
            "scientificReview", model.status()));
  }

  private static List<Finding> avoidanceFindings(
      Profile profile, Set<String> present, Normalizer dictionary) {
    List<Finding> findings = new ArrayList<>();
    for (String avoid : profile.avoidIngredients()) {
      Ingredient ingredient = dictionary.identify(avoid);
      if (ingredient == null)
        findings.add(
            new Finding(
                "unresolved_preference",
                "Avoidance needs clarification",
                "We could not identify “" + avoid + "”. Its absence cannot be established.",
                null,
                List.of()));
      else if (present.contains(ingredient.id()))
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
    return findings;
  }

  private static List<Finding> labelFindings(FormulaSnapshot formula, Model model) {
    List<Finding> findings = new ArrayList<>();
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
    if (!model.approved())
      findings.add(
          new Finding(
              "review_pending",
              "Suitability scores are awaiting scientific review",
              "Ingredient identification and explicit avoidance checks are available. No approved"
                  + " suitability model has been published.",
              null,
              List.of()));
    return findings;
  }

  private static GoalAssessment assessGoal(
      String goal, FormulaSnapshot formula, Profile profile, Model model, boolean unmatchedAvoid) {
    if (outsideScope(formula))
      return new GoalAssessment(
          goal,
          "outside_scope",
          null,
          "Drug efficacy and sunscreen protection require a separate assessment method.",
          List.of());
    if (!formula.confirmed()
        || !formula.unresolved().isEmpty()
        || unmatchedAvoid
        || formula.category().equals("unknown")
        || formula.useType().equals("unknown")
        || formula.provenance().equals("candidate"))
      return insufficient(
          goal,
          "Confirm the formula, ingredient identities, product category, and how it is used.");
    if (!model.approved())
      return insufficient(goal, "Scientific review of the scoring model is pending.");
    return model.rules().stream()
        .filter(rule -> rule.goal().equals(goal) && applies(rule, formula, profile))
        .findFirst()
        .map(
            rule ->
                new GoalAssessment(
                    goal, "assessable", rule.score(), rule.rationale(), rule.evidenceIds()))
        .orElseGet(
            () ->
                insufficient(
                    goal,
                    "The reviewed model has no applicable assessment for this formula and"
                        + " profile. We do not extrapolate an ingredient score."));
  }

  private static GoalAssessment insufficient(String goal, String reason) {
    return new GoalAssessment(goal, "insufficient_information", null, reason, List.of());
  }

  private static boolean applies(ScoreRule rule, FormulaSnapshot formula, Profile profile) {
    return rule.formulaHash().equals(formula.hash())
        && rule.skinType().equals(profile.skinType())
        && Set.copyOf(rule.avoidIngredients()).equals(Set.copyOf(profile.avoidIngredients()))
        && Set.copyOf(rule.observationKeys()).equals(observationKeys(profile));
  }

  private static Set<String> observationKeys(Profile profile) {
    return profile.observations().stream()
        .map(o -> o.kind() + "=" + o.value())
        .collect(Collectors.toSet());
  }

  private static boolean outsideScope(FormulaSnapshot formula) {
    return OUTSIDE_SCOPE_CATEGORIES.contains(formula.category());
  }

  private static String status(FormulaSnapshot formula, boolean conflict, boolean complete) {
    if (outsideScope(formula)) return "outside_scope";
    if (conflict) return "conditional";
    return complete ? "assessable" : "insufficient_information";
  }

  private static Integer overallScore(List<GoalAssessment> results, Model model) {
    if (!model.aggregation().equals("mean_all_selected")) return null;
    return (int)
        Math.round(results.stream().mapToInt(GoalAssessment::score).average().orElseThrow());
  }

  /** Stable for identical inputs and versions; saved snapshots on devices are keyed by it. */
  private static String assessmentId(
      FormulaSnapshot formula, String profileHash, List<String> goals, Model model) {
    String product =
        formula.formulaId() == null
            ? "label:" + Normalizer.key(formula.name())
            : formula.formulaId();
    return Hashes.of(
        String.join(
            "|",
            product,
            formula.hash(),
            profileHash,
            goals.toString(),
            model.version(),
            String.valueOf(formula.confirmed()),
            formula.provenance()));
  }

  private static Profile normalizeProfile(Profile input, Normalizer dictionary) {
    if (input == null) return new Profile("unknown", List.of(), List.of());
    String skinType = input.skinType() == null ? "unknown" : input.skinType();
    if (!SKIN_TYPES.contains(skinType))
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
      } catch (DateTimeParseException e) {
        throw new IllegalArgumentException("Observation time must be an ISO timestamp");
      }
    }
    return new Profile(skinType, avoids, observations);
  }
}

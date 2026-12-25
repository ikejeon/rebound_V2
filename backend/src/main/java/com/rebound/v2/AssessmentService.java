package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import com.rebound.v2.IngredientGroup.Relation;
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
    return resolve(request, store.dictionary(store.currentModel().normalizationVersion()));
  }

  private FormulaSnapshot resolve(ResolveRequest request, Normalizer dictionary) {
    boolean custom = request.formulaId() == null || request.formulaId().isBlank();
    return dictionary.resolve(request, custom ? null : store.formula(request.formulaId()));
  }

  public Assessment assess(AssessmentRequest request) {
    if (!GOALS.containsAll(request.goals()))
      throw new IllegalArgumentException("Unknown skin goal");
    Model model =
        request.modelVersion() == null ? store.currentModel() : store.model(request.modelVersion());
    Normalizer dictionary = store.dictionary(model.normalizationVersion());
    FormulaSnapshot formula = resolve(request.formula(), dictionary);
    Profile profile = normalizeProfile(request.profile(), dictionary);
    Set<String> present =
        formula.ingredients().stream()
            .map(IngredientToken::ingredientId)
            .filter(Objects::nonNull)
            .collect(Collectors.toSet());

    List<Finding> findings =
        new ArrayList<>(avoidanceFindings(request.profile(), formula, dictionary));
    boolean conflict = findings.stream().anyMatch(f -> f.kind().equals("avoidance_conflict"));
    // Every avoidance finding except a conflict is a question the user still has to answer.
    boolean unclearAvoid = findings.stream().anyMatch(f -> !f.kind().equals("avoidance_conflict"));
    findings.addAll(labelFindings(formula, model));

    List<String> goals = request.goals().stream().distinct().sorted().toList();
    List<GoalAssessment> results =
        goals.stream()
            .map(goal -> assessGoal(goal, formula, profile, model, unclearAvoid))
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

  /** Checks each avoided name as the user typed it, which also matches names not in the pack. */
  private static List<Finding> avoidanceFindings(
      Profile profile, FormulaSnapshot formula, Normalizer dictionary) {
    if (profile == null || profile.avoidIngredients() == null) return List.of();
    Map<String, Finding> findings = new LinkedHashMap<>();
    for (String avoided : profile.avoidIngredients()) {
      Ingredient ingredient = dictionary.identify(avoided);
      findings.computeIfAbsent(
          dictionary.identity(avoided),
          id -> avoidanceFinding(avoided.strip(), ingredient, formula, dictionary));
    }
    return List.copyOf(findings.values());
  }

  /** Null when the ingredient is recognized and nothing on the label resembles it. */
  private static Finding avoidanceFinding(
      String avoided, Ingredient ingredient, FormulaSnapshot formula, Normalizer dictionary) {
    IngredientGroup group = IngredientGroup.named(avoided);
    if (group != null) {
      Finding found = groupFinding(group, avoided, formula);
      if (found != null) return found;
    }
    // "BHA (beta hydroxy acid)" names a group, not the preservative BHA.
    String id = ingredient == null || group != null ? null : ingredient.id();
    String name = Normalizer.key(avoided);
    Map<Relation, Set<String>> related = new LinkedHashMap<>();
    for (IngredientToken token : formula.ingredients()) {
      boolean sameName = group == null && Normalizer.key(token.raw()).equals(name);
      if (sameName || (id != null && id.equals(token.ingredientId())))
        return new Finding(
            "avoidance_conflict",
            "An ingredient you avoid is listed",
            sameName
                ? "“" + token.raw() + "” is on this label, and you asked to avoid it."
                : "“" + token.raw() + "” is on this label. It is another way to write “" + avoided
                    + "”, which you asked to avoid.",
            id,
            List.of());
      Relation relation = relation(avoided, group, token, dictionary);
      if (relation != null)
        related
            .computeIfAbsent(relation, r -> new LinkedHashSet<>())
            .add("“" + token.raw() + "”");
    }
    if (!related.isEmpty())
      return new Finding(
          "possible_avoidance",
          "Check for an ingredient you avoid",
          "You avoid “" + avoided + "”. This label lists "
              + related.entrySet().stream()
                  .map(
                      e ->
                          String.join(", ", e.getValue())
                              + ", "
                              + (e.getValue().size() == 1 ? e.getKey().one() : e.getKey().many()))
                  .collect(Collectors.joining(", and "))
              + ".",
          id,
          List.of());
    Finding misread = misreadFinding(avoided, id, group, formula, dictionary);
    if (misread != null) return misread;
    if (ingredient != null || group != null) return null;
    return new Finding(
        "unresolved_preference",
        "We couldn't check one of your avoided ingredients",
        "“" + avoided + "” isn't an ingredient name we recognize, so we can't say whether it is on"
            + " this label. Try the name printed on product labels.",
        null,
        List.of());
  }

  /** How an entry that is not the avoided ingredient may still concern it, or null if it doesn't. */
  private static Relation relation(
      String avoided, IngredientGroup group, IngredientToken token, Normalizer dictionary) {
    for (String name : List.of(token.raw(), token.name())) {
      Relation relation = IngredientGroup.relation(avoided, name);
      if (relation != null) return relation;
    }
    if (dictionary.sharesColorNumber(token.raw(), avoided))
      return new Relation("which can be the number for that color");
    IngredientGroup listed = IngredientGroup.named(token.raw());
    // A list names each member, so "parabens" alone is more likely from "no sulfates, parabens".
    if (group != null && listed == group)
      return new Relation("which may be part of a claim to be free of them");
    if ((group != null && group.includes(token.raw()))
        || dictionary.mentions(token.raw(), avoided)
        || (listed != null && dictionary.namesFor(avoided).stream().anyMatch(listed::includes)))
      return new Relation("which may be related or may be a different ingredient");
    return dictionary.canBeSamePlant(token.raw(), avoided)
        ? new Relation("which may come from the same plant or a close relative")
        : null;
  }

  /**
   * Null when no unrecognized entry is close to a name of the avoided ingredient or group. An entry
   * can hold several names that a camera ran together, so each part of it counts.
   */
  private static Finding misreadFinding(
      String avoided,
      String id,
      IngredientGroup group,
      FormulaSnapshot formula,
      Normalizer dictionary) {
    Map<String, String> entries = new LinkedHashMap<>();
    for (NameSuggestion suggestion : formula.suggestions()) {
      String raw = suggestion.raw();
      // "No Fragrance" is close to "Fragrance" and says the opposite.
      if (!Normalizer.withoutClaims(raw).equals(raw)) continue;
      for (String name : Normalizer.splitIngredients(suggestion.proposedName()))
        if ((id != null && id.equals(dictionary.identity(name)))
            || (group != null && group.includes(name)))
          entries.putIfAbsent(raw, "which may be “" + name + "”");
    }
    for (String entry : formula.unresolved())
      if (group == null ? dictionary.resembles(entry, avoided) : group.resembles(entry))
        entries.putIfAbsent(entry, "which may include “" + avoided + "”");
    if (entries.isEmpty()) return null;
    String listed =
        entries.entrySet().stream()
            .map(entry -> "“" + entry.getKey() + "”, " + entry.getValue())
            .collect(Collectors.joining(", and "));
    return new Finding(
        "possible_avoidance",
        "Check for an ingredient you avoid",
        "You avoid “" + avoided + "”. This label lists " + listed
            + ". Check the spelling on your product.",
        id,
        List.of());
  }

  /**
   * Null when the label does not list a member of the group for certain. A recognized entry counts by
   * what it is and not by what else it says, as in "Cod Liver Oil (contains Vitamin A)".
   */
  private static Finding groupFinding(
      IngredientGroup group, String avoided, FormulaSnapshot formula) {
    List<String> members =
        formula.ingredients().stream()
            .filter(
                token -> group.includes(token.name()) && !Normalizer.hasOpenClaim(token.name()))
            .map(token -> "“" + token.raw() + "”")
            .distinct()
            .toList();
    if (members.isEmpty()) return null;
    return new Finding(
        "avoidance_conflict",
        "An ingredient you avoid is listed",
        String.join(", ", members)
            + (members.size() == 1
                ? " is on this label. It is " + group.one
                : " are on this label. They are " + group.many)
            + ", and you asked to avoid “" + avoided + "”.",
        null,
        List.of());
  }

  private static List<Finding> labelFindings(FormulaSnapshot formula, Model model) {
    List<Finding> findings = new ArrayList<>();
    if (!formula.unresolved().isEmpty())
      findings.add(
          new Finding(
              "incomplete_identity",
              "Some names weren't recognized",
              String.join(", ", formula.unresolved()),
              null,
              List.of()));
    if (!formula.confirmed())
      findings.add(
          new Finding(
              "confirmation_required",
              "Check the label first",
              "Compare the list with your product before relying on this result.",
              null,
              List.of()));
    findings.add(
        new Finding(
            "evidence_limit",
            "What a label can't tell you",
            "The order of ingredients doesn't show exact amounts. How a product feels and works"
                + " also depends on the whole formula and how you use it.",
            null,
            List.of("fda-labeling-2026-09")));
    if (!model.approved())
      findings.add(
          new Finding(
              "review_pending",
              "There is no suitability score yet",
              "Rebound won't score a product until scientists have reviewed how the score is worked"
                  + " out. Until then it checks names and the ingredients you avoid.",
              null,
              List.of()));
    return findings;
  }

  private static GoalAssessment assessGoal(
      String goal, FormulaSnapshot formula, Profile profile, Model model, boolean unclearAvoid) {
    if (outsideScope(formula))
      return new GoalAssessment(
          goal,
          "outside_scope",
          null,
          "Drug efficacy and sunscreen protection require a separate assessment method.",
          List.of());
    if (!formula.confirmed()
        || !formula.unresolved().isEmpty()
        || unclearAvoid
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
                .map(dictionary::identity)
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

package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import java.net.URI;
import java.util.*;

/** Publication rules for a reviewed data pack. Nothing is stored unless every rule passes. */
final class PackValidator {
  private static final int REQUIRED_REVIEWERS = 2;

  private PackValidator() {}

  static void validate(Pack pack) {
    if (pack == null
        || pack.version() == null
        || pack.model() == null
        || !pack.version().equals(pack.model().normalizationVersion()))
      throw new IllegalArgumentException("Pack/model normalization versions must agree");
    Objects.requireNonNull(pack.ingredients());
    Objects.requireNonNull(pack.evidence());
    Objects.requireNonNull(pack.formulas());
    validateIngredients(pack.ingredients());
    Map<String, Evidence> evidence = validateEvidence(pack.evidence());
    pack.formulas().forEach(PackValidator::validateFormula);
    validateModel(pack.model());
    validateRules(pack.model(), evidence);
  }

  private static void validateIngredients(List<Ingredient> ingredients) {
    Set<String> ids = new HashSet<>();
    Map<String, String> aliases = new HashMap<>();
    for (Ingredient i : ingredients) {
      if (!ids.add(i.id())) throw new IllegalArgumentException("Duplicate ingredient id");
      for (String name : Normalizer.allNames(i)) {
        String prior = aliases.putIfAbsent(Normalizer.key(name), i.id());
        if (prior != null && !prior.equals(i.id()))
          throw new IllegalArgumentException("Ambiguous ingredient alias: " + name);
      }
    }
  }

  private static Map<String, Evidence> validateEvidence(List<Evidence> evidence) {
    Map<String, Evidence> byId = new HashMap<>();
    for (Evidence e : evidence) {
      if (byId.putIfAbsent(e.id(), e) != null || !httpUrl(e.url()))
        throw new IllegalArgumentException("Invalid evidence source");
    }
    return byId;
  }

  private static void validateFormula(Formula f) {
    if (blank(f.ingredientsText())
        || !httpUrl(f.sourceUrl())
        || !Set.of("candidate", "source_checked").contains(f.status())
        || !CATEGORIES.contains(f.category()))
      throw new IllegalArgumentException("Invalid formula/source");
    if (f.barcode() != null) Barcode.normalize(f.barcode());
  }

  private static void validateModel(Model m) {
    if (!Set.of("pending_review", "approved").contains(m.status())
        || !GOALS.containsAll(m.supportedGoals()))
      throw new IllegalArgumentException("Invalid assessment model");
    if (!Set.of("none", "mean_all_selected").contains(m.aggregation()))
      throw new IllegalArgumentException("Unsupported aggregation");
    if (!m.approved()) return;
    long reviewers =
        m.reviews().stream().map(Review::reviewer).filter(r -> !blank(r)).distinct().count();
    if (reviewers < REQUIRED_REVIEWERS
        || !httpUrl(m.validationReportUrl())
        || !httpUrl(m.rubricUrl())
        || m.rules().isEmpty())
      throw new IllegalArgumentException(
          "Approved models require two reviewers, a rubric, validation report, and rules");
    for (Review r : m.reviews())
      if (blank(r.discipline()) || blank(r.reviewedAt()) || !httpUrl(r.protocolUrl()))
        throw new IllegalArgumentException("Incomplete scientific review");
  }

  private static void validateRules(Model model, Map<String, Evidence> evidence) {
    Set<String> keys = new HashSet<>();
    for (ScoreRule rule : model.rules()) {
      if (rule.score() < 0
          || rule.score() > 100
          || !model.supportedGoals().contains(rule.goal())
          || rule.formulaHash() == null
          || !rule.formulaHash().matches("[a-f0-9]{64}")
          || rule.skinType() == null
          || blank(rule.rationale())
          || rule.evidenceIds().isEmpty()
          || !evidence.keySet().containsAll(rule.evidenceIds()))
        throw new IllegalArgumentException("Invalid score rule");
      String key =
          rule.goal()
              + rule.formulaHash()
              + rule.skinType()
              + new TreeSet<>(rule.avoidIngredients())
              + new TreeSet<>(rule.observationKeys());
      if (!keys.add(key)) throw new IllegalArgumentException("Overlapping approved rules");
      if (model.approved()
          && !rule.evidenceIds().stream().map(evidence::get).allMatch(PackValidator::reviewed))
        throw new IllegalArgumentException("Scored evidence needs review");
    }
  }

  private static boolean reviewed(Evidence e) {
    return !blank(e.reviewedBy()) && !blank(e.reviewedAt());
  }

  private static boolean blank(String s) {
    return s == null || s.isBlank();
  }

  private static boolean httpUrl(String url) {
    if (url == null) return false;
    try {
      URI uri = URI.create(url);
      return uri.getScheme() != null
          && Set.of("https", "http").contains(uri.getScheme())
          && uri.getHost() != null;
    } catch (IllegalArgumentException e) {
      return false;
    }
  }
}

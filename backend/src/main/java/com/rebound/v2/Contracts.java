package com.rebound.v2;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.util.List;
import java.util.Map;

public final class Contracts {
  private Contracts() {}

  public static final List<String> GOALS =
      List.of(
          "hydration",
          "dryness",
          "barrier_support",
          "sensitivity",
          "oiliness",
          "breakouts",
          "pigmentation",
          "texture",
          "visible_aging");
  public static final List<String> CATEGORIES =
      List.of(
          "cleanser",
          "moisturizer",
          "serum",
          "essence",
          "toner",
          "face_oil",
          "mask",
          "sunscreen",
          "drug",
          "unknown");

  public record Ingredient(
      String id, String canonicalName, List<String> aliases, String identitySource) {}

  public record Evidence(
      String id,
      String title,
      String url,
      String kind,
      String summary,
      String reviewedBy,
      String reviewedAt,
      Map<String, String> applicability) {}

  public record Formula(
      String id,
      String name,
      String brand,
      String barcode,
      String market,
      String category,
      String useType,
      String ingredientsText,
      String sourceUrl,
      String retrievedAt,
      String status,
      Map<String, Double> concentrations) {}

  public record ResolveRequest(
      @Size(max = 100) String formulaId,
      @Size(max = 12000) String ingredientsText,
      @NotBlank @Size(max = 30) String category,
      @NotBlank @Size(max = 30) String useType,
      boolean confirmed,
      @Size(max = 5) String market,
      @Size(max = 200) String labelName) {
    public ResolveRequest(
        String formulaId,
        String ingredientsText,
        String category,
        String useType,
        boolean confirmed,
        String market) {
      this(formulaId, ingredientsText, category, useType, confirmed, market, null);
    }
  }

  public record IngredientToken(String raw, String ingredientId, String name) {}

  /** A known name that an unrecognized label entry may be a misspelling or misreading of. */
  public record NameSuggestion(int tokenIndex, String raw, String proposedName) {}

  public record FormulaSnapshot(
      String formulaId,
      String name,
      String brand,
      String market,
      String category,
      String useType,
      String rawText,
      List<IngredientToken> ingredients,
      List<String> unresolved,
      List<NameSuggestion> suggestions,
      boolean confirmed,
      String provenance,
      String sourceUrl,
      String retrievedAt,
      Map<String, Double> concentrations,
      String normalizationVersion,
      String hash) {}

  public record SkinObservation(
      @NotBlank @Size(max = 50) String kind,
      @NotBlank @Size(max = 100) String value,
      @NotBlank @Pattern(regexp = "self_report") String source,
      @NotBlank @Size(max = 40) String observedAt) {}

  public record Profile(
      @Size(max = 30) String skinType,
      @Size(max = 40) List<@NotBlank @Size(max = 100) String> avoidIngredients,
      @Size(max = 30) List<@NotNull @Valid SkinObservation> observations) {}

  public record AssessmentRequest(
      @NotNull @Valid ResolveRequest formula,
      @Valid Profile profile,
      @NotNull @Size(max = 9) List<@NotBlank @Size(max = 40) String> goals,
      @Size(max = 100) String modelVersion) {}

  public record Finding(
      String kind, String title, String detail, String ingredientId, List<String> evidenceIds) {}

  public record GoalAssessment(
      String goal, String status, Integer score, String reason, List<String> evidenceIds) {}

  public record Assessment(
      String id,
      String assessedAt,
      FormulaSnapshot formula,
      Profile profile,
      String profileHash,
      String modelVersion,
      String evidenceVersion,
      String status,
      Integer overallScore,
      List<GoalAssessment> goals,
      List<Finding> findings,
      Map<String, Object> coverage) {}

  // Every numerical rule is a complete, reviewer-approved profile/formula case.
  // No generic ingredient weights, trained predictions, or default scores exist.
  public record ScoreRule(
      String id,
      String goal,
      String formulaHash,
      String skinType,
      List<String> avoidIngredients,
      List<String> observationKeys,
      int score,
      List<String> evidenceIds,
      String rationale) {}

  public record Review(String reviewer, String discipline, String reviewedAt, String protocolUrl) {}

  public record Model(
      String version,
      String evidenceVersion,
      String normalizationVersion,
      String status,
      List<String> supportedGoals,
      List<Review> reviews,
      List<ScoreRule> rules,
      String aggregation,
      String validationReportUrl,
      String rubricUrl) {
    boolean approved() {
      return "approved".equals(status);
    }
  }

  public record Pack(
      String version,
      List<Ingredient> ingredients,
      List<Evidence> evidence,
      List<Formula> formulas,
      Model model) {}
}

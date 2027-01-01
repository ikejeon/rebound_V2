package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.util.List;

public final class AiContracts {
  private AiContracts() {}

  public record Source(String id, String title, String url, String excerpt,
      String retrievedAt, String contentHash, String provenance) {}
  public record Claim(String text, String ingredient, List<String> sourceIds) {}
  public record IdentitySuggestion(int tokenIndex, String raw, String proposedName,
      List<String> sourceIds) {}
  public record Knowledge(String revision, String cacheKey, String status,
      List<Source> sources, List<Claim> claims, List<IdentitySuggestion> suggestions,
      String createdAt, String expiresAt) {}
  public record IdentityResult(String formulaHash, String status,
      List<IdentitySuggestion> suggestions, List<String> unresolved, List<Source> sources,
      String knowledgeRevision) {}
  /** The ingredient names in a photo. None when it shows no list; unsure ones are also in it. */
  public record LabelReading(String status, List<String> ingredients, List<String> unsure,
      boolean complete) {}
  public record ExplanationRequest(
      @NotNull @Valid AssessmentRequest assessment,
      @Size(max = 100) String knowledgeRevision) {}
  public record Explanation(String status, String assessmentId, String explanationId,
      String knowledgeRevision, String summary, List<String> summarySourceIds, List<Claim> claims,
      List<String> conflicts, List<Source> sources, List<String> uncovered,
      String model, String promptVersion, String generatedAt, String reason) {}
}

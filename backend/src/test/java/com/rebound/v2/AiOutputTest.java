package com.rebound.v2;

import static com.rebound.v2.AiContracts.*;
import static com.rebound.v2.Contracts.*;
import static org.junit.jupiter.api.Assertions.*;

import com.rebound.v2.AiOutput.InvalidResponse;
import java.util.*;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class AiOutputTest {
  private static final List<IngredientToken> LABEL =
      List.of(
          new IngredientToken("Aqua", "water", "Water"),
          new IngredientToken("Glycerol X", null, "Glycerol X"));
  private static final List<Source> SOURCES =
      List.of(
          new Source("s1", "Glycerin", "https://fda.gov/a", "Glycerin is a humectant.", "", "", ""),
          new Source("s2", "Water", "https://fda.gov/b", "A solvent.", "", "", ""));

  private static AiOutput output(String field, Object value) {
    return new AiOutput(Collections.singletonMap(field, value), LABEL, SOURCES);
  }

  private static AiOutput claim(String text, String ingredient, Object sourceIds) {
    return output(
        "claims", List.of(Map.of("text", text, "ingredient", ingredient, "sourceIds", sourceIds)));
  }

  private static AiOutput suggestion(Object index, String name, Object sourceIds) {
    return output(
        "suggestions",
        List.of(Map.of("tokenIndex", index, "proposedName", name, "sourceIds", sourceIds)));
  }

  @Test
  void acceptsCitedClaimsForLabelOrCanonicalNames() {
    assertEquals(
        List.of(new Claim("A humectant.", "WATER", List.of("s1", "s2"))),
        claim(" A humectant. ", "WATER", List.of("s1", "s2")).claims());
    assertEquals(1, claim("A solvent.", "aqua", List.of("s2")).claims().size());
    assertEquals(List.of(), output("claims", List.of()).claims());
  }

  @Test
  void rejectsUncitedMisattributedOrMalformedClaims() {
    for (AiOutput invalid :
        List.of(
            claim("A humectant.", "Retinol", List.of("s1")),
            claim("A humectant.", "Water", List.of()),
            claim("A humectant.", "Water", List.of("made-up")),
            claim("A humectant.", "Water", List.of("s1", "s2", "s1", "s2")),
            claim("A humectant.", "Water", "s1"),
            claim(" ", "Water", List.of("s1")),
            claim("x".repeat(401), "Water", List.of("s1")),
            output("claims", null),
            output("claims", List.of("text")),
            output("claims", Collections.nCopies(13, Map.of())))) {
      assertThrows(InvalidResponse.class, invalid::claims);
    }
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "Contains 2.5 % glycerin",
        "It TREATS acne",
        "A treatment",
        "Cures dryness",
        "Used to diagnose\nskin",
        "Offers SPF",
        "At this concentration",
        "Its score is high"
      })
  void rejectsMedicalConcentrationAndScoreLanguage(String text) {
    assertThrows(InvalidResponse.class, () -> output("summary", text).summary());
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "cure", "treat", "treatment", "diagnose", "diagnosis", "SPF", "concentration", "score",
        "rating"
      })
  void theModelIsToldEveryRejectedWord(String word) {
    assertThrows(InvalidResponse.class, () -> output("summary", "One " + word).summary());
    assertTrue(AiOutput.rules("the label").contains(word));
  }

  @ParameterizedTest
  @ValueSource(strings = {"May support a secure barrier", "One of 3 humectants", "Underscores care"})
  void permitsWordsThatOnlyContainProhibitedOnes(String text) {
    assertEquals(text, output("summary", text).summary());
  }

  @Test
  void suggestionsNeedAnUnidentifiedTokenAndASourceNamingTheCorrection() {
    assertEquals(
        List.of(new IdentitySuggestion(1, "Glycerol X", "glycerin", List.of("s1"))),
        suggestion(1, "glycerin", List.of("s1")).suggestions());
    for (AiOutput invalid :
        List.of(
            suggestion(0, "Glycerin", List.of("s1")),
            suggestion(1, "Glycerin", List.of("s2")),
            suggestion(2, "Glycerin", List.of("s1")),
            suggestion(-1, "Glycerin", List.of("s1")),
            suggestion("1", "Glycerin", List.of("s1")))) {
      assertThrows(InvalidResponse.class, invalid::suggestions);
    }
  }
}

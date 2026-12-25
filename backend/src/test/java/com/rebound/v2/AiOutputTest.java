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
          new IngredientToken("Glycerol", "glycerin", "Glycerin"),
          new IngredientToken("Aqua", "water", "Water"),
          new IngredientToken("Azelic Acid", null, "Azelic Acid"));
  private static final Normalizer DICTIONARY =
      new Normalizer(
          List.of(
              new Ingredient("water", "Water", List.of("Aqua"), "https://fda.gov"),
              new Ingredient("glycerin", "Glycerin", List.of("Glycerol"), "https://fda.gov")),
          "test");
  private static final List<Source> SOURCES =
      List.of(
          new Source("s1", "Glycerin", "https://fda.gov/a", "Glycerin is a humectant.", "", "", ""),
          new Source("s2", "Azelaic acid", "https://fda.gov/b", "A diacid.", "", "", ""));

  private static AiOutput output(String field, Object value) {
    return new AiOutput(Collections.singletonMap(field, value), LABEL, SOURCES, DICTIONARY);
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
        List.of(new Claim("Glycerin holds water.", "GLYCERIN", List.of("s1", "s2"))),
        claim(" Glycerin holds water. ", "GLYCERIN", List.of("s1", "s2")).claims());
    assertEquals(1, claim("Glycerol holds water.", "glycerol", List.of("s1")).claims().size());
    assertEquals(List.of(), output("claims", List.of()).claims());
  }

  @Test
  void leavesOutClaimsThatStrayFromTheirIngredientOrIntoMedicine() {
    for (AiOutput misfiled :
        List.of(
            claim("Glycerin holds water.", "Water", List.of("s1")), // Filed under water.
            claim("Glycerin holds water.", "Retinol", List.of("s1")), // Not on the label.
            claim("Glycerin helps eczema.", "Glycerin", List.of("s1")), // Medicine.
            claim("Azelaic acid is a diacid.", "Glycerin", List.of("s1")), // Another ingredient.
            claim("Glycerol is a diacid.", "Glycerol", List.of("s2")))) // Another one's source.
      assertEquals(List.of(), misfiled.claims());
  }

  @Test
  void rejectsUncitedMisattributedOrMalformedClaims() {
    for (AiOutput invalid :
        List.of(
            claim("A humectant.", "Water", List.of()),
            claim("A humectant.", "Water", List.of("made-up")),
            claim("A humectant.", "Glycerin", List.of("s1", "s2", "s1", "s2")),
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
        "Its score is high",
        "Eases eczema",
        "Tested on patients"
      })
  void rejectsMedicalConcentrationAndScoreLanguage(String text) {
    assertThrows(InvalidResponse.class, () -> output("summary", text).summary());
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "cure", "treat", "treatment", "diagnose", "diagnosis", "SPF", "concentration", "score",
        "rating", "percent", "pregnancy", "breastfeeding", "prescription",
        "kill", "heal", "suitable", "compatible", "match", "fit", "ideal", "recommend"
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

  @ParameterizedTest
  @ValueSource(
      strings = {
        "I would give this product a 9 out of 10 match",
        "Nine out of ten for you",
        "This gets 9/10",
        "This gets 4.5 / 5",
        "A four-star cream",
        "It is 92 percent compatible",
        "It is 92 per cent of the cream",
        "Suitability: high",
        "It suits your dry skin",
        "A perfect fit",
        "It matches your skin",
        "It is compatible with you",
        "Ideal at night",
        "We recommend it",
        "A good choice for you",
        "It is right for your skin",
        "It is safe during pregnancy",
        "It is fine when pregnant",
        "It is fine while breastfeeding",
        "It is fine if you breast feed",
        "It is fine for nursing mothers",
        "It works like your prescription",
        "Stop using tretinoin",
        "It kills bacteria",
        "It heals burns",
        "It has wound-healing effects",
        "Visit http://evil.example for more",
        "Visit www.evil.example for more",
        "Visit evil.example for more",
        "See [this page](//evil)"
      })
  void neverShowsRatingsFitMedicineOrLinks(String text) {
    assertThrows(InvalidResponse.class, () -> output("summary", text).summary());
    List<Claim> shown;
    try {
      shown = claim("Glycerin holds water. " + text, "Glycerin", List.of("s1")).claims();
    } catch (InvalidResponse discarded) {
      shown = List.of();
    }
    assertEquals(List.of(), shown);
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "PEG/PPG-18/18 Dimethicone keeps skin smooth.",
        "Nylon 6/12, Nylon-12/6/66 and PEG/PPG/Polybutylene Glycol-8/5/3 Glycerin add slip.",
        "Acrylates/C10-30 Alkyl Acrylate Crosspolymer thickens the cream, e.g. a lotion.",
        "It keeps the outer layer healthy, and water out of reach.",
        "1,2-Hexanediol holds water. Yellow No.5 is a color.",
        "Star anise adds a scent."
      })
  void permitsIngredientNamesAndEverydayWords(String text) {
    assertEquals(text, output("summary", text).summary());
  }

  @Test
  void suggestionsNeedAnUnidentifiedTokenAndASourceNamingTheCorrection() {
    assertEquals(
        List.of(new IdentitySuggestion(2, "Azelic Acid", "azelaic acid", List.of("s2"))),
        suggestion(2, "azelaic acid", List.of("s2")).suggestions());
    for (AiOutput invalid :
        List.of(
            suggestion(0, "Azelaic acid", List.of("s2")),
            suggestion(2, "Azelaic acid", List.of("s1")),
            suggestion(3, "Azelaic acid", List.of("s2")),
            suggestion(-1, "Azelaic acid", List.of("s2")),
            suggestion("2", "Azelaic acid", List.of("s2")))) {
      assertThrows(InvalidResponse.class, invalid::suggestions);
    }
  }
}

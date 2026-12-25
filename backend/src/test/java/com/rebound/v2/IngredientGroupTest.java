package com.rebound.v2;

import static com.rebound.v2.IngredientGroup.*;
import static org.junit.jupiter.api.Assertions.*;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;

class IngredientGroupTest {
  @ParameterizedTest
  @CsvSource({
    "Formaldehyde, FORMALDEHYDE",
    "formaldehyde releasers, FORMALDEHYDE",
    "Formaldehyde-releasing preservatives, FORMALDEHYDE",
    "Formalin, FORMALDEHYDE",
    "Isothiazolinones, ISOTHIAZOLINONES",
    "MCI/MI, ISOTHIAZOLINONES",
    "Cl+Me-Isothiazolinone, ISOTHIAZOLINONES",
    "Fragrance allergens, FRAGRANCE_ALLERGENS",
    "EU fragrance allergens, FRAGRANCE_ALLERGENS",
    "Sulphates, SULFATES",
  })
  void listsNameGroupsInDifferentWays(String name, IngredientGroup group) {
    assertEquals(group, named(name));
  }

  /** A single ingredient on a list means itself, not the group it belongs to. */
  @ParameterizedTest
  @ValueSource(
      strings = {"Methylparaben", "Methylisothiazolinone", "DMDM Hydantoin", "Fragrance", "Linalool"})
  void aMemberIsNotItsGroup(String name) {
    assertNull(named(name));
  }

  /** Those that https://www.fda.gov/cosmetics/cosmetic-ingredients/allergens-cosmetics lists, and others. */
  @ParameterizedTest
  @ValueSource(
      strings = {
        "Bronopol",
        "5-Bromo-5-Nitro-1,3-Dioxane",
        "Diazolidinyl Urea",
        "DMDM Hydantoin",
        "Imidazolidinyl Urea",
        "Sodium Hydroxymethylglycinate",
        "Quaternium-15",
        "2-Bromo-2-Nitropropane-1,3-Diol",
        "Methylene Glycol",
        "7-Ethylbicyclooxazolidine",
        "Dimethyl Oxazolidine",
        "Polymethoxy Bicyclic Oxazolidine",
        "Formaldehyde",
      })
  void formaldehydeIncludesWhatReleasesIt(String name) {
    assertTrue(FORMALDEHYDE.includes(name));
  }

  @ParameterizedTest
  @ValueSource(strings = {"Quaternium-18", "Quaternium-150", "Silicone Quaternium-15", "Urea", "Butylene Glycol"})
  void formaldehydeLeavesOutNamesThatOnlyLookAlike(String name) {
    assertFalse(FORMALDEHYDE.includes(name));
  }

  @Test
  void fragranceAllergensIncludeUnnamedFragranceButNotSimilarNames() {
    assertTrue(FRAGRANCE_ALLERGENS.includes("Parfum"));
    assertTrue(FRAGRANCE_ALLERGENS.includes("Hexyl Cinnamal"));
    assertTrue(FRAGRANCE_ALLERGENS.includes("Benzyl Alcohol"));
    assertFalse(FRAGRANCE_ALLERGENS.includes("Cetearyl Alcohol"));
    assertFalse(FRAGRANCE_ALLERGENS.includes("Phenoxyethanol"));
  }
}

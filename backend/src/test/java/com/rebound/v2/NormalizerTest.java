package com.rebound.v2;

import static com.rebound.v2.Contracts.*;
import static org.junit.jupiter.api.Assertions.*;

import java.util.*;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;

class NormalizerTest {
  final Normalizer normalizer =
      new Normalizer(
          List.of(
              new Ingredient(
                  "water",
                  "Water",
                  List.of("Aqua", "Aqua/Water", "Eau"),
                  "https://example.test/label"),
              new Ingredient("shea", "Butyrospermum Parkii Butter", List.of("Shea Butter"), "x"),
              new Ingredient("limonene", "Limonene", List.of(), "https://example.test/label"),
              new Ingredient("fragrance", "Fragrance", List.of("Parfum"), "x"),
              new Ingredient("hex", "1,2-Hexanediol", List.of(), "https://example.test/label")),
          "test-v1");

  ResolveRequest request(String text) {
    return new ResolveRequest(null, text, "serum", "leave_on", true, "US");
  }

  @Test
  void preservesNumericCommasAndBotanicalParentheticals() {
    assertEquals(
        List.of("Water", "1,2-Hexanediol", "Camellia Sinensis (Green Tea, Leaf) Extract"),
        Normalizer.splitIngredients(
            "Water, 1,2-Hexanediol, Camellia Sinensis (Green Tea, Leaf) Extract"));
  }

  @Test
  void unknownNamesAreNeverSilentlyCorrected() {
    var resolved = normalizer.resolve(request("Aqua, 1,2-Hexanediol, Mystery Compound"), null);
    assertEquals(List.of("Mystery Compound"), resolved.unresolved());
    assertEquals("water", resolved.ingredients().getFirst().ingredientId());
  }

  @ParameterizedTest
  @CsvSource(
      delimiter = '|',
      textBlock =
          """
          Water (Aqua, Eau)                  | water
          Aqua / Water / Eau                 | water
          Organic Eau*                       | water
          Butyrospermum Parkii (Shea) Butter | shea
          Butyrospermum (Limonene) Parkii Butter (Shea Butter) | shea
          1,2-Hexanediol (2%)                | hex
          1,2-Hexanediol 2.5%                | hex
          2% w/w 1,2-Hexanediol              | hex
          Shea Butter USP 100%               | shea
          1,2-Hexanediol 70% v/v             | hex
          Shea Butter, NF (2%)               | shea
          1.2 Hexane Diol.                   | hex
          Butyrospermum-Parkii (Shea) Butter | shea
          Parfum [Fragrance]                 | fragrance
          """)
  void labelNotationDoesNotHideAKnownName(String entry, String id) {
    assertEquals(id, normalizer.identify(entry).id());
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "Fragrance (Limonene)",
        "Water (1,2-Hexanediol)",
        "Water/Limonene",
        "Water/Mystery",
        "Mystery (Water)",
        "12-Hexanediol",
        "Butyrospermum Parkii",
        "()",
        "/"
      })
  void entriesThatNameAnythingElseStayUnidentified(String entry) {
    assertNull(normalizer.identify(entry));
  }

  @Test
  void equivalentAliasesHaveSameFormulaHash() {
    assertEquals(
        normalizer.resolve(request("Water, 1,2-Hexanediol"), null).hash(),
        normalizer.resolve(request("Aqua/Water, 1,2-Hexanediol"), null).hash());
  }

  @ParameterizedTest
  @CsvSource(
      delimiter = '|',
      textBlock =
          """
          Water (Aqua, Limonene, Shea (Butter) Oil, Eau  | Water (Aqua/Limonene/Shea (Butter) Oil/Eau
          Water Aqua), Limonene [Green, Tea], Eau        | Water Aqua)/Limonene [Green, Tea]/Eau
          Water • Shea (Green • Tea) Butter • Eau.       | Water/Shea (Green • Tea) Butter/Eau
          Alcohol - Parfum (Fragrance) – Eau - Limonene  | Alcohol/Parfum (Fragrance)/Eau/Limonene
          Water, Sodium C14 - 16 Olefin Sulfonate        | Water/Sodium C14 - 16 Olefin Sulfonate
          Water, 1, 2-Hexanediol, PEG-8, 2-Oleamido      | Water/1,2-Hexanediol/PEG-8/2-Oleamido
          l,2-Hexanediol, Water                          | 1,2-Hexanediol/Water
          Ingredients: Water, Eau. May Contain: Mica     | Water/Eau/Mica
          Active ingredient: Talc Inactive ingredients Water, Eau | Talc/Water/Eau
          INGREDIENTS/INGRÉDIENTS: Water [+/- May Contain/Peut Contenir: Mica, Talc] | Water/Mica/Talc]
          Water, Mica (+/-): Talc                        | Water/Mica/Talc
          Water*, **, Eau, †                             | Water*/Eau
          """)
  void labelsAreSplitAsBrandsPrintAndCamerasReadThem(String label, String names) {
    assertEquals(List.of(names.split("/")), Normalizer.splitIngredients(label));
  }

  @Test
  void aBulletMayBeReadAsAnotherSeparator() {
    for (String bullet : List.of("•", "·", "∙", "●", "|"))
      assertEquals(
          List.of("Water", "Eau"), Normalizer.splitIngredients("Water " + bullet + " Eau"));
  }

  @Test
  void aMissingBracketDoesNotHideTheNamesAfterIt() {
    var resolved = normalizer.resolve(request("Water (Aqua, Limonene, Parfum"), null);
    assertEquals(
        List.of("water", "limonene", "fragrance"),
        resolved.ingredients().stream().map(IngredientToken::ingredientId).toList());
  }

  @Test
  void aColorIndexNumberIsKnownHoweverItIsRead() {
    var colors =
        new Normalizer(
            List.of(new Ingredient("white", "Titanium Dioxide", List.of("CI 77891"), "x")), "v");
    for (String entry : List.of("CI 77891", "Cl 77891", "CI77891", "Titanium Dioxide (Cl 77891)"))
      assertEquals("white", colors.identify(entry).id(), entry);
    assertEquals("white", colors.identify("White Lake (CI 77891)").id());
    assertNull(colors.identify("White and Red (CI 77891, CI 15850)"));
    assertNull(colors.identify("Cl 7789"));
  }

  @ParameterizedTest
  @CsvSource(
      delimiter = '|',
      nullValues = "none",
      textBlock =
          """
          FD&C Yellow No. 5            | yellow
          FD & C Yellow #5             | yellow
          D & C Red # 7                | red
          Yellow 5 Lake                | yellow
          D&C Red No. 7 (CI 15850)     | red
          Red 7 Calcium Lake           | red
          Mica (CI 77019)              | mica
          CI 77019 (Mica)              | mica
          Mica/CI 77019                | mica
          Iron Oxides (CI 77491, CI 77492) | oxides
          Pearl (CI 77019)             | ci 77019
          Red 5                        | none
          Ext. Yellow 5                | none
          Mica (Iron Oxides, CI 77019) | none
          """)
  void aColorIsKnownByItsUsNameOrNumber(String entry, String id) {
    var colors =
        new Normalizer(
            List.of(
                new Ingredient("yellow", "CI 19140", List.of("Yellow 5"), "x"),
                new Ingredient("red", "D&C Red No. 7", List.of("Red 7", "CI 15850:1"), "x"),
                new Ingredient("ci 15850", "CI 15850", List.of(), "x"),
                new Ingredient("mica", "Mica", List.of(), "x"),
                new Ingredient("ci 77019", "CI 77019", List.of(), "x"),
                new Ingredient("ci 77491", "CI 77491", List.of(), "x"),
                new Ingredient("oxides", "Iron Oxides", List.of(), "x")),
            "v");
    Ingredient found = colors.identify(entry);
    assertEquals(id, found == null ? null : found.id());
  }

  @Test
  void aColorNumberDoesNotStandForTheOtherNamesInItsEntry() {
    var colors =
        new Normalizer(
            List.of(
                new Ingredient("white", "Titanium Dioxide", List.of("CI 77891"), "x"),
                new Ingredient("red", "CI 16035", List.of("Red 40"), "x"),
                new Ingredient("fragrance", "Fragrance", List.of("Parfum"), "x")),
            "v");
    for (String entry :
        List.of("Parfurn Titanium Dioxide (CI 77891)", "Butylpheny Ide (CI 77891)", "Aqa CI 77891"))
      assertNull(colors.identify(entry), entry);
    for (String entry : List.of("Titanium Dioxide - CI 77891", "FD&C Red Aluminum Lake CI 16035"))
      assertNotNull(colors.identify(entry), entry);
    var resolved = colors.resolve(request("Fragance Red 40 (CI 16035)"), null);
    assertEquals(List.of("Fragance Red 40 (CI 16035)"), resolved.unresolved());
  }

  @ParameterizedTest
  @CsvSource(
      delimiter = '|',
      nullValues = "none",
      textBlock =
          """
          Limonerne                  | Limonene
          Llmonene                   | Limonene
          Fragrancel                 | Fragrance
          1,2-Hexanedio1             | 1,2-Hexanediol
          Butyrospermum Parkli Buter | Butyrospermum Parkii Butter
          1,3-Hexanediol             | none
          Mystery Compound           | none
          Shea Buttor                | Shea Butter
          Mystery Limonene           | Mystery, Limonene
          Llmonene Parfurn Shea Buter | Limonene, Parfum, Shea Butter
          Butyrospermum Parkll (Shea) Butter | Butyrospermum Parkii Butter
          A Mystery with Limonene    | none
          Fragrance o Limonen        | Fragrance, Limonene
          Aqa                        | none
          Parfum/Senteur             | Fragrance
          Parkii (Shea Butter)       | Butyrospermum Parkii Butter
          Colour: Limonene           | Limonene
          Parfum (Limonene)          | Parfum, Limonene
          Shea Butter Limonen        | Shea Butter, Limonene
          Limonene Mystery Compound  | none
          """)
  void aNearNameIsOfferedButNeverAssumed(String entry, String proposal) {
    var resolved = normalizer.resolve(request("Water; " + entry), null);
    assertEquals(List.of(entry), resolved.unresolved());
    assertEquals(
        proposal == null ? List.of() : List.of(new NameSuggestion(1, entry, proposal)),
        resolved.suggestions());
  }

  /** An AI that reads a photo writes "[?]" for letters that it cannot read. */
  @ParameterizedTest
  @CsvSource(
      delimiter = '|',
      nullValues = "none",
      textBlock =
          """
          Limonene[?]                        | none
          [?] Water                          | none
          Shea [?] Butter                    | none
          Water / [?]                        | none
          [?] (Shea Butter)                  | none
          Fragrance Limonene [?]             | none
          Limo[?]ene                         | Limonene
          Butyrospermum Par[?] Butter        | Butyrospermum Parkii Butter
          """)
  void anEntryWithAGapIsNeverKnown(String entry, String proposal) {
    var resolved = normalizer.resolve(request(entry), null);
    assertEquals(List.of(entry), resolved.unresolved());
    assertEquals(
        proposal == null ? List.of() : List.of(new NameSuggestion(0, entry, proposal)),
        resolved.suggestions());
  }

  @Test
  void aKnownNameOnSeveralLinesIsOneName() {
    for (String label :
        List.of("Water\nShea\nButter\nLimonene", "Water, Shea | Butter, Limonene")) {
      var resolved = normalizer.resolve(request(label), null);
      assertEquals(List.of(), resolved.unresolved(), label);
      assertEquals(
          List.of("Water", "Shea Butter", "Limonene"),
          resolved.ingredients().stream().map(IngredientToken::raw).toList());
    }
    // A comma always separates names, and so does the end of a line after a whole name.
    assertEquals(
        List.of("Shea", "Butter", "Fragrance", "Limonene"),
        normalizer.resolve(request("Shea, Butter\nFragrance\nLimonene"), null).ingredients().stream()
            .map(IngredientToken::raw)
            .toList());
  }

  @Test
  void namesThatRunTogetherAreSeparated() {
    var resolved = normalizer.resolve(request("Water, Fragrance Limonene Shea Butter"), null);
    assertEquals(List.of(), resolved.unresolved());
    assertEquals(
        List.of("Water", "Fragrance", "Limonene", "Shea Butter"),
        resolved.ingredients().stream().map(IngredientToken::raw).toList());
  }

  @Test
  void nothingIsOfferedWhenTwoIngredientsAreEquallyNear() {
    var ceramides =
        new Normalizer(
            List.of(
                new Ingredient("np", "Ceramide NP", List.of(), "x"),
                new Ingredient("ap", "Ceramide AP", List.of(), "x")),
            "v");
    assertEquals(List.of(), ceramides.resolve(request("Ceramide XP"), null).suggestions());
  }

  @Test
  void aSuggestionKeepsTheWordsThatAreClear() {
    var proteins =
        new Normalizer(
            List.of(
                new Ingredient("m", "Hydrolyzed Milk Protein", List.of(), "x"),
                new Ingredient("s", "Silk Powder", List.of(), "x")),
            "v");
    assertEquals(
        "Hydrolyzed Milk Protein",
        proteins.resolve(request("Hyirolyzed Mlk Protein"), null).suggestions().getFirst()
            .proposedName());
    assertEquals(
        List.of(), proteins.resolve(request("Hyirolyzed Silk Protein"), null).suggestions());
  }

  @ParameterizedTest
  @ValueSource(strings = {" ", ".", "( ", "a/", "a - ", "1,", "[+/- ", "ingredients/", "ab ", "x\n"})
  void repeatedTextTakesNoLongerThanALabel(String part) {
    String text = "Water" + part.repeat(12000 / part.length()) + "Mica";
    assertTimeoutPreemptively(
        java.time.Duration.ofSeconds(5),
        () -> {
          try {
            normalizer.resolve(request(text), null);
          } catch (IllegalArgumentException tooManyNames) {
            // A refusal is as good as an answer.
          }
        });
  }

  @Test
  void barcodePaddingIsIdentityPreserving() {
    assertEquals("08809416470009", Barcode.normalize("8809416470009"));
    assertEquals(Barcode.normalize("036000291452"), Barcode.normalize("0036000291452"));
    assertThrows(IllegalArgumentException.class, () -> Barcode.normalize("8809416470008"));
  }

  @Test
  void editsLoseManufacturerConcentrationAndProvenance() {
    var formula =
        new Formula(
            "f",
            "Sample",
            "Brand",
            null,
            "US",
            "serum",
            "leave_on",
            "Water",
            "https://example.test/label",
            "2026-09-22",
            "source_checked",
            Map.of("water", 100.0));
    var edited = normalizer.resolve(request("Water, 1,2-Hexanediol"), formula);
    assertNull(edited.formulaId());
    assertNull(edited.sourceUrl());
    assertTrue(edited.concentrations().isEmpty());
  }
}

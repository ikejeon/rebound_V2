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
          1,2-Hexanediol (2%)                | hex
          1,2-Hexanediol 2.5%                | hex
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

  @Test
  void rejectsIncompleteParentheses() {
    assertThrows(
        IllegalArgumentException.class,
        () -> normalizer.resolve(request("Water, Extract (leaf"), null));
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

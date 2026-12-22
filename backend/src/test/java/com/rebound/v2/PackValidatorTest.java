package com.rebound.v2;

import static com.rebound.v2.Contracts.*;
import static org.junit.jupiter.api.Assertions.*;

import java.nio.file.*;
import org.junit.jupiter.api.*;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import tools.jackson.databind.json.JsonMapper;
import tools.jackson.databind.node.ObjectNode;

class PackValidatorTest {
  private static final JsonMapper JSON = JsonMapper.builder().build();
  private static final String REVIEW =
      """
      {"reviewer":"%s","discipline":"dermatology","reviewedAt":"2026-09-22",
       "protocolUrl":"https://example.test/protocol"}
      """;
  private ObjectNode pack;

  /** The bundled pack plus a synthetic approved model that satisfies every rule. */
  @BeforeEach
  void approvedPack() throws Exception {
    pack =
        (ObjectNode) JSON.readTree(Files.readString(Path.of("../reviewed-data/bootstrap.json")));
    set("/evidence/0/reviewedBy", "\"Test reviewer\"");
    set("/evidence/0/reviewedAt", "\"2026-09-22\"");
    set("/model/status", "\"approved\"");
    set("/model/aggregation", "\"mean_all_selected\"");
    set("/model/validationReportUrl", "\"https://example.test/validation\"");
    set("/model/rubricUrl", "\"https://example.test/rubric\"");
    set("/model/reviews", "[" + REVIEW.formatted("A") + "," + REVIEW.formatted("B") + "]");
    set("/model/rules", "[" + rule() + "]");
  }

  private String rule() {
    return """
        {"id":"r","goal":"hydration","formulaHash":"%s","skinType":"dry","avoidIngredients":[],
         "observationKeys":[],"score":70,"evidenceIds":["%s"],"rationale":"Synthetic"}
        """
        .formatted("a".repeat(64), pack.at("/evidence/0/id").asString());
  }

  private void set(String pointer, String value) {
    int split = pointer.lastIndexOf('/');
    ((ObjectNode) pack.at(pointer.substring(0, split)))
        .set(pointer.substring(split + 1), JSON.readTree(value));
  }

  private void validate() {
    PackValidator.validate(JSON.treeToValue(pack, Pack.class));
  }

  private void assertRejected(String message) {
    var error = assertThrows(IllegalArgumentException.class, this::validate);
    assertTrue(error.getMessage().startsWith(message), error.getMessage());
  }

  @Test
  void acceptsACompleteApprovedModel() {
    assertDoesNotThrow(this::validate);
  }

  @ParameterizedTest
  @CsvSource(
      delimiter = ';',
      quoteCharacter = '`',
      value = {
        "/version; `\"other\"`; Pack/model normalization versions must agree",
        "/ingredients/1/id; `\"water\"`; Duplicate ingredient id",
        "/ingredients/1/aliases; `[\"WATER \"]`; Ambiguous ingredient alias",
        "/evidence/0/url; `\"ftp://example.test\"`; Invalid evidence source",
        "/formulas/0/ingredientsText; `\" \"`; Invalid formula/source",
        "/formulas/0/sourceUrl; `null`; Invalid formula/source",
        "/formulas/0/status; `\"approved\"`; Invalid formula/source",
        "/formulas/0/category; `\"food\"`; Invalid formula/source",
        "/formulas/0/barcode; `\"8809416470008\"`; Barcode check digit does not match",
        "/model/status; `\"draft\"`; Invalid assessment model",
        "/model/supportedGoals; `[\"cure\"]`; Invalid assessment model",
        "/model/aggregation; `\"max\"`; Unsupported aggregation",
        "/model/rules; `[]`; Approved models require two reviewers",
        "/model/rubricUrl; `null`; Approved models require two reviewers",
        "/model/validationReportUrl; `\"n/a\"`; Approved models require two reviewers",
        "/model/reviews/1/reviewer; `\"A\"`; Approved models require two reviewers",
        "/model/reviews/1/reviewer; `\" \"`; Approved models require two reviewers",
        "/model/reviews/1/discipline; `\"\"`; Incomplete scientific review",
        "/model/reviews/1/reviewedAt; `null`; Incomplete scientific review",
        "/model/reviews/1/protocolUrl; `\"\"`; Incomplete scientific review",
        "/model/rules/0/score; `101`; Invalid score rule",
        "/model/rules/0/score; `-1`; Invalid score rule",
        "/model/rules/0/goal; `\"other\"`; Invalid score rule",
        "/model/rules/0/formulaHash; `\"abc\"`; Invalid score rule",
        "/model/rules/0/skinType; `null`; Invalid score rule",
        "/model/rules/0/rationale; `\" \"`; Invalid score rule",
        "/model/rules/0/evidenceIds; `[]`; Invalid score rule",
        "/model/rules/0/evidenceIds; `[\"missing\"]`; Invalid score rule",
        "/evidence/0/reviewedBy; `\"\"`; Scored evidence needs review",
        "/evidence/0/reviewedAt; `null`; Scored evidence needs review",
      })
  void rejectsEachIncompleteOrInconsistentRecord(String pointer, String value, String message) {
    set(pointer, value);
    assertRejected(message);
  }

  @Test
  void rejectsDuplicateEvidenceAndOverlappingRules() {
    set("/model/rules", "[" + rule() + "," + rule().replace("70", "10") + "]");
    assertRejected("Overlapping approved rules");
    set("/evidence", "[" + pack.at("/evidence/0") + "," + pack.at("/evidence/0") + "]");
    assertRejected("Invalid evidence source");
  }

  @Test
  void pendingModelsNeedNoReviewers() {
    set("/model/status", "\"pending_review\"");
    set("/model/reviews", "[]");
    set("/evidence/0/reviewedBy", "null");
    assertDoesNotThrow(this::validate);
  }
}

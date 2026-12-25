package com.rebound.v2;

import static com.rebound.v2.Contracts.*;
import static org.junit.jupiter.api.Assertions.*;

import java.net.*;
import java.net.http.*;
import java.nio.file.*;
import java.util.*;
import org.junit.jupiter.api.*;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.*;
import tools.jackson.databind.json.JsonMapper;

@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = {
      "rebound.pack=../reviewed-data/identity-2026-12-25.json",
      "rebound.requests-per-minute=10000"
    })
@Testcontainers
class AssessmentIntegrationTest {
  static final Path PACK = Path.of("../reviewed-data/identity-2026-12-25.json");

  @Container static PostgreSQLContainer<?> postgres = new PostgreSQLContainer<>("postgres:17.11");

  @DynamicPropertySource
  static void db(DynamicPropertyRegistry registry) {
    registry.add("spring.datasource.url", postgres::getJdbcUrl);
    registry.add("spring.datasource.username", postgres::getUsername);
    registry.add("spring.datasource.password", postgres::getPassword);
  }

  @LocalServerPort int port;
  @Autowired CatalogStore store;
  @Autowired AssessmentService assessments;
  @Autowired IngestionService ingestion;
  @Autowired JdbcClient db;
  @TempDir Path temporary;
  final JsonMapper json = JsonMapper.builder().build();
  final HttpClient http = HttpClient.newHttpClient();

  ResolveRequest formula() {
    return new ResolveRequest(
        "cosrx-snail96-100ml-us-2026-12-25", null, "essence", "leave_on", true, "US");
  }

  Profile profile(String... avoids) {
    return new Profile("dry", List.of(avoids), List.of());
  }

  AssessmentRequest request(Profile profile) {
    return new AssessmentRequest(formula(), profile, List.of("hydration", "breakouts"), null);
  }

  HttpResponse<String> post(String path, Object body) throws Exception {
    return http.send(
        HttpRequest.newBuilder(URI.create("http://localhost:" + port + "/api/v1" + path))
            .header("Content-Type", "application/json")
            .POST(HttpRequest.BodyPublishers.ofString(json.writeValueAsString(body)))
            .build(),
        HttpResponse.BodyHandlers.ofString());
  }

  @Test
  void bootstrapNeverIssuesSuitabilityNumbers() {
    var a = assessments.assess(request(profile()));
    assertEquals("insufficient_information", a.status());
    assertNull(a.overallScore());
    assertTrue(a.goals().stream().allMatch(g -> g.score() == null));
    assertEquals(13, a.formula().ingredients().size());
    assertTrue(a.formula().unresolved().isEmpty());
  }

  @Test
  void avoidsAreExplicitAndCannotBeAveragedAway() {
    var a = assessments.assess(request(profile("Phenoxyethanol")));
    assertTrue(a.findings().stream().anyMatch(f -> f.kind().equals("avoidance_conflict")));
    assertEquals("conditional", a.status());
    assertNull(a.overallScore());
  }

  @Test
  void unknownAvoidanceIsNotTreatedAsAbsence() {
    var a = assessments.assess(request(profile("Peanut family")));
    assertTrue(a.findings().stream().anyMatch(f -> f.kind().equals("unresolved_preference")));
  }

  List<Finding> findings(String label, String... avoids) {
    var formula = new ResolveRequest(null, label, "serum", "leave_on", true, "US");
    return assessments
        .assess(new AssessmentRequest(formula, profile(avoids), List.of(), null))
        .findings()
        .stream()
        .filter(f -> !Set.of("evidence_limit", "review_pending").contains(f.kind()))
        .toList();
  }

  @Test
  void avoidedNamesMatchHoweverTheLabelWritesThem() {
    for (String[] pair :
        new String[][] {
          {"Water (Aqua, Eau), Parfum/Fragrance", "fragrance"},
          {"Water, Retinol*", "Retinol"},
          {"Water, Cocos Nucifera (Coconut) Oil", "Coconut oil"},
          {"Water, Yellow 5 (CI 19140)", "Tartrazine"},
          {"Water, Benzophenone-3", "oxybenzone"},
          {"Water, Natural Fragrance", "Parfum"},
          {"Mica (CI 77019)", "Mica"},
          {"Talc, Red 7 Lake (CI 15850)", "D&C Red No. 7"},
          {"White Petrolatum USP (100%)", "Petroleum Jelly"},
          {"Water, Colophonium, Beeswax", "Rosin"},
          {"Water, Rosin", "Colophonium"},
          {"Water, Rosin", "Colophony"},
          {"Citrus Aurantium Bergamia (Bergamot) Peel Oil", "Bergamot Oil"},
          {"Eucalyptus Globulus Oil", "Eucalyptus Oil"},
          {"Eugenia Caryophyllus (Clove) Flower Oil", "Clove Oil"},
          {"Citrus Sinensis (Sweet Orange) Peel Oil", "Orange Oil"},
          {"Citrus Medica Limonum (Lemon) Peel Oil", "Lemon Oil"},
          {"Lavandula Officinalis Oil", "Lavender Oil"},
          {"Talc, CI 45380", "Red 22"},
          {"Water, Zyxmollient", "zyxmollient"}, // Not a known name, but the same text.
        }) {
      var found = findings(pair[0], pair[1]).getFirst();
      assertEquals("avoidance_conflict", found.kind(), pair[0]);
    }
    assertEquals(List.of(), findings("Water, Glycerin", "Fragrance", "Retinol"));
  }

  @Test
  void relatedNamesAreRaisedAsQuestionsNotConflicts() {
    for (String[] pair :
        new String[][] {
          {"Water, Musk Fragrance Blend", "Fragrance"},
          {"Mica, Iron Oxides", "CI 77491"}, // The label doesn't say which ones.
          {"Mica, Red 7 Lake", "CI 15850"},
          {"Water, Aloe Barbadensis Leaf Juice", "Aloe Vera"},
          {"Water, Alcohol Denat., Cetearyl Alcohol", "Alcohol"},
          {"Water, Zinc Sulfate", "Sulfates"},
          {"Water, Cocos Nucifera (Coconut) Oil", "coconut"},
          {"Water, Fragrance (Limonene)", "Limonene"},
        }) {
      var found = findings(pair[0], pair[1]);
      assertTrue(found.stream().anyMatch(f -> f.kind().equals("possible_avoidance")), pair[0]);
      assertTrue(found.stream().noneMatch(f -> f.kind().equals("avoidance_conflict")), pair[0]);
    }
  }

  @Test
  void aMisreadNameNearAnAvoidedOneIsRaisedAsAQuestion() {
    for (String[] pair :
        new String[][] {
          {"Water, Fragrence", "Parfum"},
          {"Water, Methylparabn", "Parabens"},
          {"Water, Sodium Laureth Sulfale", "sulfates"},
          {"Water, Llmonene Parfurn Shea Buter", "Limonene"},
          {"Water, Zyx Qwv Llmonene Jkp Wvb Zzyt", "Limonene"},
          {"Water, Zyx Qwv Propylparabon Jkp Wvb Zzyt", "Parabens"},
        }) {
      var found = findings(pair[0], pair[1]).getFirst();
      assertEquals("possible_avoidance", found.kind(), pair[0]);
      assertTrue(found.detail().contains("which may "), found.detail());
    }
    assertEquals(
        List.of("incomplete_identity"),
        findings("Water, Fragrence", "Retinol").stream().map(Finding::kind).toList());
  }

  @Test
  void groupsAvoidedByOneNameFindTheirMembers() {
    for (String[] pair :
        new String[][] {
          {"Water, Methylparaben", "parabens", "“Methylparaben” is on this label. It is a paraben"},
          {"Water, Sodium Laureth Sulfate", "Sulfates", "It is a sulfate"},
          {"Water, Sodium Coco-Sulfate", "sulphates", "It is a sulfate"},
          {"Water, Cyclopentasiloxane, PEG-10 Dimethicone", "Silicones", "They are silicones"},
          {"Mica, CI 77491, CI 77499", "Iron oxides", "They are iron oxides"},
          {"Propylparaben, Ethylparaben", "Paraben", "“Propylparaben”, “Ethylparaben” are on"},
        }) {
      var found = findings(pair[0], pair[1]);
      assertEquals(1, found.size(), pair[0]);
      assertEquals("avoidance_conflict", found.getFirst().kind(), pair[0]);
      assertTrue(found.getFirst().detail().contains(pair[2]), found.getFirst().detail());
    }
    // Knowing what the group is, their absence is an answer and not an unrecognized name.
    assertEquals(
        List.of(),
        findings(
            "Water, Decyl Glucoside, Behentrimonium Methosulfate, Silica",
            "Parabens",
            "Sulfates",
            "Silicones"));
  }

  /** The avoidance finding for each label, avoided name and expected words in the explanation. */
  void assertFound(String kind, String[][] cases) {
    for (String[] c : cases) {
      var found =
          findings(c[0], c[1]).stream().filter(f -> f.kind().contains("avoidance")).toList();
      assertEquals(List.of(kind), found.stream().map(Finding::kind).toList(), c[0] + " / " + c[1]);
      String detail = found.getFirst().detail();
      assertTrue(detail.contains(c[2]), detail);
    }
  }

  void assertNothingFound(String[][] cases) {
    for (String[] c : cases)
      assertEquals(
          List.of(),
          findings(c[0], c[1]).stream().filter(f -> f.kind().contains("avoid")).toList(),
          c[0] + " / " + c[1]);
  }

  @Test
  void denaturedAlcoholIsOneThingUnderEveryName() {
    assertFound(
        "avoidance_conflict",
        new String[][] {
          {"Water, Glycerin, SD Alcohol 40-B", "Alcohol Denat.", "It is a denatured alcohol"},
          {"Water, SD Alcohol 40", "Alcohol Denat.", "“SD Alcohol 40” is on this label"},
          {"Water, SD Alcohol 39C", "denatured alcohol", "It is a denatured alcohol"},
          {"Water, SD Alcohol 40-B (Alcohol Denat.)", "Alcohol Denat.", "a denatured alcohol"},
          {"Water, Alcohol Denatured", "Alcohol Denat.", "a denatured alcohol"},
          {"Water, Denat Alcohol", "Alcohol Denat.", "a denatured alcohol"},
          {"Water, Ethyl Alcohol (Denatured)", "Alcohol Denat.", "a denatured alcohol"},
          {"Water, SD Alcohol 40-B", "Denatured Ethanol", "a denatured alcohol"},
          {"Water, SD Alcohol 40-B", "Alcohol Denat.", "you asked to avoid “Alcohol Denat.”"},
          {"Water, Alcohol Denat.", "SD Alcohol 40-B", "a denatured alcohol"},
        });
    assertFound(
        "possible_avoidance",
        new String[][] {
          {"Water, Alcohol", "Alcohol Denat.", "which denatured alcohol is made from"},
          {"Water, Ethanol", "Alcohol Denat.", "which denatured alcohol is made from"},
          {"Water, Ethyl Alcohol", "SD Alcohol 40", "which denatured alcohol is made from"},
          {"Ethyl alcohol 62% Purpose Antiseptic", "Alcohol Denat.", "alcohol is made from"},
          {"Water, SD Alcohol 40-B", "Ethanol", "which is a denatured alcohol"},
        });
    assertNothingFound(
        new String[][] {
          {"Water, Cetearyl Alcohol, Cetyl Alcohol, Benzyl Alcohol", "Alcohol Denat."},
          {"Water, Isopropyl Alcohol, Phenoxyethanol", "Alcohol Denat."},
        });
  }

  @Test
  void relatedIngredientsAreQuestionsThatSayHowTheyAreRelated() {
    assertFound(
        "possible_avoidance",
        new String[][] {
          {"Water, Retinyl Palmitate (Vitamin A)", "Retinol", "which is also a retinoid"},
          {"Water, Retinal, Retinyl Acetate", "Retinol", "which are also retinoids"},
          {"Water, Retinoic Acid", "Retinol", "related to vitamin A"},
          {"Water, Hydroxypinacolone Retinoate", "Retinol", "which is also a retinoid"},
          {"Water, Retinol", "Vitamin A", "which is also a retinoid"},
          {"Water, DMDM Hydantoin", "Formaldehyde", "which is a formaldehyde releaser"},
          {"Quaternium-15, Imidazolidinyl Urea", "Formaldehyde", "are formaldehyde releasers"},
          {"2-Bromo-2-Nitropropane-1,3-Diol", "Formaldehyde", "is a formaldehyde releaser"},
          {"Water, Methylene Glycol", "Formaldehyde", "is a formaldehyde releaser"},
          {"Water, Formaldehyde", "Formaldehyde releasers", "formaldehyde releasers give off"},
          {"Water, Salicylic Acid", "BHA", "a beta hydroxy acid (BHA)"},
          {"Talc, CI 15850", "Red 7", "which can be the number for that color"},
          {"Talc, Red Lake (CI 45410)", "Red 27", "which can be the number for that color"},
          {"Talc, C.I. 15850", "Red 7", "which can be the number for that color"},
          {"Mica, CI 77510", "Ferric Ferrocyanide", "which can be the number for that color"},
          {"Mica, Ferric Ferrocyanide", "CI 77510", "“Ferric Ferrocyanide”"},
          {"Water, BHA", "BHA (beta hydroxy acid)", "usually a preservative, not a beta"},
          {"Water, Butylated Hydroxyanisole", "Beta Hydroxy Acids", "usually a preservative"},
        });
    assertFound(
        "avoidance_conflict", new String[][] {{"Beeswax, BHA", "BHA", "“BHA” is on this label"}});
    assertNothingFound(
        new String[][] {
          {"Water, Hesperetin, Bakuchiol", "Retinol"},
          {"Water, Bakuchiol (Natural Retinol Alternative)", "Retinyl Palmitate"},
          {"Water, Polyquaternium-15, Silicone Quaternium-15, DM Hydantoin", "Formaldehyde"},
          {"Water, Beta Carotene (Pro-Vitamin A)", "Retinol"},
          {"Water, Salicylic Acid", "Butylated Hydroxyanisole"},
          {"Water, BHA", "Salicylic Acid"},
          {"Talc, Red 6 (CI 15850)", "Red 7"},
        });
  }

  @Test
  void retinoidsAndFormaldehydeReleasersCanBeAvoidedByName() {
    assertFound(
        "avoidance_conflict",
        new String[][] {
          {"Water, Retinol, Retinyl Palmitate", "Retinoids", "They are retinoids"},
          {"Water, Retinal", "retinoid", "It is a retinoid"},
          {"Water, DMDM Hydantoin", "Formaldehyde releasers", "It is a formaldehyde releaser"},
          {"Diazolidinyl Urea", "formaldehyde-releasing preservatives", "formaldehyde releaser"},
          {"Water, Salicylic Acid", "Beta Hydroxy Acids", "a beta hydroxy acid (BHA)"},
          {"Water, Salicylic Acid", "BHA (beta hydroxy acid)", "a beta hydroxy acid (BHA)"},
        });
    // It has a retinoid in it, but is not one.
    assertFound(
        "possible_avoidance",
        new String[][] {{"Cod Liver Oil (contains Vitamin A)", "Retinoids", "“Cod Liver Oil"}});
    assertNothingFound(
        new String[][] {
          {"Water, Glycerin", "Retinoids"}, {"Water, Glycerin", "Formaldehyde releasers"},
        });
  }

  @Test
  void theSamePlantUnderALongerNameIsAQuestion() {
    assertFound(
        "possible_avoidance",
        new String[][] {
          {"Lavandula Angustifolia (Lavender) Flower Oil", "Lavender Oil", "the same plant"},
          {"Lavandula Oil/Extract", "Lavender Oil", "the same plant"},
          {"Pelargonium Graveolens Flower Oil", "Geranium Oil", "the same plant"},
          {"Eugenia Caryophyllus (Clove) Leaf Oil", "Clove Oil", "the same plant"},
          {"Citrus Aurantium Peel Oil", "Orange Oil", "the same plant"},
          {"Aloe Barbadensis Extract", "Aloe Vera", "the same plant"},
          {"Aloe Barbadensis Flower Extract", "Aloe Vera", "the same plant"},
          // The avoided name can also be the longer one.
          {"Water, Lavender Oil", "Lavandula Angustifolia Flower Oil", "the same plant"},
          {"Water, Clove Oil", "Eugenia Caryophyllus (Clove) Leaf Oil", "the same plant"},
          {"Water, Orange Oil", "Citrus Aurantium Peel Oil", "the same plant"},
          {"Water, Aloe Vera", "Aloe Barbadensis Flower Extract", "the same plant"},
        });
    assertNothingFound(
        new String[][] {
          {"Lavandula Angustifolia Flower Extract", "Lavender Oil"},
          {"Lavender Oil", "Lavandula Angustifolia Flower Extract"},
          {"Citrus Limon Peel Oil, Camellia Oleifera Seed Oil", "Orange Oil"},
          {"Camellia Sinensis Seed Oil, Mineral Oil", "Tea Tree Oil"},
          {"Sodium Sulfate, Lauryl Glucoside", "Sodium Lauryl Sulfate"},
        });
  }

  @Test
  void aClaimToBeFreeOfSomethingDoesNotCountAsHavingIt() {
    assertNothingFound(
        new String[][] {
          {"Water, Glycerin, Paraben-Free", "Parabens"},
          {"Water, Paraben Free", "Methylparaben"},
          {"Water, Paraben–Free", "Parabens"},
          {"Water, Silicone Free", "Silicones"},
          {"Water, Free from Paraben", "Parabens"},
          {"Water, Free of silicone and sulfates", "Sulfates"},
          {"Water, No parabens & no sulfates", "Sulfates"},
          {"Water, Made without parabens or sulfates", "Parabens"},
          {"Water, Glycerin (paraben-free)", "Parabens"},
          {"Water, Fragrance-Free", "Fragrance"},
          {"Water, No added fragrance", "Fragrance"},
          {"Water, Alcohol-Free", "Alcohol Denat."},
          {"Water, Alcohol-Free", "Alcohol"},
          {"Water, Sans Parfum", "Fragrance"},
          {"Water, Fragrance (paraben-free)", "Parabens"},
        });
    assertFound(
        "possible_avoidance",
        new String[][] {
          {"Water, Phthalate-Free Fragrance", "Fragrance", "“Phthalate-Free Fragrance”"},
          {"Water. No parabens, sulfates, dyes", "Sulfates", "a claim to be free of them"},
          // What else the entry holds is not part of the claim for certain.
          {"Water, Parabens & Dye Free", "Parabens", "“Parabens & Dye Free”"},
          {"Water, Free of parabens fragrance sodium laureth sulfate", "Sulfates", "“Free of"},
        });
    assertFound(
        "avoidance_conflict",
        new String[][] {
          {"Methylparaben, Paraben-Free Wax", "Parabens", "“Methylparaben” is on this label"},
          {"Cruelty Free Sodium Laureth Sulfate", "Sulfates", "It is a sulfate"},
          {"Talc, D&C Red No. 7", "Red 7", "is on this label"},
        });
  }

  @Test
  void aMisreadNameBesideAColorNumberIsStillAQuestion() {
    assertFound(
        "possible_avoidance",
        new String[][] {
          {"Water, Parfurn Titanium Dioxide (CI 77891), Mica", "Fragrance", "Parfurn Titanium"},
          {"Water, Fragance Red 40 (CI 16035)", "Fragrance", "Fragance Red 40"},
          {"Methylparabon Yellow 5 (CI 19140)", "Parabens", "Methylparabon Yellow 5"},
        });
  }

  @Test
  void ingredientNamesAreSuggestedWhileTyping() throws Exception {
    var client = HttpClient.newHttpClient();
    var request =
        HttpRequest.newBuilder(
            URI.create("http://localhost:" + port + "/api/v1/ingredients?query=shea%20b"));
    var response = client.send(request.build(), HttpResponse.BodyHandlers.ofString());
    assertEquals(200, response.statusCode());
    assertEquals("Shea Butter", json.readTree(response.body()).get(0).asString());
    var tooShort =
        HttpRequest.newBuilder(
            URI.create("http://localhost:" + port + "/api/v1/ingredients?query=s"));
    assertEquals(
        400, client.send(tooShort.build(), HttpResponse.BodyHandlers.ofString()).statusCode());
  }

  @Test
  void deterministicReplayPreservesResultsNotWallClockTime() {
    var a = assessments.assess(request(profile()));
    var b = assessments.assess(request(profile()));
    assertEquals(a.id(), b.id());
    assertEquals(a.profileHash(), b.profileHash());
    assertEquals(a.goals(), b.goals());
    assertEquals(a.findings(), b.findings());
  }

  @Test
  void equivalentDeclarationsDoNotOverwriteDifferentProducts() {
    var original = store.formula(formula().formulaId());
    var copy =
        new Formula(
            "identity-test-copy",
            "Another product",
            "Another brand",
            null,
            original.market(),
            original.category(),
            original.useType(),
            original.ingredientsText(),
            original.sourceUrl(),
            original.retrievedAt(),
            original.status(),
            original.concentrations());
    String content = json.writeValueAsString(copy);
    db.sql(
            "INSERT INTO formula_versions(id,market,status,content_hash,content) "
                + "VALUES(:id,'US','source_checked',:hash,CAST(:content AS jsonb))")
        .param("id", copy.id())
        .param("hash", Hashes.of(content))
        .param("content", content)
        .update();
    try {
      var first = assessments.assess(request(profile()));
      var second =
          assessments.assess(
              new AssessmentRequest(
                  new ResolveRequest(copy.id(), null, "essence", "leave_on", true, "US"),
                  profile(),
                  List.of("hydration", "breakouts"),
                  null));
      assertEquals(first.formula().hash(), second.formula().hash());
      assertNotEquals(first.id(), second.id());
      assertEquals("Another product", second.formula().name());
      var labels =
          List.of("My first oil", "My second oil").stream()
              .map(
                  name ->
                      assessments.assess(
                          new AssessmentRequest(
                              new ResolveRequest(
                                  null, "Squalane", "face_oil", "leave_on", true, "US", name),
                              profile(),
                              List.of("hydration"),
                              null)))
              .toList();
      assertEquals(labels.get(0).formula().hash(), labels.get(1).formula().hash());
      assertNotEquals(labels.get(0).id(), labels.get(1).id());
      assertEquals("My first oil", labels.get(0).formula().name());
    } finally {
      db.sql("DELETE FROM formula_versions WHERE id=:id").param("id", copy.id()).update();
    }
  }

  @Test
  void httpFlowAndPrivacyBoundaries() throws Exception {
    var lookup =
        http.send(
            HttpRequest.newBuilder(
                    URI.create(
                        "http://localhost:"
                            + port
                            + "/api/v1/products/lookup?barcode=8809416470009"))
                .build(),
            HttpResponse.BodyHandlers.ofString());
    assertEquals(200, lookup.statusCode());
    assertEquals(1, json.readTree(lookup.body()).path("candidates").size());
    var response = post("/assessments", request(profile("Phenoxyethanol")));
    assertEquals(200, response.statusCode());
    assertEquals("no-store", response.headers().firstValue("Cache-Control").orElseThrow());
    assertTrue(json.readTree(response.body()).path("overallScore").isNull());
    assertEquals(
        0,
        db.sql(
                "SELECT count(*) FROM information_schema.tables WHERE table_schema='public' AND"
                    + " table_name IN ('profiles','users','assessments')")
            .query(Integer.class)
            .single());
  }

  @Test
  void malformedBodiesAndUnknownGoalsAreRejected() throws Exception {
    assertEquals(400, post("/assessments", Map.of("formula", Map.of())).statusCode());
    assertEquals(
        400,
        post(
                "/assessments",
                new AssessmentRequest(formula(), profile(), List.of("diagnose_cancer"), null))
            .statusCode());
    assertEquals(
        413, post("/formulas/resolve", Map.of("ingredientsText", "x".repeat(70000))).statusCode());
  }

  @Test
  void cameraObservationsCannotEnterSelfReportedProfile() throws Exception {
    var p =
        new Profile(
            "dry",
            List.of(),
            List.of(new SkinObservation("redness", "high", "camera", "2026-09-22T12:00:00Z")));
    assertEquals(400, post("/assessments", request(p)).statusCode());
  }

  @Test
  void nullObservationsAreRejectedAsBadInput() throws Exception {
    var body =
        Map.of(
            "formula", formula(),
            "profile", Map.of("skinType", "dry", "observations", Arrays.asList((Object) null)),
            "goals", List.of("hydration"));
    assertEquals(400, post("/assessments", body).statusCode());
  }

  @Test
  void publicationsAreImmutableAndApprovalRequiresReview() throws Exception {
    String content = Files.readString(PACK);
    store.importPack(content); // Repeated boot/publication is idempotent.
    assertThrows(
        IllegalArgumentException.class,
        () -> store.importPack(content.replace("100% Plant-Derived Squalane", "Changed name")));
    assertThrows(
        IllegalArgumentException.class,
        () -> store.importPack(content.replace("pending_review", "approved")));
  }

  @Test
  void candidateImportsResumeAndNeverPublish(@TempDir Path dir) throws Exception {
    Path file = dir.resolve("feed.jsonl");
    Files.writeString(
        file,
        "{\"code\":\"8809416470009\",\"ingredients_text\":\"Different formula\"}\n"
            + "{\"id\":\"another\"}\n{\"code\":\"\",\"empty\":1}\n");
    UUID job = ingestion.importCandidates(file, "openbeautyfacts");
    assertEquals(job, ingestion.importCandidates(file, "openbeautyfacts"));
    assertEquals(
        3,
        db.sql("SELECT checkpoint FROM import_jobs WHERE id=:id")
            .param("id", job)
            .query(Integer.class)
            .single());
    assertEquals(
        2,
        db.sql("SELECT count(*) FROM source_observations WHERE job_id=:id")
            .param("id", job)
            .query(Integer.class)
            .single());
    assertEquals(1, store.lookup("08809416470009", "US").size());
    assertEquals(
        1,
        db.sql("SELECT count(*) FROM import_rejections WHERE job_id=:id")
            .param("id", job)
            .query(Integer.class)
            .single());
    // Simulate a crash after a committed row. Reclaiming must not duplicate it.
    db.sql(
            "UPDATE import_jobs SET status='running',checkpoint=1,lease_until=now()-interval '1"
                + " minute' WHERE id=:id")
        .param("id", job)
        .update();
    ingestion.importCandidates(file, "openbeautyfacts");
    assertEquals(
        1,
        db.sql("SELECT count(*) FROM import_rejections WHERE job_id=:id")
            .param("id", job)
            .query(Integer.class)
            .single());
    assertEquals(
        2,
        db.sql("SELECT count(*) FROM source_observations WHERE job_id=:id")
            .param("id", job)
            .query(Integer.class)
            .single());
    assertTrue(ingestion.exportCandidates(dir.resolve("queue.jsonl")) >= 2);
    assertThrows(
        java.nio.file.FileAlreadyExistsException.class,
        () -> ingestion.exportCandidates(dir.resolve("queue.jsonl")));
  }

  @Test
  void explicitHistoricalModelCanScoreOnlyItsReviewedCase() throws Exception {
    // Synthetic implementation fixture, never bundled with app/catalog data.
    var baseline = assessments.assess(request(profile()));
    var pack =
        json.readValue(Files.readString(PACK), Pack.class);
    var evidence =
        new Evidence(
            "test-evidence-only",
            "Synthetic test evidence",
            "https://example.test/evidence",
            "test",
            "Not clinical data",
            "Test reviewer",
            "2026-09-22",
            Map.of());
    var model =
        new Model(
            "test-approved-only",
            "test-evidence",
            "test-identity",
            "approved",
            GOALS,
            List.of(
                new Review(
                    "Reviewer A", "dermatology", "2026-09-22", "https://example.test/protocol"),
                new Review(
                    "Reviewer B",
                    "cosmetic science",
                    "2026-09-22",
                    "https://example.test/protocol")),
            List.of(
                new ScoreRule(
                    "test-case",
                    "hydration",
                    baseline.formula().hash(),
                    "dry",
                    List.of(),
                    List.of(),
                    70,
                    List.of(evidence.id()),
                    "Synthetic fixture only")),
            "mean_all_selected",
            "https://example.test/validation",
            "https://example.test/rubric");
    store.importPack(
        json.writeValueAsString(
            new Pack("test-identity", pack.ingredients(), List.of(evidence), List.of(), model)));
    var approved =
        assessments.assess(
            new AssessmentRequest(formula(), profile(), List.of("hydration"), model.version()));
    assertEquals(70, approved.overallScore());
    var partial =
        assessments.assess(
            new AssessmentRequest(
                formula(), profile(), List.of("hydration", "breakouts"), model.version()));
    assertNull(partial.overallScore());
    var changed =
        assessments.assess(
            new AssessmentRequest(
                formula(), profile("Phenoxyethanol"), List.of("hydration"), model.version()));
    assertNull(changed.overallScore());
    assertEquals("pending-review-v4", store.currentModel().version());
  }
}

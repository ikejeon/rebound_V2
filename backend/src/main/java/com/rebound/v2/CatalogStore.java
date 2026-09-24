package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;
import tools.jackson.databind.json.JsonMapper;

@Component
@org.springframework.core.annotation.Order(0)
public class CatalogStore implements ApplicationRunner {
  private final JdbcClient db;
  private final TransactionTemplate transactions;
  private final String packPath;
  private final String activeVersion;
  private final JsonMapper json = JsonMapper.builder().build();

  public CatalogStore(
      JdbcClient db,
      TransactionTemplate transactions,
      @Value("${rebound.pack}") String packPath,
      @Value("${rebound.model-version}") String activeVersion) {
    this.db = db;
    this.transactions = transactions;
    this.packPath = packPath;
    this.activeVersion = activeVersion;
  }

  @Override
  public void run(ApplicationArguments args) throws Exception {
    if (!Files.isRegularFile(Path.of(packPath)))
      throw new IllegalStateException("Reviewed data pack not found: " + packPath);
    importPack(Files.readString(Path.of(packPath)));
    model(activeVersion); // Fail startup rather than silently choose another model.
  }

  public void importPack(String content) {
    Pack pack = json.readValue(content, Pack.class);
    validate(pack);
    transactions.executeWithoutResult(
        tx -> {
          // Serialize publication, including across concurrently starting API replicas.
          db.sql("SELECT pg_advisory_xact_lock(73291087)").query(Object.class).optional();
          String digest = Hashes.of(json.writeValueAsString(pack));
          var existing =
              db.sql("SELECT content_hash FROM data_packs WHERE version=:v")
                  .param("v", pack.version())
                  .query(String.class)
                  .optional();
          if (existing.isPresent()) {
            if (!existing.get().equals(digest))
              throw new IllegalArgumentException("Data packs are immutable; publish a new version");
            return;
          }
          for (Ingredient i : pack.ingredients())
            db.sql(
                    "INSERT INTO ingredients(version,id,canonical_name,aliases,identity_source)"
                        + " VALUES (:v,:id,:name,CAST(:aliases AS jsonb),:source)")
                .param("v", pack.version())
                .param("id", i.id())
                .param("name", i.canonicalName())
                .param("aliases", json.writeValueAsString(i.aliases()))
                .param("source", i.identitySource())
                .update();
          for (Evidence e : pack.evidence()) immutable("evidence", "id", e.id(), e, false);
          for (Formula f : pack.formulas()) {
            String encoded = json.writeValueAsString(f);
            var old = formulaOptional(f.id());
            if (old.isPresent()) {
              if (!old.get().equals(f))
                throw new IllegalArgumentException("Formula versions are immutable: " + f.id());
            } else
              db.sql(
                      "INSERT INTO formula_versions(id,barcode,market,status,content_hash,content)"
                          + " VALUES(:id,:b,:m,:s,:h,CAST(:c AS jsonb))")
                  .param("id", f.id())
                  .param("b", f.barcode() == null ? null : Barcode.normalize(f.barcode()))
                  .param("m", f.market())
                  .param("s", f.status())
                  .param("h", Hashes.of(encoded))
                  .param("c", encoded)
                  .update();
          }
          immutable("assessment_models", "version", pack.model().version(), pack.model(), true);
          db.sql("INSERT INTO data_packs(version,content_hash) VALUES(:v,:h)")
              .param("v", pack.version())
              .param("h", digest)
              .update();
        });
  }

  private void immutable(String table, String key, String id, Object value, boolean withHash) {
    String encoded = json.writeValueAsString(value);
    var old =
        db.sql("SELECT content::text FROM " + table + " WHERE " + key + "=:id")
            .param("id", id)
            .query(String.class)
            .optional();
    if (old.isPresent()) {
      if (!json.readTree(old.get()).equals(json.readTree(encoded)))
        throw new IllegalArgumentException("Immutable record changed: " + id);
    } else if (withHash)
      db.sql(
              "INSERT INTO "
                  + table
                  + "("
                  + key
                  + ",content,content_hash) VALUES(:id,CAST(:c AS jsonb),:h)")
          .param("id", id)
          .param("c", encoded)
          .param("h", Hashes.of(encoded))
          .update();
    else
      db.sql("INSERT INTO " + table + "(" + key + ",content) VALUES(:id,CAST(:c AS jsonb))")
          .param("id", id)
          .param("c", encoded)
          .update();
  }

  static void validate(Pack pack) {
    if (pack == null
        || pack.version() == null
        || pack.model() == null
        || !pack.version().equals(pack.model().normalizationVersion()))
      throw new IllegalArgumentException("Pack/model normalization versions must agree");
    Objects.requireNonNull(pack.ingredients());
    Objects.requireNonNull(pack.evidence());
    Objects.requireNonNull(pack.formulas());
    Set<String> ids = new HashSet<>();
    Map<String, String> aliases = new HashMap<>();
    for (Ingredient i : pack.ingredients()) {
      if (!ids.add(i.id())) throw new IllegalArgumentException("Duplicate ingredient id");
      for (String name : allNames(i)) {
        String prior = aliases.putIfAbsent(Normalizer.key(name), i.id());
        if (prior != null && !prior.equals(i.id()))
          throw new IllegalArgumentException("Ambiguous ingredient alias: " + name);
      }
    }
    Set<String> evidenceIds = new HashSet<>();
    for (Evidence e : pack.evidence()) {
      if (!evidenceIds.add(e.id()) || !httpUrl(e.url()))
        throw new IllegalArgumentException("Invalid evidence source");
    }
    for (Formula f : pack.formulas()) {
      if (f.ingredientsText() == null
          || f.ingredientsText().isBlank()
          || !httpUrl(f.sourceUrl())
          || !Set.of("candidate", "source_checked").contains(f.status())
          || !CATEGORIES.contains(f.category()))
        throw new IllegalArgumentException("Invalid formula/source");
      if (f.barcode() != null) Barcode.normalize(f.barcode());
    }
    Model m = pack.model();
    if (!Set.of("pending_review", "approved").contains(m.status())
        || !GOALS.containsAll(m.supportedGoals()))
      throw new IllegalArgumentException("Invalid assessment model");
    if (!Set.of("none", "mean_all_selected").contains(m.aggregation()))
      throw new IllegalArgumentException("Unsupported aggregation");
    if (m.status().equals("approved")) {
      if (m.reviews().stream()
                  .map(Review::reviewer)
                  .filter(s -> s != null && !s.isBlank())
                  .distinct()
                  .count()
              < 2
          || !httpUrl(m.validationReportUrl())
          || !httpUrl(m.rubricUrl())
          || m.rules().isEmpty())
        throw new IllegalArgumentException(
            "Approved models require two reviewers, a rubric, validation report, and rules");
      for (Review r : m.reviews())
        if (r.discipline() == null
            || r.discipline().isBlank()
            || r.reviewedAt() == null
            || r.reviewedAt().isBlank()
            || !httpUrl(r.protocolUrl()))
          throw new IllegalArgumentException("Incomplete scientific review");
    }
    Set<String> ruleKeys = new HashSet<>();
    for (ScoreRule rule : m.rules()) {
      if (rule.score() < 0
          || rule.score() > 100
          || !m.supportedGoals().contains(rule.goal())
          || rule.formulaHash() == null
          || !rule.formulaHash().matches("[a-f0-9]{64}")
          || rule.skinType() == null
          || rule.rationale() == null
          || rule.rationale().isBlank()
          || rule.evidenceIds().isEmpty()
          || !evidenceIds.containsAll(rule.evidenceIds()))
        throw new IllegalArgumentException("Invalid score rule");
      String key =
          rule.goal()
              + rule.formulaHash()
              + rule.skinType()
              + new TreeSet<>(rule.avoidIngredients())
              + new TreeSet<>(rule.observationKeys());
      if (!ruleKeys.add(key)) throw new IllegalArgumentException("Overlapping approved rules");
      if (m.status().equals("approved"))
        for (Evidence e : pack.evidence())
          if (rule.evidenceIds().contains(e.id())
              && (e.reviewedBy() == null
                  || e.reviewedBy().isBlank()
                  || e.reviewedAt() == null
                  || e.reviewedAt().isBlank()))
            throw new IllegalArgumentException("Scored evidence needs review");
    }
  }

  static boolean httpUrl(String url) {
    try {
      var uri = java.net.URI.create(url);
      return Set.of("https", "http").contains(uri.getScheme()) && uri.getHost() != null;
    } catch (Exception e) {
      return false;
    }
  }

  static List<String> allNames(Ingredient i) {
    var names = new ArrayList<>(i.aliases());
    names.add(i.canonicalName());
    names.add(i.id());
    return names;
  }

  public Model currentModel() {
    return model(activeVersion);
  }

  public Model model(String version) {
    return db.sql("SELECT content::text FROM assessment_models WHERE version=:v")
        .param("v", version)
        .query(String.class)
        .optional()
        .map(s -> json.readValue(s, Model.class))
        .orElseThrow(() -> new NoSuchElementException("Assessment model not found"));
  }

  public List<Ingredient> ingredients(String version) {
    return db.sql("SELECT * FROM ingredients WHERE version=:v ORDER BY id")
        .param("v", version)
        .query(
            (rs, n) ->
                new Ingredient(
                    rs.getString("id"),
                    rs.getString("canonical_name"),
                    Arrays.asList(json.readValue(rs.getString("aliases"), String[].class)),
                    rs.getString("identity_source")))
        .list();
  }

  public Optional<Formula> formulaOptional(String id) {
    return db.sql("SELECT content::text FROM formula_versions WHERE id=:id")
        .param("id", id)
        .query(String.class)
        .optional()
        .map(s -> json.readValue(s, Formula.class));
  }

  public Formula formula(String id) {
    return formulaOptional(id).orElseThrow(() -> new NoSuchElementException("Formula not found"));
  }

  public List<Formula> lookup(String barcode, String market) {
    return db
        .sql(
            "SELECT content::text FROM formula_versions WHERE barcode=:b AND market=:m ORDER BY"
                + " created_at DESC,id")
        .param("b", barcode)
        .param("m", market)
        .query(String.class)
        .list()
        .stream()
        .map(s -> json.readValue(s, Formula.class))
        .toList();
  }

  public List<Formula> browse() {
    return db
        .sql(
            "SELECT content::text FROM formula_versions WHERE status='source_checked' ORDER BY id"
                + " LIMIT 100")
        .query(String.class)
        .list()
        .stream()
        .map(s -> json.readValue(s, Formula.class))
        .toList();
  }

  public Evidence evidence(String id) {
    return db.sql("SELECT content::text FROM evidence WHERE id=:id")
        .param("id", id)
        .query(String.class)
        .optional()
        .map(s -> json.readValue(s, Evidence.class))
        .orElseThrow(() -> new NoSuchElementException("Evidence not found"));
  }
}

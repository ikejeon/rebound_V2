package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.core.annotation.Order;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

@Component
@Order(0)
public class CatalogStore implements ApplicationRunner {
  private static final long PUBLICATION_LOCK = 73291087;
  private static final String EVIDENCE_BY_ID = "SELECT content::text FROM evidence WHERE id=:id";
  private static final String FORMULA_BY_ID =
      "SELECT content::text FROM formula_versions WHERE id=:id";
  private static final String MODEL_BY_VERSION =
      "SELECT content::text FROM assessment_models WHERE version=:id";

  private final JdbcClient db;
  private final TransactionTemplate transactions;
  private final String packPath;
  private final String activeVersion;
  private final Map<String, Normalizer> dictionaries = new ConcurrentHashMap<>();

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
    Path pack = Path.of(packPath);
    if (!Files.isRegularFile(pack))
      throw new IllegalStateException("Reviewed data pack not found: " + packPath);
    importPack(Files.readString(pack));
    model(activeVersion); // Fail startup rather than silently choose another model.
  }

  public void importPack(String content) {
    Pack pack = Json.MAPPER.readValue(content, Pack.class);
    PackValidator.validate(pack);
    transactions.executeWithoutResult(ignored -> publish(pack));
  }

  private void publish(Pack pack) {
    // Serialize publication, including across concurrently starting API replicas.
    db.sql("SELECT pg_advisory_xact_lock(:lock)")
        .param("lock", PUBLICATION_LOCK)
        .query(Object.class)
        .optional();
    String digest = Hashes.of(Json.MAPPER.writeValueAsString(pack));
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
    publishIngredients(pack.version(), pack.ingredients());
    for (Evidence e : pack.evidence()) publishEvidence(e);
    for (Formula f : pack.formulas()) publishFormula(f);
    publishModel(pack.model());
    db.sql("INSERT INTO data_packs(version,content_hash) VALUES(:v,:h)")
        .param("v", pack.version())
        .param("h", digest)
        .update();
  }

  /** One statement for the whole list: a pack can hold tens of thousands of names. */
  private void publishIngredients(String version, List<Ingredient> ingredients) {
    db.sql(
            "INSERT INTO ingredients(version,id,canonical_name,aliases,identity_source)"
                + " SELECT :v,id,\"canonicalName\",aliases,\"identitySource\""
                + " FROM jsonb_to_recordset(CAST(:rows AS jsonb))"
                + " AS row(id text,\"canonicalName\" text,aliases jsonb,\"identitySource\" text)")
        .param("v", version)
        .param("rows", Json.MAPPER.writeValueAsString(ingredients))
        .update();
  }

  private void publishEvidence(Evidence e) {
    if (alreadyPublished(EVIDENCE_BY_ID, e.id(), e, Evidence.class)) return;
    db.sql("INSERT INTO evidence(id,content) VALUES(:id,CAST(:c AS jsonb))")
        .param("id", e.id())
        .param("c", Json.MAPPER.writeValueAsString(e))
        .update();
  }

  private void publishFormula(Formula f) {
    if (alreadyPublished(FORMULA_BY_ID, f.id(), f, Formula.class)) return;
    String encoded = Json.MAPPER.writeValueAsString(f);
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

  private void publishModel(Model m) {
    if (alreadyPublished(MODEL_BY_VERSION, m.version(), m, Model.class)) return;
    String encoded = Json.MAPPER.writeValueAsString(m);
    db.sql(
            "INSERT INTO assessment_models(version,content,content_hash)"
                + " VALUES(:id,CAST(:c AS jsonb),:h)")
        .param("id", m.version())
        .param("c", encoded)
        .param("h", Hashes.of(encoded))
        .update();
  }

  /** Published records never change: an identical one is skipped and a different one refused. */
  private <T> boolean alreadyPublished(String sql, String id, T value, Class<T> type) {
    Optional<T> published = find(sql, id, type);
    if (published.isPresent() && !published.get().equals(value))
      throw new IllegalArgumentException("Immutable record changed: " + id);
    return published.isPresent();
  }

  private <T> Optional<T> find(String sql, String id, Class<T> type) {
    return db.sql(sql)
        .param("id", id)
        .query(String.class)
        .optional()
        .map(s -> Json.MAPPER.readValue(s, type));
  }

  public Model currentModel() {
    return model(activeVersion);
  }

  public Model model(String version) {
    return find(MODEL_BY_VERSION, version, Model.class)
        .orElseThrow(() -> new NoSuchElementException("Assessment model not found"));
  }

  /** Published names never change, so each version is read once. */
  Normalizer dictionary(String version) {
    return dictionaries.computeIfAbsent(version, v -> new Normalizer(ingredients(v), v));
  }

  private List<Ingredient> ingredients(String version) {
    return db.sql("SELECT * FROM ingredients WHERE version=:v ORDER BY id")
        .param("v", version)
        .query(
            (rs, n) ->
                new Ingredient(
                    rs.getString("id"),
                    rs.getString("canonical_name"),
                    Arrays.asList(Json.MAPPER.readValue(rs.getString("aliases"), String[].class)),
                    rs.getString("identity_source")))
        .list();
  }

  public Formula formula(String id) {
    return find(FORMULA_BY_ID, id, Formula.class)
        .orElseThrow(() -> new NoSuchElementException("Formula not found"));
  }

  public Evidence evidence(String id) {
    return find(EVIDENCE_BY_ID, id, Evidence.class)
        .orElseThrow(() -> new NoSuchElementException("Evidence not found"));
  }

  public List<Formula> lookup(String barcode, String market) {
    return formulas(
        db.sql(
                "SELECT content::text FROM formula_versions WHERE barcode=:b AND market=:m"
                    + " ORDER BY created_at DESC,id")
            .param("b", barcode)
            .param("m", market));
  }

  public List<Formula> browse() {
    return formulas(
        db.sql(
            "SELECT content::text FROM formula_versions WHERE status='source_checked'"
                + " ORDER BY id LIMIT 100"));
  }

  private static List<Formula> formulas(JdbcClient.StatementSpec query) {
    return query.query(String.class).list().stream()
        .map(s -> Json.MAPPER.readValue(s, Formula.class))
        .toList();
  }
}

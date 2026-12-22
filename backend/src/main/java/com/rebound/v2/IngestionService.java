package com.rebound.v2;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.*;
import java.util.*;
import java.util.zip.GZIPInputStream;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.support.TransactionTemplate;
import tools.jackson.databind.JsonNode;

@Service
public class IngestionService {
  private static final Set<String> SOURCES =
      Set.of("openbeautyfacts", "manufacturer_export", "licensed_feed");
  private static final int MAX_ROW_LENGTH = 2_000_000;

  private final JdbcClient db;
  private final TransactionTemplate tx;

  public IngestionService(JdbcClient db, TransactionTemplate tx) {
    this.db = db;
    this.tx = tx;
  }

  /** One worker's fenced claim on a job. A stale token can no longer write. */
  private record Lease(UUID job, UUID token, String source, int checkpoint) {}

  /** Imports a JSONL file once, resuming after the last committed row of a failed attempt. */
  public UUID importCandidates(Path file, String source) throws IOException {
    if (!SOURCES.contains(source))
      throw new IllegalArgumentException("Unsupported candidate source");
    UUID job = findOrCreateJob(source, Hashes.of(source + ":" + fileDigest(file)));
    if (status(job).equals("complete")) return job;
    Lease lease = claim(job, source);
    try (BufferedReader reader = open(file)) {
      String line;
      int row = 0;
      while ((line = reader.readLine()) != null) {
        if (++row > lease.checkpoint()) importRow(lease, row, line);
      }
      complete(lease);
      return job;
    } catch (Exception e) {
      recordFailure(lease, e);
      throw e;
    }
  }

  private static String fileDigest(Path file) throws IOException {
    try {
      MessageDigest digest = MessageDigest.getInstance("SHA-256");
      try (var stream = new DigestInputStream(Files.newInputStream(file), digest)) {
        stream.transferTo(OutputStream.nullOutputStream());
      }
      return HexFormat.of().formatHex(digest.digest());
    } catch (NoSuchAlgorithmException e) {
      throw new IllegalStateException(e);
    }
  }

  private static BufferedReader open(Path file) throws IOException {
    InputStream input = Files.newInputStream(file);
    try {
      InputStream decoded = file.toString().endsWith(".gz") ? new GZIPInputStream(input) : input;
      return new BufferedReader(new InputStreamReader(decoded, StandardCharsets.UTF_8));
    } catch (IOException e) {
      input.close();
      throw e;
    }
  }

  private UUID findOrCreateJob(String source, String digest) {
    db.sql(
            "INSERT INTO import_jobs(id,source,content_hash) VALUES(:id,:s,:h)"
                + " ON CONFLICT(content_hash) DO NOTHING")
        .param("id", UUID.randomUUID())
        .param("s", source)
        .param("h", digest)
        .update();
    return db.sql("SELECT id FROM import_jobs WHERE content_hash=:h")
        .param("h", digest)
        .query(UUID.class)
        .single();
  }

  private String status(UUID job) {
    return db.sql("SELECT status FROM import_jobs WHERE id=:id")
        .param("id", job)
        .query(String.class)
        .single();
  }

  private Lease claim(UUID job, String source) {
    UUID token = UUID.randomUUID();
    return db.sql(
            "UPDATE import_jobs SET status='running',attempts=attempts+1,lease_token=:t,"
                + "lease_until=now()+interval '5 minutes',error=NULL WHERE id=:id"
                + " AND (status IN ('pending','failed')"
                + " OR (status='running' AND lease_until<now())) RETURNING checkpoint")
        .param("id", job)
        .param("t", token)
        .query(Integer.class)
        .optional()
        .map(checkpoint -> new Lease(job, token, source, checkpoint))
        .orElseThrow(
            () -> new IllegalStateException("This import already has an active worker"));
  }

  /** Stores a row and advances the checkpoint in one transaction. */
  private void importRow(Lease lease, int row, String payload) {
    if (payload.length() > MAX_ROW_LENGTH)
      throw new IllegalArgumentException("Candidate row exceeds 2 MB");
    tx.executeWithoutResult(
        ignored -> {
          renew(lease);
          if (!payload.isBlank()) storeCandidate(lease, row, payload);
          db.sql("UPDATE import_jobs SET checkpoint=:p WHERE id=:id AND lease_token=:t")
              .param("p", row)
              .param("id", lease.job())
              .param("t", lease.token())
              .update();
        });
  }

  /** Checking ownership also locks the row, fencing expired workers before any write. */
  private void renew(Lease lease) {
    int renewed =
        db.sql(
                "UPDATE import_jobs SET lease_until=now()+interval '5 minutes'"
                    + " WHERE id=:id AND lease_token=:t AND status='running'")
            .param("id", lease.job())
            .param("t", lease.token())
            .update();
    if (renewed != 1) throw new IllegalStateException("Import lease lost");
  }

  private void storeCandidate(Lease lease, int row, String payload) {
    JsonNode candidate = Json.MAPPER.readTree(payload);
    if (!candidate.isObject())
      throw new IllegalArgumentException("Candidate rows must be JSON objects");
    String identity = candidate.path("code").asString("");
    if (identity.isBlank()) identity = candidate.path("id").asString("");
    if (identity.isBlank()) {
      db.sql(
              "INSERT INTO import_rejections(job_id,row_number,reason,raw_content)"
                  + " VALUES(:j,:r,'missing_source_identity',:c) ON CONFLICT DO NOTHING")
          .param("j", lease.job())
          .param("r", row)
          .param("c", payload)
          .update();
      return;
    }
    String canonical = Json.MAPPER.writeValueAsString(candidate);
    db.sql(
            "INSERT INTO source_observations(job_id,source_key,content_hash,content)"
                + " VALUES(:j,:s,:h,CAST(:c AS jsonb))"
                + " ON CONFLICT(source_key,content_hash) DO NOTHING")
        .param("j", lease.job())
        .param("s", lease.source() + ":" + identity)
        .param("h", Hashes.of(canonical))
        .param("c", canonical)
        .update();
  }

  private void complete(Lease lease) {
    int finished =
        db.sql(
                "UPDATE import_jobs SET status='complete',lease_until=NULL,lease_token=NULL"
                    + " WHERE id=:id AND lease_token=:t")
            .param("id", lease.job())
            .param("t", lease.token())
            .update();
    if (finished != 1) throw new IllegalStateException("Import lease lost before completion");
  }

  private void recordFailure(Lease lease, Exception cause) {
    db.sql(
            "UPDATE import_jobs SET status='failed',lease_until=NULL,lease_token=NULL,error=:e"
                + " WHERE id=:id AND lease_token=:t")
        .param("id", lease.job())
        .param("t", lease.token())
        .param(
            "e", "Import failed at next row after checkpoint; " + cause.getClass().getSimpleName())
        .update();
  }

  /** Writes every observation as JSONL for reviewers and returns how many were written. */
  public int exportCandidates(Path output) throws IOException {
    int count = 0;
    long last = 0;
    // CREATE_NEW prevents overwriting a reviewer's edits.
    try (var writer = Files.newBufferedWriter(output, StandardOpenOption.CREATE_NEW)) {
      List<Observation> page;
      while (!(page = observationsAfter(last)).isEmpty()) {
        for (Observation row : page) {
          writer.write(Json.MAPPER.writeValueAsString(row));
          writer.newLine();
        }
        last = page.getLast().observationId();
        count += page.size();
      }
    }
    return count;
  }

  private record Observation(
      long observationId, String sourceKey, String hash, JsonNode candidate) {}

  private List<Observation> observationsAfter(long id) {
    return db.sql(
            "SELECT id,source_key,content_hash,content::text FROM source_observations"
                + " WHERE id>:last ORDER BY id LIMIT 500")
        .param("last", id)
        .query(
            (rs, n) ->
                new Observation(
                    rs.getLong("id"),
                    rs.getString("source_key"),
                    rs.getString("content_hash"),
                    Json.MAPPER.readTree(rs.getString("content"))))
        .list();
  }
}

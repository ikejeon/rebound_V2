package com.rebound.v2;

import java.io.*;
import java.nio.file.*;
import java.security.*;
import java.util.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.support.TransactionTemplate;
import tools.jackson.databind.json.JsonMapper;

@Service
public class IngestionService {
  private final JdbcClient db;
  private final TransactionTemplate tx;
  private final JsonMapper json = JsonMapper.builder().build();

  public IngestionService(JdbcClient db, TransactionTemplate tx) {
    this.db = db;
    this.tx = tx;
  }

  public UUID importCandidates(Path file, String source) throws IOException {
    if (!Set.of("openbeautyfacts", "manufacturer_export", "licensed_feed").contains(source))
      throw new IllegalArgumentException("Unsupported candidate source");
    String digest;
    try {
      MessageDigest md = MessageDigest.getInstance("SHA-256");
      try (var stream = new DigestInputStream(Files.newInputStream(file), md)) {
        stream.transferTo(OutputStream.nullOutputStream());
      }
      digest = Hashes.of(source + ":" + HexFormat.of().formatHex(md.digest()));
    } catch (NoSuchAlgorithmException e) {
      throw new IllegalStateException(e);
    }
    UUID candidate = UUID.randomUUID();
    db.sql(
            "INSERT INTO import_jobs(id,source,content_hash) VALUES(:id,:s,:h) ON"
                + " CONFLICT(content_hash) DO NOTHING")
        .param("id", candidate)
        .param("s", source)
        .param("h", digest)
        .update();
    UUID job =
        db.sql("SELECT id FROM import_jobs WHERE content_hash=:h")
            .param("h", digest)
            .query(UUID.class)
            .single();
    if (db.sql("SELECT status FROM import_jobs WHERE id=:id")
        .param("id", job)
        .query(String.class)
        .single()
        .equals("complete")) return job;
    UUID token = UUID.randomUUID();
    int claimed =
        db.sql(
                "UPDATE import_jobs SET"
                    + " status='running',attempts=attempts+1,lease_token=:t,lease_until=now()+interval"
                    + " '5 minutes',error=NULL WHERE id=:id AND (status IN ('pending','failed') OR"
                    + " (status='running' AND lease_until<now()))")
            .param("id", job)
            .param("t", token)
            .update();
    if (claimed != 1) throw new IllegalStateException("This import already has an active worker");
    int checkpoint =
        db.sql("SELECT checkpoint FROM import_jobs WHERE id=:id")
            .param("id", job)
            .query(Integer.class)
            .single();
    try (InputStream input = Files.newInputStream(file);
        InputStream decoded =
            file.toString().endsWith(".gz") ? new java.util.zip.GZIPInputStream(input) : input;
        BufferedReader reader =
            new BufferedReader(
                new InputStreamReader(decoded, java.nio.charset.StandardCharsets.UTF_8))) {
      String line;
      int number = 0;
      while ((line = reader.readLine()) != null) {
        number++;
        if (number <= checkpoint) continue;
        int position = number;
        if (line.length() > 2_000_000)
          throw new IllegalArgumentException("Candidate row exceeds 2 MB");
        String payload = line;
        tx.executeWithoutResult(
            status -> {
              // Ownership check also locks the row, fencing expired workers before writes.
              int renewed =
                  db.sql(
                          "UPDATE import_jobs SET lease_until=now()+interval '5 minutes' WHERE"
                              + " id=:id AND lease_token=:t AND status='running'")
                      .param("id", job)
                      .param("t", token)
                      .update();
              if (renewed != 1) throw new IllegalStateException("Import lease lost");
              if (!payload.isBlank()) {
                var node = json.readTree(payload);
                if (!node.isObject())
                  throw new IllegalArgumentException("Candidate rows must be JSON objects");
                String canonical = json.writeValueAsString(node);
                String external = node.path("code").asText("");
                if (external.isBlank()) external = node.path("id").asText("");
                if (external.isBlank()) {
                  db.sql(
                          "INSERT INTO import_rejections(job_id,row_number,reason,raw_content) "
                              + "VALUES(:j,:r,'missing_source_identity',:c) ON CONFLICT DO NOTHING")
                      .param("j", job)
                      .param("r", position)
                      .param("c", payload)
                      .update();
                } else {
                  db.sql(
                          "INSERT INTO source_observations(job_id,source_key,content_hash,content)"
                              + " VALUES(:j,:s,:h,CAST(:c AS jsonb)) ON"
                              + " CONFLICT(source_key,content_hash) DO NOTHING")
                      .param("j", job)
                      .param("s", source + ":" + external)
                      .param("h", Hashes.of(canonical))
                      .param("c", canonical)
                      .update();
                }
              }
              db.sql("UPDATE import_jobs SET checkpoint=:p WHERE id=:id AND lease_token=:t")
                  .param("p", position)
                  .param("id", job)
                  .param("t", token)
                  .update();
            });
      }
      int finished =
          db.sql(
                  "UPDATE import_jobs SET status='complete',lease_until=NULL,lease_token=NULL WHERE"
                      + " id=:id AND lease_token=:t")
              .param("id", job)
              .param("t", token)
              .update();
      if (finished != 1) throw new IllegalStateException("Import lease lost before completion");
      return job;
    } catch (Exception e) {
      db.sql(
              "UPDATE import_jobs SET status='failed',lease_until=NULL,lease_token=NULL,error=:e"
                  + " WHERE id=:id AND lease_token=:t")
          .param("id", job)
          .param("t", token)
          .param("e", "Import failed at next row after checkpoint; " + e.getClass().getSimpleName())
          .update();
      throw e;
    }
  }

  public int exportCandidates(Path output) throws IOException {
    int count = 0;
    long last = 0;
    // CREATE_NEW prevents overwriting a reviewer's edits.
    try (var writer = Files.newBufferedWriter(output, StandardOpenOption.CREATE_NEW)) {
      while (true) {
        var rows =
            db.sql(
                    "SELECT id,source_key,content_hash,content::text FROM source_observations WHERE"
                        + " id>:last ORDER BY id LIMIT 500")
                .param("last", last)
                .query(
                    (rs, n) ->
                        Map.of(
                            "observationId",
                            rs.getLong("id"),
                            "sourceKey",
                            rs.getString("source_key"),
                            "hash",
                            rs.getString("content_hash"),
                            "candidate",
                            json.readTree(rs.getString("content"))))
                .list();
        if (rows.isEmpty()) break;
        for (var row : rows) {
          writer.write(json.writeValueAsString(row));
          writer.newLine();
          last = (Long) row.get("observationId");
          count++;
        }
      }
    }
    return count;
  }
}

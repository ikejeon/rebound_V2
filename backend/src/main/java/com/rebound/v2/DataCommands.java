package com.rebound.v2;

import java.nio.file.*;
import java.util.UUID;
import org.springframework.boot.*;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;

@Component
@Order(100)
public class DataCommands implements ApplicationRunner {
  private final CatalogStore catalog;
  private final IngestionService ingestion;
  private final BetaAccess beta;

  public DataCommands(CatalogStore catalog, IngestionService ingestion, BetaAccess beta) {
    this.catalog = catalog;
    this.ingestion = ingestion;
    this.beta = beta;
  }

  @Override
  public void run(ApplicationArguments args) throws Exception {
    if (!args.containsOption("rebound.command")) return;
    switch (option(args, "rebound.command")) {
      case "import-candidates" ->
          System.out.println(
              "Import job: "
                  + ingestion.importCandidates(
                      Path.of(option(args, "input")), option(args, "source")));
      case "export-review-queue" ->
          System.out.println(
              "Exported observations: "
                  + ingestion.exportCandidates(Path.of(option(args, "output"))));
      case "publish-pack" -> {
        catalog.importPack(Files.readString(Path.of(option(args, "input"))));
        System.out.println(
            "Immutable reviewed pack published. Activate explicitly by model version.");
      }
      case "issue-beta-token" -> {
        var issued = beta.issue();
        System.out.println("Beta token ID: " + issued.id());
        System.out.println("Beta token (shown once): " + issued.token());
      }
      case "revoke-beta-token" -> {
        beta.revoke(UUID.fromString(option(args, "token-id")));
        System.out.println("Beta token revoked.");
      }
      case "delete-beta-token" -> {
        beta.delete(option(args, "token"));
        System.out.println("Beta token and its usage records deleted.");
      }
      default -> throw new IllegalArgumentException("Unknown data command");
    }
  }

  private static String option(ApplicationArguments args, String key) {
    var values = args.getOptionValues(key);
    if (values == null || values.size() != 1 || values.getFirst().isBlank())
      throw new IllegalArgumentException("Expected --" + key + "=value");
    return values.getFirst();
  }
}

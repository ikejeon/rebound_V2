package com.rebound.v2;

import java.net.URI;
import java.util.List;

/** The only sites whose content may support an AI explanation. */
final class TrustedSources {
  static final List<String> DOMAINS =
      List.of(
          "cir-safety.org",
          "fda.gov",
          "aad.org",
          "pubmed.ncbi.nlm.nih.gov",
          "pmc.ncbi.nlm.nih.gov",
          "ec.europa.eu");

  private TrustedSources() {}

  static boolean allows(String url) {
    try {
      URI uri = URI.create(url);
      String host = uri.getHost();
      return "https".equals(uri.getScheme())
          && uri.getUserInfo() == null
          && host != null
          && DOMAINS.stream().anyMatch(d -> host.equals(d) || host.endsWith("." + d));
    } catch (IllegalArgumentException e) {
      return false;
    }
  }
}

package com.rebound.v2;

import static org.junit.jupiter.api.Assertions.*;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class TrustedSourcesTest {
  @ParameterizedTest
  @ValueSource(strings = {"https://fda.gov/a", "https://www.cir-safety.org/x?y=1"})
  void allowsListedDomainsAndTheirSubdomains(String url) {
    assertTrue(TrustedSources.allows(url));
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "http://fda.gov/a",
        "https://notfda.gov/a",
        "https://fda.gov.example.test/a",
        "https://user@fda.gov/a",
        "https:///a",
        "//fda.gov/a",
        "not a url",
        ""
      })
  void rejectsLookalikesInsecureAndMalformedUrls(String url) {
    assertFalse(TrustedSources.allows(url));
  }
}

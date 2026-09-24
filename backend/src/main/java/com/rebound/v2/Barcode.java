package com.rebound.v2;

final class Barcode {
  private Barcode() {}

  static String normalize(String raw) {
    String code = raw.trim();
    if (!code.matches("(?:[0-9]{8}|[0-9]{12}|[0-9]{13}|[0-9]{14})"))
      throw new IllegalArgumentException("Enter an EAN-8, UPC-A, EAN-13, or GTIN-14 barcode");
    int sum = 0, weight = 3;
    for (int i = code.length() - 2; i >= 0; i--) {
      sum += (code.charAt(i) - '0') * weight;
      weight = 4 - weight;
    }
    if ((10 - sum % 10) % 10 != code.charAt(code.length() - 1) - '0')
      throw new IllegalArgumentException("Barcode check digit does not match");
    return "0".repeat(14 - code.length()) + code;
  }
}

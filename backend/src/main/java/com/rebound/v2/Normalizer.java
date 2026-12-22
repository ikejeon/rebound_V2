package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import java.text.Normalizer.Form;
import java.util.*;

final class Normalizer {
  private final Map<String, Ingredient> dictionary = new HashMap<>();
  private final String version;

  Normalizer(List<Ingredient> ingredients, String version) {
    this.version = version;
    for (Ingredient i : ingredients)
      for (String alias : allNames(i)) dictionary.put(key(alias), i);
  }

  static String key(String s) {
    return java.text.Normalizer.normalize(s, Form.NFKC)
        .toLowerCase(Locale.ROOT)
        .strip()
        .replaceAll("\\s+", " ");
  }

  static List<String> allNames(Ingredient i) {
    var names = new ArrayList<>(i.aliases());
    names.add(i.canonicalName());
    names.add(i.id());
    return names;
  }

  Ingredient identify(String text) {
    return dictionary.get(key(text));
  }

  FormulaSnapshot resolve(ResolveRequest request, Formula catalog) {
    if (!CATEGORIES.contains(request.category())
        || !Set.of("leave_on", "rinse_off", "unknown").contains(request.useType()))
      throw new IllegalArgumentException("Unsupported category or use type");
    String text = request.ingredientsText();
    if (text == null || text.isBlank()) text = catalog == null ? "" : catalog.ingredientsText();
    if (text.isBlank()) throw new IllegalArgumentException("An ingredient declaration is required");
    if (!"US".equals(request.market()))
      throw new IllegalArgumentException("The current assessment market is US");
    String cleaned = text.strip().replaceFirst("(?i)^ingredients\\s*:\\s*", "");
    // A comma between digits belongs to an INCI name (e.g. 1,2-Hexanediol).
    // Do not split botanical parentheticals or silently fix misspellings.
    List<String> raw = splitIngredients(cleaned);
    List<IngredientToken> tokens = new ArrayList<>();
    List<String> unknown = new ArrayList<>();
    for (String token : raw) {
      Ingredient found = identify(token);
      tokens.add(
          new IngredientToken(
              token,
              found == null ? null : found.id(),
              found == null ? token : found.canonicalName()));
      if (found == null) unknown.add(token);
    }
    if (tokens.isEmpty() || tokens.size() > 300)
      throw new IllegalArgumentException("Check the ingredient declaration length");
    boolean unchanged =
        catalog != null
            && key(text).equals(key(catalog.ingredientsText()))
            && request.category().equals(catalog.category())
            && request.useType().equals(catalog.useType());
    Map<String, Double> concentrations = unchanged ? catalog.concentrations() : Map.of();
    String semantic =
        request.market()
            + "|"
            + request.category()
            + "|"
            + request.useType()
            + "|"
            + tokens.stream()
                .map(t -> t.ingredientId() == null ? "unknown:" + key(t.raw()) : t.ingredientId())
                .toList()
            + "|"
            + new TreeMap<>(concentrations);
    return new FormulaSnapshot(
        unchanged ? catalog.id() : null,
        unchanged
            ? catalog.name()
            : request.labelName() != null && !request.labelName().isBlank()
                ? request.labelName().strip()
                : catalog == null ? "Your ingredient label" : catalog.name(),
        catalog == null ? "" : catalog.brand(),
        request.market(),
        request.category(),
        request.useType(),
        text,
        List.copyOf(tokens),
        List.copyOf(unknown),
        request.confirmed(),
        unchanged ? catalog.status() : "user_confirmed_text",
        unchanged ? catalog.sourceUrl() : null,
        unchanged ? catalog.retrievedAt() : null,
        concentrations,
        version,
        Hashes.of(semantic));
  }

  static List<String> splitIngredients(String text) {
    List<String> result = new ArrayList<>();
    StringBuilder current = new StringBuilder();
    int depth = 0;
    for (int i = 0; i < text.length(); i++) {
      char c = text.charAt(i);
      if (c == '(' || c == '[') depth++;
      if (c == ')' || c == ']') depth--;
      boolean numericComma =
          c == ','
              && i > 0
              && i + 1 < text.length()
              && Character.isDigit(text.charAt(i - 1))
              && Character.isDigit(text.charAt(i + 1));
      if (depth == 0 && ((c == ',' && !numericComma) || c == ';' || c == '\n')) {
        if (!current.toString().isBlank()) result.add(current.toString().strip());
        current.setLength(0);
      } else current.append(c);
      if (depth < 0)
        throw new IllegalArgumentException("Unbalanced parentheses in ingredient label");
    }
    if (depth != 0)
      throw new IllegalArgumentException("Check the label for an incomplete ingredient name");
    if (!current.toString().isBlank())
      result.add(current.toString().strip().replaceFirst("\\.$", ""));
    return result;
  }
}

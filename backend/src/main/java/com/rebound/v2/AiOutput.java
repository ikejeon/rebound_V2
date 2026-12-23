package com.rebound.v2;

import static com.rebound.v2.AiContracts.*;
import static com.rebound.v2.Contracts.*;

import java.util.*;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

/**
 * Validates untrusted model output against the label and the sources it was given. Anything
 * uncited, out of bounds, or outside the permitted wording rejects the whole response.
 */
final class AiOutput {
  private static final int MAX_CLAIMS = 12;
  private static final int MAX_SUGGESTIONS = 20;
  private static final int MAX_REFERENCES = 3;
  private static final Pattern PROHIBITED =
      Pattern.compile(
          "\\b\\d+(?:\\.\\d+)?\\s*%"
              + "|\\b(cure[sd]?|curing|treat(?:s|ed|ing|ment|ments)?"
              + "|diagnos(?:e|es|ed|ing|is|tic)|spf|concentrations?|scores?|ratings?)\\b",
          Pattern.CASE_INSENSITIVE);

  static final class InvalidResponse extends RuntimeException {}

  /**
   * Tells the model what this class checks. One broken rule discards the whole reply, so every
   * check must be stated here. The length is below the limit because replies tend to run over.
   * Medical claims come first: sources make them, and no word list can catch them all.
   */
  static String rules(String ingredientNames) {
    return "Leave out diseases, medical conditions and drug-like effects such as relieving pain, "
        + "killing microbes or fighting cancer, even when a source reports them. "
        + "Software checks the reply and discards all of it if any rule is broken. "
        + "Copy each ingredient exactly from "
        + ingredientNames
        + ", even when a source uses another name for it. Give at most "
        + MAX_CLAIMS
        + " claims, each a single sentence under 300 characters that cites one to "
        + MAX_REFERENCES
        + " source IDs, copied in full. Never write a percentage or the words cure, treat, "
        + "treatment, diagnose, diagnosis, SPF, concentration, score or rating in any form, "
        + "even to repeat a source or to say that something does not apply. "
        + "Reword the fact without them or leave it out. ";
  }

  private final Map<?, ?> response;
  private final List<IngredientToken> ingredients;
  private final Map<String, Source> sources;

  AiOutput(Map<?, ?> response, List<IngredientToken> ingredients, List<Source> sources) {
    this.response = response;
    this.ingredients = ingredients;
    this.sources =
        sources.stream().collect(Collectors.toMap(Source::id, s -> s, (first, repeat) -> first));
  }

  String summary() {
    return safeText(response.get("summary"), 700);
  }

  List<String> summarySourceIds() {
    return references(response.get("summarySourceIds"));
  }

  List<Claim> claims() {
    Set<String> names = new HashSet<>();
    for (IngredientToken token : ingredients) {
      names.add(Normalizer.key(token.raw()));
      names.add(Normalizer.key(token.name()));
    }
    List<Claim> result = new ArrayList<>();
    for (Map<?, ?> entry : entries("claims", MAX_CLAIMS)) {
      String text = safeText(entry.get("text"), 400);
      String ingredient = bounded(entry.get("ingredient"), 150);
      if (!names.contains(Normalizer.key(ingredient))) throw new InvalidResponse();
      result.add(new Claim(text, ingredient, references(entry.get("sourceIds"))));
    }
    return List.copyOf(result);
  }

  /** Corrections may only target unidentified tokens and must be named by a cited source. */
  List<IdentitySuggestion> suggestions() {
    List<IdentitySuggestion> result = new ArrayList<>();
    for (Map<?, ?> entry : entries("suggestions", MAX_SUGGESTIONS)) {
      if (!(entry.get("tokenIndex") instanceof Number number)) throw new InvalidResponse();
      int index = number.intValue();
      if (index < 0 || index >= ingredients.size() || ingredients.get(index).ingredientId() != null)
        throw new InvalidResponse();
      String proposed = bounded(entry.get("proposedName"), 100);
      List<String> cited = references(entry.get("sourceIds"));
      if (cited.stream().map(sources::get).noneMatch(source -> names(source, proposed)))
        throw new InvalidResponse();
      result.add(new IdentitySuggestion(index, ingredients.get(index).raw(), proposed, cited));
    }
    return List.copyOf(result);
  }

  private static boolean names(Source source, String ingredient) {
    return Normalizer.key(source.title() + " " + source.excerpt())
        .contains(Normalizer.key(ingredient));
  }

  private List<Map<?, ?>> entries(String field, int max) {
    if (!(response.get(field) instanceof List<?> items) || items.size() > max)
      throw new InvalidResponse();
    List<Map<?, ?>> result = new ArrayList<>();
    for (Object item : items) {
      if (!(item instanceof Map<?, ?> entry)) throw new InvalidResponse();
      result.add(entry);
    }
    return result;
  }

  private List<String> references(Object raw) {
    if (!(raw instanceof List<?> ids) || ids.isEmpty() || ids.size() > MAX_REFERENCES)
      throw new InvalidResponse();
    List<String> result = new ArrayList<>();
    for (Object id : ids) {
      if (!(id instanceof String s) || !sources.containsKey(s)) throw new InvalidResponse();
      result.add(s);
    }
    return List.copyOf(result);
  }

  private static String bounded(Object raw, int max) {
    if (!(raw instanceof String s) || s.isBlank() || s.length() > max) throw new InvalidResponse();
    return s.strip();
  }

  private static String safeText(Object raw, int max) {
    String text = bounded(raw, max);
    if (PROHIBITED.matcher(text).find()) throw new InvalidResponse();
    return text;
  }
}

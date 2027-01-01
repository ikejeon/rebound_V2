package com.rebound.v2;

import static com.rebound.v2.AiContracts.*;
import static com.rebound.v2.Contracts.*;

import java.util.*;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

/**
 * Validates untrusted model output against the label and the sources it was given. Anything
 * uncited, out of bounds, or outside the permitted wording rejects the whole response. A
 * well-formed claim that strays from its ingredient, into medicine or into judging how well
 * something suits a person is only left out.
 */
final class AiOutput {
  private static final int MAX_CLAIMS = 12;
  private static final int MAX_SUGGESTIONS = 20;
  private static final int MAX_REFERENCES = 3;
  private static final Pattern PROHIBITED =
      Pattern.compile(
          "\\b\\d+(?:\\.\\d+)?\\s*%"
              + "|\\b(cure[sd]?|curing|treat(?:s|ed|ing|ment|ments)?"
              + "|diagnos(?:e|es|ed|ing|is|tic)|spf|concentrations?|scores?|ratings?"
              + "|per\\s?cent(?:s|ages?)?)\\b"
              // Ratings such as "9 out of 10" and "9/10", but not Nylon-12/6/66 or Nylon 6/12.
              + "|\\bout\\s+of\\s+(?:\\d|five\\b|ten\\b|(?:a|one)\\s+hundred\\b)"
              + "|(?<![\\w/-])\\d+(?:\\.\\d+)?\\s*/\\s*(?:5|10|20|100)\\b"
              + "|\\b(?:\\d|one|two|three|four|five)[\\s-]stars?\\b"
              // Links and web addresses. The app shows the sources itself.
              + "|://|\\]\\(|[\\p{L}\\d-]{2,}\\.\\p{L}{2,}",
          Pattern.CASE_INSENSITIVE);

  private static final Pattern MEDICAL =
      Pattern.compile(
          "\\b(?:dermatitis|eczema|psoriasis|rosacea|scabies|vitiligo|melasma|striae|melanomas?"
              + "|cancers?|carcinomas?|tumou?rs?|infections?|diseases?|disorders?|syndromes?"
              + "|lesions?|wounds?|ulcers?|patients?|pregnan(?:t|cy|cies)"
              + "|breast[\\s-]?f(?:ed|eed(?:s|ing)?)|nursing"
              + "|prescri(?:b(?:e|es|ed|ing)|ptions?)|kill(?:s|ed|ing)?|heal(?:s|ed|ing)?"
              + "|(?:start|stop)\\s+(?:using|taking))\\b",
          Pattern.CASE_INSENSITIVE);

  private static final Pattern JUDGES_FIT =
      Pattern.compile(
          "\\b(?:(?:un)?suit(?:s|ed|able|ability)?|(?:in)?compatib(?:le|ility)|match(?:es|ed|ing)?"
              + "|fits?|ideal(?:ly)?|perfect(?:ly)?|recommend(?:s|ed|ations?)?"
              + "|(?:good|great|best|right|bad|wrong|safe)\\s+(?:choice\\s+)?for\\s+your?)\\b",
          Pattern.CASE_INSENSITIVE);

  static final class InvalidResponse extends RuntimeException {}

  /**
   * Tells the model what this class checks. One broken rule discards the whole reply, so every
   * check must be stated here. The length is below the limit because replies tend to run over.
   * Medical claims come first: sources make them, and no word list can catch them all.
   */
  static String rules(String ingredientNames) {
    return "Leave out diseases, medical conditions and drug-like effects such as relieving pain, "
        + "killing microbes or fighting cancer, even when a source reports them: no eczema, "
        + "dermatitis, rosacea, wounds, infections or patients. Do not mention pregnancy, "
        + "breastfeeding or a prescription, never write kill or heal, and never tell anyone to "
        + "start or stop using something. Never judge how well something suits a person: do not "
        + "write suitable, compatible, match, fit, ideal, perfect, recommend or good for you. "
        + "Software checks the reply and discards all of it if any rule is broken. "
        + "Copy each ingredient exactly from "
        + ingredientNames
        + ", even when a source uses another name for it. Every claim must say something about "
        + "that ingredient, name it in the sentence, and cite a source that names it. Never "
        + "file a fact about one ingredient under another. Leave out water. Give at most "
        + MAX_CLAIMS
        + " claims, each a single sentence under 300 characters that cites one to "
        + MAX_REFERENCES
        + " source IDs, copied in full. Never write a percentage, a rating such as 9/10 or a web "
        + "address, or the words cure, treat, "
        + "treatment, diagnose, diagnosis, SPF, concentration, score or rating in any form, "
        + "even to repeat a source or to say that something does not apply. "
        + "Reword the fact without them or leave it out. ";
  }

  private final Map<?, ?> response;
  private final List<IngredientToken> ingredients;
  private final Map<String, Source> sources;
  private final Normalizer dictionary;

  AiOutput(
      Map<?, ?> response,
      List<IngredientToken> ingredients,
      List<Source> sources,
      Normalizer dictionary) {
    this.response = response;
    this.ingredients = ingredients;
    this.dictionary = dictionary;
    this.sources =
        sources.stream().collect(Collectors.toMap(Source::id, s -> s, (first, repeat) -> first));
  }

  String summary() {
    String summary = safeText(response.get("summary"), 700);
    if (strays(summary)) throw new InvalidResponse();
    return summary;
  }

  List<String> summarySourceIds() {
    return references(response.get("summarySourceIds"));
  }

  List<Claim> claims() {
    Set<String> onLabel =
        ingredients.stream().map(AiOutput::identity).collect(Collectors.toSet());
    List<Claim> result = new ArrayList<>();
    for (Map<?, ?> entry : entries("claims", MAX_CLAIMS)) {
      String text = safeText(entry.get("text"), 400);
      String ingredient = bounded(entry.get("ingredient"), 150);
      Claim claim = new Claim(text, ingredient, references(entry.get("sourceIds")));
      if (onLabel.contains(dictionary.identity(ingredient))
          && !strays(text)
          && isAboutItsIngredient(claim)) result.add(claim);
    }
    return List.copyOf(result);
  }

  /** What {@link Normalizer#identity} gives for every name of the ingredient on this label. */
  static String identity(IngredientToken token) {
    return token.ingredientId() == null ? Normalizer.key(token.raw()) : token.ingredientId();
  }

  private static boolean strays(String text) {
    return MEDICAL.matcher(text).find() || JUDGES_FIT.matcher(text).find();
  }

  /**
   * Research on one ingredient often describes another. Without this check, a fact about glycerin
   * was shown for products that contain only water.
   */
  private boolean isAboutItsIngredient(Claim claim) {
    Ingredient ingredient = dictionary.identify(claim.ingredient());
    if (ingredient != null && ingredient.id().equals(Normalizer.WATER)) return false;
    return dictionary.isNamedIn(claim.text(), claim.ingredient())
        && claim.sourceIds().stream()
            .map(sources::get)
            .anyMatch(
                source ->
                    dictionary.isNamedIn(
                        source.title() + " " + source.excerpt(), claim.ingredient()));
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

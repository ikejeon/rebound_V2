package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import java.text.Normalizer.Form;
import java.util.*;
import java.util.regex.Pattern;
import java.util.stream.Stream;

final class Normalizer {
  static final String WATER = "water";

  // What a label adds around a name: footnote marks, "organic" and a trailing percentage.
  private static final Pattern ANNOTATION =
      Pattern.compile(
          "[*†‡°¹²³]|^\\s*organic\\s|\\s\\d+(\\.\\d+)?\\s*%\\s*$",
          Pattern.CASE_INSENSITIVE);
  private static final Pattern PARENTHETICAL = Pattern.compile("[(\\[]([^()\\[\\]]*)[)\\]]");
  // A comma between digits is part of a name, as in 1,2-Hexanediol.
  private static final String FORM_SEPARATOR = "[/\\\\]|,(?!\\d)|(?<!\\d),";
  private static final Pattern NOT_IN_A_WORD = Pattern.compile("[^\\p{L}\\p{N}]+");

  // Words too common in ingredient names to tell one ingredient from another.
  private static final Set<String> SHARED_WORDS =
      Set.of(
          "acid", "alcohol", "butter", "chloride", "copolymer", "ester", "extract", "ferment",
          "filtrate", "flower", "fruit", "glycol", "hydrogenated", "hydrolyzed", "hydroxide",
          "juice", "leaf", "oxide", "peel", "phosphate", "potassium", "powder", "protein", "root",
          "seed", "sodium", "stearate", "sulfate", "vitamin", "water");
  private static final int MAX_SUGGESTIONS = 8;

  private final Map<String, Ingredient> dictionary = new HashMap<>();
  private final List<Ingredient> ingredients;
  private final String version;

  Normalizer(List<Ingredient> ingredients, String version) {
    this.version = version;
    this.ingredients = ingredients;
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

  /**
   * Finds the ingredient that a label entry names. Labels repeat a name in other forms, such as
   * "Water (Aqua)", "Parfum/Fragrance" or "Cocos Nucifera (Coconut) Oil". Every form that is
   * recognized must mean the same ingredient; otherwise the entry stays unidentified.
   */
  Ingredient identify(String text) {
    Ingredient exact = dictionary.get(key(text));
    if (exact != null) return exact;
    String entry = key(ANNOTATION.matcher(text).replaceAll(" "));
    String outer = key(PARENTHETICAL.matcher(entry).replaceAll(" "));
    Ingredient found = dictionary.get(outer);
    if (found == null) {
      List<Ingredient> forms = forms(outer);
      if (forms.contains(null) || Set.copyOf(forms).size() != 1) return null;
      found = forms.getFirst();
    }
    var parentheticals = PARENTHETICAL.matcher(entry);
    while (parentheticals.find())
      for (Ingredient form : forms(parentheticals.group(1)))
        if (form != null && !form.equals(found)) return null;
    return found;
  }

  /** The ingredient's ID, or the comparable form of a name that is not in this version. */
  String identity(String text) {
    Ingredient ingredient = identify(text);
    return ingredient == null ? key(text) : ingredient.id();
  }

  /** What each alternative in "Aqua/Water" or "Aqua, Eau" names; null when it is unknown. */
  private List<Ingredient> forms(String names) {
    return Arrays.stream(names.split(FORM_SEPARATOR))
        .map(name -> dictionary.get(key(name)))
        .toList();
  }

  private record Match(String name, int rank) {}

  /** Names to offer while someone types: those starting with the text first, then by length. */
  List<String> suggest(String typed) {
    String query = key(typed);
    if (query.length() < 2 || query.length() > 100)
      throw new IllegalArgumentException("Type 2 to 100 characters of an ingredient name");
    Comparator<Match> best =
        Comparator.comparingInt(Match::rank)
            .thenComparingInt(m -> m.name().length())
            .thenComparing(Match::name);
    return ingredients.stream()
        .flatMap(
            i ->
                Stream.concat(Stream.of(i.canonicalName()), i.aliases().stream())
                    .map(name -> new Match(name, rank(key(name), query)))
                    .filter(m -> m.rank() >= 0)
                    .min(best)
                    .stream())
        .sorted(best)
        .limit(MAX_SUGGESTIONS)
        .map(Match::name)
        .toList();
  }

  private static int rank(String name, String query) {
    int at = name.indexOf(query);
    if (at <= 0) return at;
    return name.contains(" " + query) ? 1 : 2;
  }

  /** The names an ingredient goes by; an unidentified one has only the given name. */
  Set<String> namesFor(String text) {
    Set<String> names = new LinkedHashSet<>(List.of(text));
    Ingredient ingredient = identify(text);
    if (ingredient != null) {
      names.add(ingredient.canonicalName());
      names.addAll(ingredient.aliases());
    }
    return names;
  }

  /**
   * Whether a label entry contains the words of an avoided name, as "Natural Fragrance" contains
   * "fragrance". This finds entries to check, not matches: they can be different ingredients.
   */
  boolean mentions(String entry, String avoided) {
    for (String name : namesFor(avoided)) {
      List<String> wanted = words(name);
      if (wanted.isEmpty()) continue;
      for (String form : namesFor(entry)) {
        List<String> present = words(form);
        if (Collections.indexOfSubList(present, wanted) >= 0) return true;
        // Every paraben is named this way, so "parabens" can be checked without a list.
        if (wanted.equals(List.of("paraben"))
            && present.stream().anyMatch(word -> word.endsWith("paraben"))) return true;
      }
    }
    return false;
  }

  /** Whether a sentence or source is about an ingredient, judged by a word particular to it. */
  boolean isNamedIn(String text, String ingredient) {
    List<String> present = words(text);
    for (String name : namesFor(ingredient)) {
      List<String> all = words(name);
      List<String> particular =
          all.stream().filter(word -> word.length() > 3 && !SHARED_WORDS.contains(word)).toList();
      if (particular.isEmpty()
          ? !all.isEmpty() && Collections.indexOfSubList(present, all) >= 0
          : particular.stream().anyMatch(present::contains)) return true;
    }
    return false;
  }

  /** Lower-case words without a plural ending. */
  private static List<String> words(String text) {
    return NOT_IN_A_WORD
        .splitAsStream(key(text))
        .filter(word -> !word.isEmpty())
        .map(word -> word.length() > 4 && word.endsWith("s") ? word.replaceFirst("s$", "") : word)
        .toList();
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
    // Do not split parentheticals or silently fix misspellings.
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

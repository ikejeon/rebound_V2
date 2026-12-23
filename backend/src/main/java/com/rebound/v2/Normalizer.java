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
  // The closing bracket can be missing, as in "Water (Aqua".
  private static final Pattern PARENTHETICAL =
      Pattern.compile("[(\\[]([^()\\[\\]]*)(?:[)\\]]|$)");
  // "CI 77891" is a color index number; small print is often read as "Cl" or without the space.
  private static final Pattern COLOR_INDEX = Pattern.compile("\\bc[il1]\\s?(\\d{5})\\b");
  private static final Pattern COLOR_IN_BRACKETS =
      Pattern.compile("[(\\[,/&\\s](ci \\d{5})\\b(?=[^()]*(?:[)\\]]|$))");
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
  private static final int MAX_CORRECTIONS = 60;

  // Between names. Some brands use bullets, which are also read as a raised dot.
  private static final String SEPARATORS = ",;\n•·∙●|";
  private static final Pattern SPACED_DASH = Pattern.compile("\\s[-–—]\\s");
  // Words between the names of one label: "Inactive ingredients", "[+/- May Contain: ...".
  private static final Pattern HEADING =
      Pattern.compile(
          "(?:^|(?<![\\p{L}]))(?:(?:in|non-)?active |non-medicinal |other )?"
              + "ingr[eé]dient(?:s|es)?(?:\\s*/\\s*ingr[eé]dient(?:s|es)?)*\\s*:\\s*"
              + "|^\\s*ingredients\\s|\\b(?:inactive|other) ingredients\\b",
          Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);
  private static final String PLUS_MINUS = "(?:\\+\\s?/\\s?-|±)";
  private static final Pattern MAY_CONTAIN =
      Pattern.compile(
          "[.\\s]*[\\[(]?\\s*" + PLUS_MINUS + "?\\s*[\\[(]?\\b(?:may contain|peut contenir)"
              + "(?:\\s*/\\s*peut contenir)?\\s*[\\[(]?" + PLUS_MINUS + "?[)\\]:\\s]*"
              + "|[\\[(]\\s*" + PLUS_MINUS + "[)\\]:\\s]*",
          Pattern.CASE_INSENSITIVE);
  // The start of "1,2-Hexanediol", which cameras also read as "1, 2-" or "l,2-".
  private static final Pattern LEADING_NUMBERS =
      Pattern.compile("(?<=^|[,;•\\n]\\s{0,3})([\\dlI]),\\s?(\\d-)");

  private final Map<String, Ingredient> dictionary = new HashMap<>();
  // By letters and digits alone; empty when these are the same for different ingredients.
  private final Map<String, Optional<Ingredient>> spellings = new HashMap<>();
  private final NearNames near;
  private final List<Ingredient> ingredients;
  private final String version;

  Normalizer(List<Ingredient> ingredients, String version) {
    this.version = version;
    this.ingredients = ingredients;
    for (Ingredient i : ingredients)
      for (String alias : allNames(i)) {
        dictionary.put(key(alias), i);
        spellings.merge(
            spelling(alias), Optional.of(i), (a, b) -> a.equals(b) ? a : Optional.empty());
      }
    near = new NearNames(ingredients);
  }

  static String key(String s) {
    return java.text.Normalizer.normalize(s, Form.NFKC)
        .toLowerCase(Locale.ROOT)
        .strip()
        .replaceAll("\\s+", " ");
  }

  /**
   * The letters and digits of a name. Labels vary the rest, as in "Propyl Paraben", "PEG 100
   * Stearate" and "Coco Glucoside", and the British spelling of sulfate and aluminum.
   */
  static String spelling(String name) {
    StringBuilder result = new StringBuilder();
    boolean gap = false;
    for (char c : key(name).toCharArray()) {
      if (!Character.isLetterOrDigit(c)) {
        gap = true;
        continue;
      }
      int end = result.length() - 1;
      // "1,2" is not "12".
      if (gap && Character.isDigit(c) && end >= 0 && Character.isDigit(result.charAt(end)))
        result.append(' ');
      result.append(c);
      gap = false;
    }
    return result.toString().replace("sulph", "sulf").replace("aluminium", "aluminum");
  }

  private Ingredient lookup(String name) {
    Ingredient exact = dictionary.get(key(name));
    return exact != null
        ? exact
        : spellings.getOrDefault(spelling(name), Optional.empty()).orElse(null);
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
    Ingredient exact = lookup(text);
    if (exact != null) return exact;
    String entry =
        COLOR_INDEX
            .matcher(key(ANNOTATION.matcher(text).replaceAll(" ")))
            .replaceAll("ci $1");
    String outer = key(PARENTHETICAL.matcher(entry).replaceAll(" "));
    Ingredient found = lookup(outer);
    if (found == null) {
      List<Ingredient> forms = forms(outer);
      if (forms.stream().allMatch(Objects::isNull)) return colorIn(entry);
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
        .map(this::lookup)
        .toList();
  }

  /** A color index number says which color it is, as in "Red 7 Lake (CI 15850)". */
  private Ingredient colorIn(String entry) {
    List<Ingredient> colors =
        COLOR_IN_BRACKETS
            .matcher(entry)
            .results()
            .map(match -> lookup(match.group(1)))
            .distinct()
            .toList();
    return colors.size() == 1 ? colors.getFirst() : null;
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
    // A misspelled name stays unknown. It gets a suggestion, which only the user can accept.
    List<String> raw = splitIngredients(text);
    List<IngredientToken> tokens = new ArrayList<>();
    List<String> unknown = new ArrayList<>();
    List<NameSuggestion> suggestions = new ArrayList<>();
    for (String token : raw) {
      Ingredient found = identify(token);
      tokens.add(
          new IngredientToken(
              token,
              found == null ? null : found.id(),
              found == null ? token : found.canonicalName()));
      if (found != null) continue;
      unknown.add(token);
      String name = suggestions.size() < MAX_CORRECTIONS ? near.find(token) : null;
      if (name != null) suggestions.add(new NameSuggestion(tokens.size() - 1, token, name));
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
                : catalog == null ? "Your product" : catalog.name(),
        catalog == null ? "" : catalog.brand(),
        request.market(),
        request.category(),
        request.useType(),
        text,
        List.copyOf(tokens),
        List.copyOf(unknown),
        List.copyOf(suggestions),
        request.confirmed(),
        unchanged ? catalog.status() : "user_confirmed_text",
        unchanged ? catalog.sourceUrl() : null,
        unchanged ? catalog.retrievedAt() : null,
        concentrations,
        version,
        Hashes.of(semantic));
  }

  /**
   * Separates the names on a label. Separators inside brackets belong to a name, as in "Camellia
   * Sinensis (Green Tea, Leaf) Extract". A bracket without its partner, which cameras often miss,
   * is an ordinary character: otherwise it would hide every name after it.
   */
  static List<String> splitIngredients(String label) {
    String names = HEADING.matcher(label).replaceAll("; ");
    String text =
        LEADING_NUMBERS
            .matcher(MAY_CONTAIN.matcher(names).replaceAll("; "))
            .replaceAll(m -> m.group(1).replaceAll("[lI]", "1") + "," + m.group(2));
    long separators = text.chars().filter(c -> SEPARATORS.indexOf(c) >= 0).count();
    long dashes = SPACED_DASH.matcher(text).results().count();
    if (dashes > 2 && dashes > separators) text = SPACED_DASH.matcher(text).replaceAll(", ");

    BitSet inBrackets = new BitSet();
    Deque<Integer> open = new ArrayDeque<>();
    for (int i = 0; i < text.length(); i++) {
      char c = text.charAt(i);
      if (c == '(' || c == '[') open.push(i);
      if ((c == ')' || c == ']') && !open.isEmpty()) inBrackets.set(open.pop(), i);
    }
    List<String> result = new ArrayList<>();
    int start = 0;
    for (int i = 0; i <= text.length(); i++) {
      if (i < text.length() && (inBrackets.get(i) || !isSeparator(text, i))) continue;
      String name = text.substring(start, i).strip();
      if (i == text.length()) name = name.replaceFirst("\\.$", "");
      if (!name.isEmpty()) result.add(name);
      start = i + 1;
    }
    return result;
  }

  /** A comma between digits belongs to a name, as in 1,2-Hexanediol. */
  private static boolean isSeparator(String text, int at) {
    char c = text.charAt(at);
    boolean insideNumber =
        c == ','
            && at > 0
            && at + 1 < text.length()
            && Character.isDigit(text.charAt(at - 1))
            && Character.isDigit(text.charAt(at + 1));
    return SEPARATORS.indexOf(c) >= 0 && !insideNumber;
  }
}

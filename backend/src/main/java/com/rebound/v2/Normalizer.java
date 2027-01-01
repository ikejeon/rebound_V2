package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import java.text.Normalizer.Form;
import java.util.*;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.Stream;

final class Normalizer {
  static final String WATER = "water";
  /** Stands for letters of a label that could not be read. */
  static final String UNREADABLE = "[?]";

  // What a label adds around a name: footnote marks, "organic", an amount or a drug standard.
  private static final Pattern ANNOTATION =
      Pattern.compile(
          "[*†‡°¹²³]|^\\s*organic\\s|(?:^|\\s)\\d+(\\.\\d+)?\\s*%(?:\\s*[wv]/[wv])?(?=\\s|\\(|$)"
              + "|,?\\s(?:usp|nf)(?=\\s*(?:\\(|\\d|$))",
          Pattern.CASE_INSENSITIVE);
  // The closing bracket can be missing, as in "Water (Aqua".
  private static final Pattern PARENTHETICAL =
      Pattern.compile("[(\\[]([^()\\[\\]]*)(?:[)\\]]|$)");
  // "CI 77891" is a color index number, also written "C.I. 77891" or "CI-77891"; small print is
  // often read as "Cl" or without the space.
  private static final Pattern COLOR_INDEX =
      Pattern.compile("\\bc\\.?[il1][-.]?\\s?(\\d{5})\\b");
  // US labels write a certified color as "FD&C Yellow No. 5", "Yellow #5" or "Yellow 5 Lake".
  private static final Pattern US_COLOR =
      Pattern.compile(
          "(ext\\.? )?(?:f?d ?(?:&|and) ?c )?(black|blue|brown|green|orange|red|violet|yellow)"
              + " ?(?:no\\.? ?|number |# ?)?(\\d{1,2})(?: (?:(?:aluminum|barium|calcium) )?lake)?");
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
  // Unclear entries to look into, and pairs of words in them that can begin and end a name. Both
  // are more than a badly photographed label needs.
  private static final int MAX_CORRECTIONS = 60;
  private static final int MAX_EFFORT = 3000;
  private static final int MAX_NAME_LINES = 3;
  // What can stand beside a color index number, as in "Yellow 5 Aluminum Lake (CI 19140)".
  private static final Set<String> COLOR_WORDS =
      Set.of(
          "aluminum", "ammonium", "barium", "black", "blue", "brilliant", "bronze", "brown",
          "calcium", "color", "ferric", "gold", "green", "iron", "lake", "orange", "oxide", "pearl",
          "pigment", "pink", "powder", "purple", "red", "silver", "sodium", "ultramarine", "violet",
          "white", "yellow");
  // Words that names of one plant's oil or extract differ in: the part of the plant, or "essential".
  private static final Set<String> PLANT_PARTS =
      Set.of(
          "bark", "berry", "bran", "branch", "bud", "bulb", "essential", "flower", "fruit", "germ",
          "herb", "hull", "kernel", "leaf", "needle", "nut", "peel", "pericarp", "petal", "plant",
          "rhizome", "rind", "root", "seed", "shell", "shoot", "sprout", "stalk", "stem", "top",
          "twig", "wood");

  private static final String WORD = "[\\p{L}\\p{N}]++";
  private static final String FREE = "[-‐‑–\\s]free\\b";
  private static final String CLAIM_START = "\\b(?:free\\s(?:of|from)|no|without|sans)\\s(?=\\p{L}{2})";
  // What a label says is not in the product: "Paraben-Free", "no parabens & no sulfates".
  private static final Pattern CLAIM =
      Pattern.compile(
          "(?<![\\p{L}\\p{N}])" + WORD + FREE + "(?!\\s(?:of|from)\\b)"
              + "|" + CLAIM_START + "(?:(?:added|any|artificial|harsh|synthetic)\\s)*+" + WORD
              + "(?:(?:,?\\s(?:and|or|nor|&)\\s|,\\s|\\s?/\\s?)(?:no\\s)?" + WORD + ")*+",
          Pattern.CASE_INSENSITIVE);
  // A claim that may go on after its first word, as in "without sodium laureth sulfate".
  private static final Pattern OPEN_CLAIM =
      Pattern.compile(
          CLAIM_START + "|(?:\\band\\s|\\bor\\s|[&/]\\s?)" + WORD + FREE,
          Pattern.CASE_INSENSITIVE);

  // Between names. Some brands use bullets, which are also read as a raised dot.
  private static final String SEPARATORS = ",;\n•·∙●|";
  private static final Pattern SPACED_DASH = Pattern.compile("\\s[-–—]\\s");
  // Words between the names of one label: "Inactive ingredients", "[+/- May Contain: ...".
  private static final Pattern HEADING =
      Pattern.compile(
          "(?:^|(?<![\\p{L}]))(?:(?:in|non-)?active |non-medicinal |other )?"
              + "ingr[eé]dient(?:s|es)?(?:\\s*/\\s*ingr[eé]dient(?:s|es)?){0,5}\\s*:\\s*"
              + "|^\\s*ingredients\\s|\\b(?:inactive|other) ingredients\\b",
          Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);
  private static final String PLUS_MINUS = "(?:\\+\\s?/\\s?-|±)";
  // Its first repetitions are limited so that a long row of spaces takes no more time than text.
  private static final Pattern MAY_CONTAIN =
      Pattern.compile(
          "[.\\s]{0,9}[\\[(]?\\s{0,3}" + PLUS_MINUS + "?\\s{0,3}[\\[(]?\\b(?:may contain|peut contenir)"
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
  private final RunOnNames runOn;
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
    runOn = new RunOnNames(name -> named(name) != null, this::nearest);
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
    if (exact != null) return exact;
    var color = US_COLOR.matcher(key(name));
    if (color.matches()) {
      String series = color.group(1) == null ? "" : "ext. ";
      return dictionary.get(series + color.group(2) + " " + color.group(3));
    }
    return spellings.getOrDefault(spelling(name), Optional.empty()).orElse(null);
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
   * recognized must mean the same ingredient; otherwise the entry stays unidentified. A color index
   * number only repeats which color is meant, as in "Mica (CI 77019)". An entry with a gap names
   * nothing for certain: "[?] Alcohol" can be Cetearyl Alcohol.
   */
  Ingredient identify(String text) {
    if (text.contains(UNREADABLE)) return null;
    Ingredient named = named(text);
    if (named != null) return named;
    // "Red Lake (CI 15850)" is not a known name, but its number is.
    String entry = plain(text);
    if (forms(outer(entry)).stream().anyMatch(Objects::nonNull)) return null;
    Set<Ingredient> colors = new HashSet<>();
    COLOR_INDEX.matcher(entry).results().forEach(m -> colors.add(lookup(m.group())));
    Ingredient color = only(colors);
    if (color == null) return null;
    // Any other word can belong to a misread name that runs together with the color.
    Set<String> known = new HashSet<>(COLOR_WORDS);
    allNames(color).forEach(name -> known.addAll(words(name)));
    return words(COLOR_INDEX.matcher(entry).replaceAll(" ")).stream()
            .allMatch(word -> word.length() < 3 || known.contains(word))
        ? color
        : null;
  }

  /** The ingredient that the words of an entry name, leaving out color index numbers. */
  private Ingredient named(String text) {
    Ingredient exact = lookup(text);
    if (exact != null) return exact;
    String entry = plain(text);
    Set<Ingredient> meant = new HashSet<>(forms(outer(entry)));
    if (meant.contains(null)) return null;
    PARENTHETICAL
        .matcher(entry)
        .results()
        // One inside a name explains a part of it: "Aloe Barbadensis (Aloe Vera) Leaf Juice".
        .filter(m -> outer(entry.substring(m.end())).isBlank())
        .forEach(m -> meant.addAll(forms(m.group(1))));
    meant.remove(null);
    if (meant.size() > 1) meant.removeIf(i -> COLOR_INDEX.matcher(i.id()).matches());
    return only(meant);
  }

  private static String outer(String entry) {
    return PARENTHETICAL.matcher(entry).replaceAll(" ");
  }

  private static Ingredient only(Collection<Ingredient> found) {
    return found.size() == 1 ? found.iterator().next() : null;
  }

  /** The entry without what labels add to names, and with color index numbers written one way. */
  private static String plain(String text) {
    return COLOR_INDEX
        .matcher(key(ANNOTATION.matcher(text).replaceAll(" ")))
        .replaceAll("ci $1");
  }

  /**
   * What to offer for an entry that is not identified: the known name it is closest to, the only
   * known name in it, as in "Beeswax/Cire d'abeille", or the names that run together in it. With a
   * gap in the entry, only a name that has more letters than were read can be right.
   */
  private String suggestion(String entry) {
    NearNames.Near close = nearest(entry);
    if (entry.contains(UNREADABLE))
      return close == null || close.distance() == 0 ? null : close.name();
    if (close != null) return close.name();
    Ingredient found = only(knownForms(entry));
    return found == null ? runOn.correct(entry) : found.canonicalName();
  }

  /**
   * The known name closest to an entry. Labels add everyday names that a known name lacks, as in
   * "Butyrospermum Parkii (Shea) Butter", but one in brackets can also be a second ingredient.
   */
  private NearNames.Near nearest(String entry) {
    NearNames.Near whole = near.find(entry);
    if (whole != null) return whole;
    String outer = outer(entry);
    boolean second =
        PARENTHETICAL.matcher(entry).results().anyMatch(m -> !knownForms(m.group(1)).isEmpty());
    return second || outer.equals(entry) ? null : near.find(outer);
  }

  private Set<Ingredient> knownForms(String entry) {
    return Arrays.stream(plain(entry).split(FORM_SEPARATOR + "|[()\\[\\]]|:\\s"))
        .filter(form -> !RunOnNames.isVague(form))
        .map(this::lookup)
        .filter(Objects::nonNull)
        .collect(Collectors.toSet());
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
   * The entry without what it says is not in the product. "Phthalate-Free Fragrance" still names a
   * fragrance, and "Paraben-Free" names nothing.
   */
  static String withoutClaims(String entry) {
    return CLAIM.matcher(entry).replaceAll(" ");
  }

  /** Whether an entry has a claim that may go on after what {@link #withoutClaims} leaves out. */
  static boolean hasOpenClaim(String entry) {
    return OPEN_CLAIM.matcher(entry).find();
  }

  /**
   * Whether a label entry contains the words of an avoided name, as "Natural Fragrance" contains
   * "fragrance". This finds entries to check, not matches: they can be different ingredients.
   */
  boolean mentions(String entry, String avoided) {
    Set<String> forms = namesFor(withoutClaims(entry));
    return namesFor(avoided).stream()
        .map(Normalizer::words)
        .filter(wanted -> !wanted.isEmpty())
        .anyMatch(
            wanted ->
                forms.stream().anyMatch(form -> Collections.indexOfSubList(words(form), wanted) >= 0));
  }

  /** Whether an unclear entry holds what may be a misread name of an avoided ingredient. */
  boolean resembles(String entry, String avoided) {
    String listed = withoutClaims(entry);
    return namesFor(avoided).stream().anyMatch(name -> NearNames.contains(listed, name));
  }

  /**
   * Whether an entry gives only a number that the avoided color shares with another: CI 15850 is the
   * number of D&C Red No. 6 and the first part of that of No. 7, and CI 77510 covers two blues. The
   * name of the avoided color then says more than the number does.
   */
  boolean sharesColorNumber(String entry, String avoided) {
    String listed = plain(entry);
    if (US_COLOR.matcher(listed).find()) return false;
    return namesFor(avoided).stream()
        .map(Normalizer::plain)
        .filter(name -> !COLOR_INDEX.matcher(name).matches())
        .flatMap(name -> COLOR_INDEX.matcher(name).results())
        .anyMatch(number -> Pattern.compile(number.group() + "(?![:\\d])").matcher(listed).find());
  }

  /**
   * Whether an entry can be from the plant of an avoided oil or extract, as Lavandula Angustifolia
   * Flower Oil is for Lavandula Angustifolia Oil: the names differ in the part of the plant, or one
   * names the oil less exactly than the other does.
   */
  boolean canBeSamePlant(String entry, String avoided) {
    String listed = withoutClaims(entry);
    return isPlantOf(listed, avoided) || isPlantOf(avoided, listed);
  }

  /** Whether a name, as it is written, fits the plant that any name of the other one gives. */
  private boolean isPlantOf(String text, String other) {
    List<String> listed = words(text);
    List<String> plant = withoutParts(listed);
    for (String name : namesFor(other)) {
      List<String> all = words(name);
      List<String> wanted = withoutParts(all);
      boolean partsDiffer = wanted.size() < all.size() || plant.size() < listed.size();
      if (partsDiffer && wanted.size() > 1 && Collections.indexOfSubList(plant, wanted) >= 0)
        return true;
    }
    if (plant.size() < 2 || !plant.contains("oil")) return false;
    Ingredient ingredient = identify(other);
    if (ingredient == null) return false;
    List<String> exact = withoutParts(words(ingredient.canonicalName()));
    return exact.indexOf(plant.getFirst()) == 0
        && plant.stream().allMatch(word -> word.equals("extract") || exact.contains(word));
  }

  private static List<String> withoutParts(List<String> words) {
    return words.stream().filter(word -> !PLANT_PARTS.contains(word)).toList();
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
    // An unclear name stays unknown. It gets a suggestion, which only the user can accept.
    List<String> raw = rejoin(entries(text));
    List<IngredientToken> tokens = new ArrayList<>();
    List<String> unknown = new ArrayList<>();
    List<NameSuggestion> suggestions = new ArrayList<>();
    int effort = 0;
    for (String token : raw) {
      Ingredient found = identify(token);
      List<String> runTogether =
          found == null && !token.contains(UNREADABLE) ? runOn.split(token) : List.of();
      for (String name : runTogether) {
        Ingredient part = named(name);
        tokens.add(new IngredientToken(name, part.id(), part.canonicalName()));
      }
      if (!runTogether.isEmpty()) continue;
      tokens.add(
          new IngredientToken(
              token,
              found == null ? null : found.id(),
              found == null ? token : found.canonicalName()));
      if (found != null) continue;
      unknown.add(token);
      int words = token.split("\\s+").length;
      effort += words * Math.min(words, RunOnNames.LONGEST_NAME);
      String name =
          unknown.size() <= MAX_CORRECTIONS && effort <= MAX_EFFORT ? suggestion(token) : null;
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
    return entries(label).stream().map(Entry::text).toList();
  }

  /** A name on a label, and whether only the end of a line separates it from the one before. */
  private record Entry(String text, boolean newLine) {}

  /**
   * Joins the names that a narrow label prints on several lines, as in "Cocamidopropyl" above
   * "Betaine". Only a break inside a known name is removed.
   */
  private List<String> rejoin(List<Entry> entries) {
    List<String> names = new ArrayList<>();
    for (int i = 0; i < entries.size(); ) {
      int end = i + 1;
      while (end < entries.size() && end - i < MAX_NAME_LINES && entries.get(end).newLine()) end++;
      for (; end > i + 1; end--) {
        List<String> parts = entries.subList(i, end).stream().map(Entry::text).toList();
        if (named(String.join(" ", parts)) != null
            && parts.stream().anyMatch(part -> named(part) == null)) break;
      }
      names.add(
          entries.subList(i, end).stream().map(Entry::text).collect(Collectors.joining(" ")));
      i = end;
    }
    return names;
  }

  private static List<Entry> entries(String label) {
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
    List<Entry> result = new ArrayList<>();
    int start = 0;
    boolean newLine = true;
    for (int i = 0; i <= text.length(); i++) {
      if (i < text.length() && (inBrackets.get(i) || !isSeparator(text, i))) continue;
      String name = text.substring(start, i).strip();
      if (i == text.length()) name = name.replaceFirst("\\.$", "");
      if (name.chars().anyMatch(Character::isLetterOrDigit)) {
        result.add(new Entry(name, newLine));
        newLine = true;
      }
      // Cameras can see the edge of a column as a bar.
      if (i < text.length()) newLine &= text.charAt(i) == '\n' || text.charAt(i) == '|';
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

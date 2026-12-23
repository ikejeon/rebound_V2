package com.rebound.v2;

import com.rebound.v2.NearNames.Near;
import java.util.*;
import java.util.function.Function;
import java.util.function.Predicate;
import java.util.regex.Pattern;

/**
 * Separates names that run together, as in "Sodium Benzoate Citric Acid". In small print a camera
 * often misses the comma between them.
 */
final class RunOnNames {
  private static final int MAX_WORDS = 60;
  private static final int LONGEST_NAME = 12;
  // Ingredient names that are also parts of other names or everyday words.
  private static final Set<String> VAGUE =
      Set.of(
          "beer", "butter", "clay", "collagen", "cream", "egg", "glass", "glycol", "gold", "milk",
          "peat", "salt", "sand", "silk", "sugar", "tin", "wine", "wool", "zinc");
  private static final Pattern SPACE = Pattern.compile("\\s+");
  // What can stand between two names, or follow one, but not begin one.
  private static final Pattern BRACKETS = Pattern.compile("[()\\[\\]]");
  private static final Pattern NO_START = Pattern.compile("^(?:[(\\[&+/*]|and\\b|\\d+(?:\\.\\d+)?\\s*%)");
  private static final Pattern LINK = Pattern.compile("(?i)\\s(?:and|&|\\+|\\(and\\))(?=\\s)");

  private final Predicate<String> known;
  private final Function<String, Near> nearest;

  RunOnNames(Predicate<String> known, Function<String, Near> nearest) {
    this.known = known;
    this.nearest = nearest;
  }

  /** The names in the entry, or none unless every word belongs to a known name. */
  List<String> split(String entry) {
    String[] words = words(entry);
    if (words.length < 2 || words.length > MAX_WORDS) return List.of();
    List<Part> parts = parts(words);
    if (parts.size() < 2 || !parts.stream().allMatch(Part::known)) return List.of();
    return parts.stream().map(Part::text).toList();
  }

  /**
   * A corrected list to offer when the entry holds several names and some are misread, or null when
   * most of it is still unclear.
   */
  String correct(String entry) {
    String[] words = words(entry);
    if (words.length < 2 || words.length > MAX_WORDS) return null;
    Deque<Part> found = new ArrayDeque<>();
    for (Part part : parts(words)) {
      String text = part.text();
      if (!part.known()) {
        // One word can be the start of a longer name whose rest is misread: "Shea Buter".
        if (!found.isEmpty() && found.getLast().known() && !SPACE.matcher(found.getLast().text()).find())
          text = found.removeLast().text() + " " + text;
        found.addAll(misread(SPACE.split(text)));
      } else found.add(part);
    }
    List<String> names = new ArrayList<>();
    int clear = 0;
    int total = 0;
    for (Part part : found) {
      String text = part.known() ? part.text() : BRACKETS.matcher(part.text()).replaceAll("");
      // What is left of a name that was cut off tells nothing.
      if (!part.known() && text.replaceAll("[^\\p{L}\\p{N}]", "").length() < 3) continue;
      names.add(text);
      total += text.length();
      if (part.known()) clear += text.length();
    }
    return names.size() > 1 && clear >= total * .5 ? String.join(", ", names) : null;
  }

  /** The words between known names, as the names they are closest to and what remains. */
  private List<Part> misread(String[] words) {
    if (words.length > LONGEST_NAME) return List.of(new Part(join(words, 0, words.length), false));
    int[] score = new int[words.length + 1];
    int[] from = new int[words.length + 1];
    String[] name = new String[words.length + 1];
    for (int end = 1; end <= words.length; end++) {
      score[end] = score[end - 1];
      from[end] = end - 1;
      for (int start = 0; start < end; start++) {
        String text = join(words, start, end);
        if (score[start] + text.length() - 2 <= score[end]) continue;
        Near near = isName(text) ? new Near(text, 0) : nearest.apply(text);
        if (near == null) continue;
        int found = score[start] + text.length() - 2 - 2 * near.distance();
        if (found > score[end]) {
          score[end] = found;
          from[end] = start;
          name[end] = near.name();
        }
      }
    }
    LinkedList<Part> parts = new LinkedList<>();
    for (int end = words.length; end > 0; end = from[end]) {
      if (name[end] != null) parts.addFirst(new Part(name[end], true));
      else if (!parts.isEmpty() && !parts.getFirst().known())
        parts.addFirst(new Part(words[end - 1] + " " + parts.removeFirst().text(), false));
      else parts.addFirst(new Part(words[end - 1], false));
    }
    return parts;
  }

  private static String[] words(String entry) {
    return SPACE.split(LINK.matcher(entry).replaceAll("").strip());
  }

  private record Part(String text, boolean known) {}

  /** The words as known names and what is between them, with as many letters known as possible. */
  private List<Part> parts(String[] words) {
    int[] score = new int[words.length + 1];
    int[] from = new int[words.length + 1];
    for (int end = 1; end <= words.length; end++) {
      score[end] = score[end - 1];
      from[end] = -1;
      for (int start = Math.max(0, end - LONGEST_NAME); start < end; start++) {
        String name = join(words, start, end);
        // Longer names win: "Sodium Hyaluronate" is not sodium and something else.
        int found = score[start] + name.length() - 2;
        if (found > score[end] && isName(name)) {
          score[end] = found;
          from[end] = start;
        }
      }
    }
    LinkedList<Part> parts = new LinkedList<>();
    int unclear = words.length;
    for (int end = words.length; end > 0; ) {
      if (from[end] < 0) {
        end--;
        continue;
      }
      if (end < unclear) parts.addFirst(new Part(join(words, end, unclear), false));
      parts.addFirst(new Part(join(words, from[end], end), true));
      end = from[end];
      unclear = end;
    }
    if (unclear > 0) parts.addFirst(new Part(join(words, 0, unclear), false));
    return parts;
  }

  /** Whether the text is too ordinary to tell an ingredient by itself. */
  static boolean isVague(String text) {
    return VAGUE.contains(Normalizer.key(text));
  }

  private boolean isName(String text) {
    String name = Normalizer.key(text);
    return name.length() > 2
        && !NO_START.matcher(name).find()
        && !isVague(name)
        && count(name, '(') == count(name, ')')
        && known.test(text);
  }

  private static long count(String text, char wanted) {
    return text.chars().filter(c -> c == wanted).count();
  }

  private static String join(String[] words, int start, int end) {
    return String.join(" ", Arrays.asList(words).subList(start, end));
  }
}

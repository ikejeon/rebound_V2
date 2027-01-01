package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import java.util.*;

/**
 * Finds the one known name that a misspelled or misread label entry is closest to. The result is a
 * question for the user, never an identification: a different ingredient can be one letter away.
 */
final class NearNames {
  /** A known name, and by how many letters the entry differs from it. */
  record Near(String name, int distance) {}

  private record Name(
      String letters, int[] counts, String numbers, Set<String> words, String text, String id) {}

  private static final int MAX_DISTANCE = 6;

  private final Map<Integer, List<Name>> byLength = new HashMap<>();
  private final Set<String> words = new HashSet<>();

  NearNames(List<Ingredient> ingredients) {
    for (Ingredient ingredient : ingredients) {
      Set<String> seen = new HashSet<>();
      List<String> names = new ArrayList<>(List.of(ingredient.canonicalName()));
      names.addAll(ingredient.aliases());
      for (String text : names) {
        String letters = letters(text);
        Set<String> parts = Set.copyOf(words(text));
        words.addAll(parts);
        if (seen.add(letters))
          byLength
              .computeIfAbsent(letters.length(), n -> new ArrayList<>())
              .add(
                  new Name(
                      letters, counts(letters), numbers(text), parts, text, ingredient.id()));
      }
    }
  }

  /** Null when no name is close, or when different ingredients are equally close. */
  Near find(String entry) {
    String letters = letters(entry);
    if (letters.length() < 5) return null;
    int[] counts = counts(letters);
    String numbers = numbers(entry);
    int limit = Math.min(MAX_DISTANCE, (letters.length() - 1) / 4);
    if (letters.length() < 11) limit = Math.min(limit, (letters.length() - 1) / 5);
    // "Silk" is one letter from "milk", but it is not a misspelling of it: known words stay.
    List<String> printed = words(entry);
    List<String> clear = printed.stream().filter(words::contains).toList();
    boolean misspelled = clear.size() < printed.size();
    Name best = null;
    boolean tied = false;
    int distance = limit + 1;
    for (int length = letters.length() - limit; length <= letters.length() + limit; length++)
      for (Name name : byLength.getOrDefault(length, List.of())) {
        if (leastDistance(counts, name.counts()) > Math.min(distance, limit)) continue;
        int found = distance(letters, name.letters(), distance);
        // Numbers tell PEG-8 from PEG-6, so they must agree unless only their shapes differ.
        if (found > distance || found > limit) continue;
        if (found > 0
            && (!misspelled
                || !numbers.equals(name.numbers())
                || !name.words().containsAll(clear))) continue;
        if (found < distance) {
          distance = found;
          best = name;
          tied = false;
        } else if (!name.id().equals(best.id())) tied = true;
      }
    return best == null || tied ? null : new Near(best.text(), distance);
  }

  /**
   * Whether an entry holds a name with at most one wrong letter in five, wherever it starts. Words
   * run together or cut off around it make no difference.
   */
  static boolean contains(String entry, String name) {
    return contains(entry, name, Integer.MAX_VALUE);
  }

  /**
   * Whether an entry is these names with a few letters wrong. A share of its letters would be too
   * many for a long entry, which can also hold an address or a brand.
   */
  static boolean isMisspelled(String entry, String names) {
    return contains(names, entry, MAX_DISTANCE);
  }

  private static boolean contains(String entry, String name, int most) {
    String text = letters(entry);
    String wanted = letters(name);
    int limit = Math.min(most, (wanted.length() - 1) / 5);
    if (limit == 0) return false;
    int[] row = new int[wanted.length() + 1];
    for (int i = 0; i < row.length; i++) row[i] = i;
    for (int j = 0; j < text.length(); j++) {
      int diagonal = 0;
      for (int i = 1; i < row.length; i++) {
        int changed = diagonal + (wanted.charAt(i - 1) == text.charAt(j) ? 0 : 1);
        diagonal = row[i];
        row[i] = Math.min(changed, Math.min(row[i], row[i - 1]) + 1);
      }
      if (row[wanted.length()] <= limit) return true;
    }
    return false;
  }

  /** How often each letter occurs, to rule out most names without comparing them in full. */
  private static int[] counts(String letters) {
    int[] counts = new int[32];
    letters.chars().forEach(c -> counts[c & 31]++);
    return counts;
  }

  private static int leastDistance(int[] a, int[] b) {
    int more = 0;
    int fewer = 0;
    for (int i = 0; i < a.length; i++) {
      int difference = a[i] - b[i];
      if (difference > 0) more += difference;
      else fewer -= difference;
    }
    return Math.max(more, fewer);
  }

  /** Letters and digits only, with those that look alike in small print made the same. */
  private static String letters(String text) {
    return Normalizer.key(text)
        .replaceAll("[^\\p{L}\\p{N}|]+", "")
        .replaceAll("[i1|]", "l")
        .replace('0', 'o')
        .replace("rn", "m")
        .replace("vv", "w");
  }

  /** The words that are long enough to be misspelled. */
  private static List<String> words(String text) {
    return Arrays.stream(Normalizer.key(text).split("[^\\p{L}]+"))
        .filter(word -> word.length() > 2)
        .toList();
  }

  private static String numbers(String text) {
    return text.replaceAll("\\D+", " ").strip();
  }

  /** The number of letters to add, remove or replace; more than {@code limit} once it exceeds it. */
  private static int distance(String a, String b, int limit) {
    if (Math.abs(a.length() - b.length()) > limit) return limit + 1;
    int[] previous = new int[b.length() + 1];
    int[] current = new int[b.length() + 1];
    for (int j = 0; j <= b.length(); j++) previous[j] = j;
    for (int i = 1; i <= a.length(); i++) {
      int from = Math.max(1, i - limit);
      int to = Math.min(b.length(), i + limit);
      Arrays.fill(current, limit + 1);
      if (i <= limit) current[0] = i;
      int least = current[0];
      for (int j = from; j <= to; j++) {
        int changed = previous[j - 1] + (a.charAt(i - 1) == b.charAt(j - 1) ? 0 : 1);
        current[j] = Math.min(changed, Math.min(previous[j], current[j - 1]) + 1);
        least = Math.min(least, current[j]);
      }
      if (least > limit) return limit + 1;
      int[] swap = previous;
      previous = current;
      current = swap;
    }
    return previous[b.length()];
  }
}

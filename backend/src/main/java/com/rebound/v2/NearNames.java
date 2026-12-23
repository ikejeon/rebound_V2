package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import java.util.*;

/**
 * Finds the one known name that a misspelled or misread label entry is closest to. The result is a
 * question for the user, never an identification: a different ingredient can be one letter away.
 */
final class NearNames {
  private record Name(String letters, String numbers, String text, String id) {}

  private final Map<Integer, List<Name>> byLength = new HashMap<>();
  private final Set<String> words = new HashSet<>();

  NearNames(List<Ingredient> ingredients) {
    for (Ingredient ingredient : ingredients) {
      Set<String> seen = new HashSet<>();
      List<String> names = new ArrayList<>(List.of(ingredient.canonicalName()));
      names.addAll(ingredient.aliases());
      for (String text : names) {
        Name name = new Name(letters(text), numbers(text), text, ingredient.id());
        words.addAll(words(text));
        if (seen.add(name.letters()))
          byLength.computeIfAbsent(name.letters().length(), n -> new ArrayList<>()).add(name);
      }
    }
  }

  /** Null when no name is close, or when different ingredients are equally close. */
  String find(String entry) {
    String letters = letters(entry);
    String numbers = numbers(entry);
    int limit = Math.min(3, (letters.length() - 1) / 5);
    if (letters.length() < 5) return null;
    // "Silk" is one letter from "milk", but it is not a misspelling of it.
    boolean misspelled = words(entry).stream().anyMatch(word -> !words.contains(word));
    Name best = null;
    boolean tied = false;
    int distance = limit + 1;
    for (int length = letters.length() - limit; length <= letters.length() + limit; length++)
      for (Name name : byLength.getOrDefault(length, List.of())) {
        int found = distance(letters, name.letters(), distance);
        // Numbers tell PEG-8 from PEG-6, so they must agree unless only their shapes differ.
        if (found > distance || found > limit) continue;
        if (found > 0 && (!misspelled || !numbers.equals(name.numbers()))) continue;
        if (found < distance) {
          distance = found;
          best = name;
          tied = false;
        } else if (!name.id().equals(best.id())) tied = true;
      }
    return best == null || tied ? null : best.text();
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

package com.rebound.v2;

import java.util.Arrays;
import java.util.regex.Pattern;

/**
 * Groups that shoppers avoid by one name. Labels list only their members, whose standard names show
 * that they belong to the group.
 */
enum IngredientGroup {
  PARABENS("a paraben", "parabens", "parabens?", "paraben\\b"),
  /** The cleansing sulfates, so not mineral salts such as zinc sulfate. */
  SULFATES(
      "a sulfate",
      "sulfates",
      "sul(?:f|ph)ates?",
      "(?:laur|myr|coc[oae]|alk(?:yl|eth)|pareth|cetyl|cetearyl|ole(?:yl|th)|stearyl|dec(?:yl|eth))"
          + ".*\\bsul(?:f|ph)ate\\b"),
  SILICONES(
      "a silicone",
      "silicones",
      "silicones?",
      "methicon(?:e|ol)\\b|siloxanes?\\b|silicone\\b|siloxysilicate\\b|silsesquioxane\\b");

  final String one;
  final String many;
  private final Pattern avoided;
  private final Pattern member;

  IngredientGroup(String one, String many, String avoided, String member) {
    this.one = one;
    this.many = many;
    this.avoided = Pattern.compile(avoided);
    this.member = Pattern.compile(member);
  }

  /** The group a user means by an avoided name, or null if it is a single ingredient. */
  static IngredientGroup named(String avoided) {
    String name = Normalizer.key(avoided);
    return Arrays.stream(values())
        .filter(group -> group.avoided.matcher(name).matches())
        .findFirst()
        .orElse(null);
  }

  boolean includes(String entry) {
    return member.matcher(Normalizer.key(entry)).find();
  }
}

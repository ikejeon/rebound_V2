package com.rebound.v2;

import java.util.Arrays;
import java.util.List;
import java.util.regex.Pattern;

/**
 * Groups that shoppers avoid by one name. Labels list only their members, whose standard names show
 * that they belong to the group.
 */
enum IngredientGroup {
  PARABENS("a paraben", "parabens", "parabens?", "paraben\\b", "paraben"),
  /** The cleansing sulfates, so not mineral salts such as zinc sulfate. */
  SULFATES(
      "a sulfate",
      "sulfates",
      "sul(?:f|ph)ates?",
      "(?:laur|myr|coc[oae]|alk(?:yl|eth)|pareth|cetyl|cetearyl|ole(?:yl|th)|stearyl|dec(?:yl|eth))"
          + ".*\\bsul(?:f|ph)ate\\b",
      "lauryl sulfate",
      "laureth sulfate"),
  SILICONES(
      "a silicone",
      "silicones",
      "silicones?",
      "methicon(?:e|ol)\\b|siloxanes?\\b|silicone\\b|siloxysilicate\\b|silsesquioxane\\b",
      "methicone",
      "siloxane"),
  /** US labels name them together, others by the number of each color. */
  IRON_OXIDES(
      "an iron oxide",
      "iron oxides",
      "iron oxides?",
      "\\biron oxides?\\b|\\bci ?77(?:489|491|492|499)\\b",
      "iron oxide");

  final String one;
  final String many;
  private final Pattern name;
  private final Pattern member;
  private final List<String> typical;

  IngredientGroup(String one, String many, String name, String member, String... typical) {
    this.one = one;
    this.many = many;
    this.name = Pattern.compile(name);
    this.member = Pattern.compile(member);
    this.typical = List.of(typical);
  }

  /** The group that a name on a list or a label means, or null if it is a single ingredient. */
  static IngredientGroup named(String text) {
    String name = Normalizer.key(text);
    return Arrays.stream(values())
        .filter(group -> group.name.matcher(name).matches())
        .findFirst()
        .orElse(null);
  }

  /** Whether an entry names a member, other than to say that the product is free of it. */
  boolean includes(String entry) {
    return member.matcher(Normalizer.key(Normalizer.withoutClaims(entry))).find();
  }

  /** Whether an unclear entry holds what may be a misread member. */
  boolean resembles(String entry) {
    String listed = Normalizer.withoutClaims(entry);
    return typical.stream().anyMatch(name -> NearNames.contains(listed, name));
  }
}

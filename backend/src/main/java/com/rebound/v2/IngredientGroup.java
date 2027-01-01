package com.rebound.v2;

import java.util.Arrays;
import java.util.List;
import java.util.regex.Pattern;

/**
 * Groups that shoppers avoid by one name. Labels list only their members, by names that need not
 * show that they belong to the group.
 */
enum IngredientGroup {
  PARABENS("a paraben", "parabens", "parabens?", "paraben\\b", List.of("paraben")),
  /** The cleansing sulfates, so not mineral salts such as zinc sulfate. */
  SULFATES(
      "a sulfate",
      "sulfates",
      "sul(?:f|ph)ates?",
      "(?:laur|myr|coc[oae]|alk(?:yl|eth)|pareth|cetyl|cetearyl|ole(?:yl|th)|stearyl|dec(?:yl|eth))"
          + ".*\\bsul(?:f|ph)ate\\b",
      List.of("lauryl sulfate", "laureth sulfate")),
  SILICONES(
      "a silicone",
      "silicones",
      "silicones?",
      "methicon(?:e|ol)\\b|siloxanes?\\b|silicone\\b|siloxysilicate\\b|silsesquioxane\\b",
      List.of("methicone", "siloxane")),
  /** US labels name them together, others by the number of each color. */
  IRON_OXIDES(
      "an iron oxide",
      "iron oxides",
      "iron oxides?",
      "\\biron oxides?\\b|\\bci ?77(?:489|491|492|499)\\b",
      List.of("iron oxide")),
  /**
   * One thing under many names: US labels give the number of the recipe, as in SD Alcohol 40-B. A
   * label that says only "Alcohol" leaves open whether it is denatured.
   */
  DENATURED_ALCOHOL(
      "a denatured alcohol",
      "denatured alcohols",
      ".*(?:" + Names.DENATURED_ALCOHOL + ").*",
      Names.DENATURED_ALCOHOL,
      List.of("alcohol denat", "sd alcohol 40"),
      "(?:grain )?alcohol|(?:ethyl alcohol|ethanol)\\b.*",
      "which denatured alcohol is made from"),
  /** Different substances, so avoiding one only raises a question about the others. */
  RETINOIDS(
      "a retinoid (related to vitamin A)",
      "retinoids (related to vitamin A)",
      "retinoids?",
      Names.RETINOID,
      List.of("retinol", "retinyl"),
      ".*(?:" + Names.RETINOID + ").*",
      null),
  FORMALDEHYDE_RELEASERS(
      "a formaldehyde releaser",
      "formaldehyde releasers",
      "formaldehyde[- ](?:releas(?:ers?|ing .*)|donors?)",
      "\\bd?mdm hydantoin|(?<!silicone )\\bquaternium[- ]?15\\b|azolidinyl urea"
          + "|\\bbronopol|2-bromo-2-nitropropane|5-bromo-5-nitro|hydroxymethylglycinate"
          + "|\\bmethenamine|\\bbenzylhemiformal|oxazolidine\\b|\\bmethylene glycol|\\bdimethylol urea"
          + "|dioxoazabicyclooctane|hydroxymethylnitromethane|\\btris\\(hydroxymethyl\\)nitromethane"
          + "|\\bparaformaldehyde|\\bpolyoxymethylene|\\btosylamide/formaldehyde resin\\b",
      List.of("dmdm hydantoin", "diazolidinyl urea", "imidazolidinyl urea"),
      "formaldehyde|formalin",
      "which is what formaldehyde releasers give off"),
  ISOTHIAZOLINONES(
      "an isothiazolinone",
      "isothiazolinones",
      "isothiazolinones?|mci/mi|mi/mci|cl ?\\+ ?me-isothiazolinone",
      "isothiazolinone\\b",
      List.of("isothiazolinone")),
  /** The 26 that the EU first required on labels, and the words that can stand for any of them. */
  FRAGRANCE_ALLERGENS(
      "a fragrance ingredient linked to allergies",
      "fragrance ingredients linked to allergies",
      "(?:eu )?(?:fragrance|perfume) allergens?",
      "^(?:fragrances?|parfum|perfume|aroma|alpha-isomethyl ionone|amyl cinnamal"
          + "|amylcinnamyl alcohol|anise alcohol|benzyl (?:alcohol|benzoate|cinnamate|salicylate)"
          + "|butylphenyl methylpropional|cinnamal|cinnamyl alcohol|citral|citronellol|coumarin"
          + "|eugenol|evernia (?:furfuracea|prunastri) extract|farnesol|geraniol|hexyl cinnamal"
          + "|hydroxycitronellal|hydroxyisohexyl 3-cyclohexene carboxaldehyde|isoeugenol"
          + "|limonene|linalool|methyl 2-octynoate)$",
      List.of(
          "fragrance",
          "limonene",
          "linalool",
          "citronellol",
          "geraniol",
          "cinnamal",
          "coumarin",
          "eugenol")),
  /** On a label, BHA is a preservative; in skincare it also means this kind of acid. */
  BETA_HYDROXY_ACIDS(
      "what skincare calls a beta hydroxy acid (BHA)",
      "what skincare calls beta hydroxy acids (BHA)",
      "bhas|.*\\bbeta[- ]hydroxy[- ]acids?\\b.*",
      "\\bsalicylic acid\\b",
      List.of("salicylic acid"),
      "bha",
      "which is usually a preservative, not a beta hydroxy acid");

  private static final class Names {
    static final String DENATURED_ALCOHOL =
        "\\b(?:alcohol|ethanol),? denat|\\bdenat(?:ured|\\.)? (?:ethyl )?(?:alcohol|ethanol)\\b"
            + "|\\bsd[- ]?alcohol\\b";
    // Bakuchiol is often called a retinol alternative, and beta-carotene pro-vitamin A.
    static final String RETINOID =
        "retin(?:-?a|o|yl)(?!\\w*[- ](?:alternative|like)\\b)|(?<!\\bpro[- ])\\bvitamin a\\b"
            + "|\\badapalene|\\btazarotene|\\btrifarotene";
  }

  /** How entries on a label are related to an avoided name, said of one entry and of several. */
  record Relation(String one, String many) {
    Relation(String both) {
      this(both, both);
    }
  }

  final String one;
  final String many;
  private final Pattern name;
  private final Pattern member;
  private final List<String> typical;
  private final Pattern relative;
  private final String relation;

  IngredientGroup(String one, String many, String name, String member, List<String> typical) {
    this(one, many, name, member, typical, null, null);
  }

  /**
   * @param relative names that are closely related to the members without being the same: avoiding
   *     one raises a question about each member, and avoiding the group a question about the name
   * @param relation how such a name is related to the group; null when it is a member itself
   */
  IngredientGroup(
      String one,
      String many,
      String name,
      String member,
      List<String> typical,
      String relative,
      String relation) {
    this.one = one;
    this.many = many;
    this.name = Pattern.compile(name);
    this.member = Pattern.compile(member);
    this.typical = typical;
    this.relative = relative == null ? null : Pattern.compile(relative);
    this.relation = relation;
  }

  /** The group that a name on a list or a label means, or null if it is a single ingredient. */
  static IngredientGroup named(String text) {
    String name = Normalizer.key(text);
    return Arrays.stream(values())
        .filter(group -> group.name.matcher(name).matches())
        .findFirst()
        .orElse(null);
  }

  /** Why an entry is a question for someone who avoids this name, or null if no group links them. */
  static Relation relation(String avoided, String entry) {
    String name = Normalizer.key(avoided);
    String listed = Normalizer.key(entry);
    for (IngredientGroup group : values()) {
      if (group.relative == null) continue;
      if (group.relative.matcher(name).matches() && group.includes(entry)) {
        String also = group.includes(avoided) ? "also " : "";
        return new Relation("which is " + also + group.one, "which are " + also + group.many);
      }
      if (group.relation != null
          && group.name.matcher(name).matches()
          && group.relative.matcher(listed).matches()) return new Relation(group.relation);
    }
    return null;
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

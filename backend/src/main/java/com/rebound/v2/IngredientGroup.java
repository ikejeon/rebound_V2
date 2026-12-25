package com.rebound.v2;

import java.util.Arrays;
import java.util.List;
import java.util.regex.Pattern;

/**
 * Groups that shoppers avoid by one name. Labels list only their members, by names that need not
 * show that they belong to the group.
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
      "iron oxide"),
  /**
   * Formaldehyde and the preservatives that release it, which labels name without saying so: those
   * that the FDA lists, and others that occur in cosmetics.
   */
  FORMALDEHYDE(
      "a source of formaldehyde",
      "sources of formaldehyde",
      "formaldehyde(?:[ -](?:releas(?:ers?|ing.*)|donors?))?|formalin",
      "^formaldehyde$|\\b(?:formalin|paraformaldehyde|methylene glycol|d?mdm hydantoin"
          + "|(?:di|imid)azolidinyl urea|(?<!silicone )quaternium[ -]?15|bronopol"
          + "|2-bromo-2-nitropropane-1,3-diol|5-bromo-5-nitro-1,3-dioxane"
          + "|sodium hydroxymethylglycinate|methenamine|benzylhemiformal|polyoxymethylene"
          + "|(?:7-ethylbicyclo|dimethyl |polymethoxy bicyclic )oxazolidine"
          + "|tosylamide/formaldehyde resin)\\b|\\btris\\(hydroxymethyl\\)nitromethane",
      "formaldehyde",
      "hydantoin",
      "diazolidinyl urea",
      "imidazolidinyl urea",
      "hydroxymethylglycinate"),
  ISOTHIAZOLINONES(
      "an isothiazolinone",
      "isothiazolinones",
      "isothiazolinones?|mci/mi|mi/mci|cl ?\\+ ?me-isothiazolinone",
      "isothiazolinone\\b",
      "isothiazolinone"),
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
      "fragrance",
      "limonene",
      "linalool",
      "citronellol",
      "geraniol",
      "cinnamal",
      "coumarin",
      "eugenol");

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

  boolean includes(String entry) {
    return member.matcher(Normalizer.key(entry)).find();
  }

  /** Whether an unclear entry holds what may be a misread member. */
  boolean resembles(String entry) {
    return typical.stream().anyMatch(name -> NearNames.contains(entry, name));
  }
}

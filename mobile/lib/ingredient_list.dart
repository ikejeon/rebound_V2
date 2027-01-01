import 'dart:math';

/// Finds the ingredient lists in the paragraphs of a photographed package.
///
/// Packages also carry directions, warnings, addresses and advertising. A list
/// follows a heading such as "Ingredients:" and ends where one of those starts.
/// Elsewhere, lines that are mostly short names between commas are a list too:
/// the heading can be misread, or in another column. What a package says it does
/// not contain is left out. Returns the lists in the order they are printed;
/// empty when nothing looks like a list.
List<String> findIngredientLists(List<String> paragraphs) {
  final lists = <String>[];
  var started = false;
  // Once a list has begun, fewer names are enough to be the rest of it.
  void addDense(String text) =>
      lists.addAll(_denseLines(_withoutClaims(text), least: started ? 3 : 5));
  for (final paragraph in paragraphs) {
    final headings = _headings(paragraph);
    var from = 0;
    for (final (index, heading) in headings.indexed) {
      addDense(paragraph.substring(from, heading.start));
      started = true;
      from = index + 1 < headings.length
          ? headings[index + 1].start
          : paragraph.length;
      final text = _withoutClaims(paragraph.substring(heading.end, from));
      final list = _untilOtherText(text);
      if (heading.active && !_isList(list)) {
        lists.add(_activeIngredients(text));
      } else {
        lists.add(list);
        addDense(text.substring(list.length));
      }
    }
    addDense(paragraph.substring(from));
  }
  final found = [
    for (final list in lists)
      if (_tidy(list) case final list when list.isNotEmpty) list,
  ];
  return found.fold(0, (sum, list) => sum + _letters(list)) < 12 ? [] : found;
}

/// The runs of lines that are mostly names between commas, [least] or more.
List<String> _denseLines(String text, {required int least}) {
  final runs = <String>[];
  var run = <String>[];
  void finish() {
    final list = run.join('\n');
    final names = _names(list);
    if (_isList(list) &&
        names >= least &&
        _address.allMatches(list).length <= (names > 4 ? names ~/ 3 : 0) &&
        (names > 4 || !_prose.hasMatch(list))) {
      runs.add(list);
    }
    run = [];
  }

  for (final line in text.split('\n')) {
    final list = _untilOtherText(line);
    final commas = _comma.allMatches(list).length;
    final prose = _prose.allMatches(list).length;
    if (prose > commas ~/ 3) {
      finish();
    } else {
      run.add(list);
    }
    if (list.length < line.length) finish();
  }
  finish();
  return runs;
}

typedef _Heading = ({int start, int end, bool active});

final _word = RegExp(r'\p{L}{7,}', unicode: true);
final _beforeHeading = RegExp(
  r'(?:(?:in|non[- ]?)?active|(?:non[- ]?)?medicinal|other|full|all|cosmetic|inci|product)[\s/|]*$',
  caseSensitive: false,
);
final _afterHeading = RegExp(
  r"^(?:'?S)?(?:[\s/|&(\[]*(?:\w{0,5}r[ée]d[^\W\d_]{3,8}|inci|panel \w+|non[- ]?m[ée]dicinaux|inactifs?|actifs?|inacti[fv]\w*)[)\]]?|\s*\(\w{1,3}\))*\s*[:;.!|\]\-–]*\s*",
  caseSensitive: false,
);
final _prose = RegExp(
  r"\b(?:the|and|your?|with|for|to|of|is|are|was|be|this|that|these|or|in|on|our|we|it|from|by|as|if|may|not|helps?|when|until|can|will|has|have|at|its|than|into|per|pour|les|des|avec|une?|dans|sur|votre|para|con|los|las|del|que|por)\b",
  caseSensitive: false,
);

/// Where the word "ingredients" introduces a list, even if it is misread.
List<_Heading> _headings(String text) {
  final found = <_Heading>[];
  for (final word in _word.allMatches(text)) {
    if (found.isNotEmpty && word.start < found.last.end) continue;
    if (!_isIngredients(word.group(0)!)) continue;
    final rowStart = text.lastIndexOf('\n', max(0, word.start - 1)) + 1;
    final row = text.substring(min(rowStart, word.start), word.start);
    final before = _beforeHeading.firstMatch(row);
    final lead = (before == null ? row : row.substring(0, before.start)).trim();
    final after = _afterHeading.firstMatch(text.substring(word.end))!;
    final marked = after.group(0)!.contains(RegExp(r'[:;!|\]]'));
    final rest = text.substring(word.end + after.end);
    final proseNext = _prose.matchAsPrefix(rest) != null;
    final capitals = word.group(0) == word.group(0)!.toUpperCase();
    if (!marked && (proseNext || (lead.isNotEmpty && !capitals))) continue;
    if (!marked && _isLowerCase(rest) && before == null) continue;
    final active =
        before != null &&
        RegExp(
          r'^(?:active|medicinal)',
          caseSensitive: false,
        ).hasMatch(before.group(0)!);
    found.add((
      // One heading can follow another on the same line.
      start: max(
        found.lastOrNull?.end ?? 0,
        word.start - row.length + lead.length,
      ),
      end: word.end + after.end,
      active: active,
    ));
  }
  return found;
}

bool _isLowerCase(String text) =>
    text.isNotEmpty && text[0] != text[0].toUpperCase();

bool _isIngredients(String word) {
  var letters = word.toLowerCase().replaceAll(RegExp('[éèê]'), 'e');
  // Two languages can run together, as in "INGREDIENTSINGRÉDIENTS".
  if (letters.length > 16) letters = letters.substring(0, 11);
  return const [
    'ingredients',
    'ingredient',
    'ingredientes',
    'ingredienti',
  ].any((known) => _distance(letters, known) <= (letters.length < 9 ? 2 : 3));
}

int _distance(String a, String b) {
  var previous = List.generate(b.length + 1, (i) => i);
  for (var i = 0; i < a.length; i++) {
    final current = [i + 1];
    for (var j = 0; j < b.length; j++) {
      current.add(
        min(
          previous[j] + (a[i] == b[j] ? 0 : 1),
          min(previous[j + 1], current[j]) + 1,
        ),
      );
    }
    previous = current;
  }
  return previous.last;
}

/// What packages print after, before or beside an ingredient list.
final _otherText = RegExp(
  r"\b(?:directions?\b|how to use|to use\b|usage\b|suggested use|warnings?\b|cautions?\b|avertissement|mise en garde|mode d.emploi|utilisation|modo de|precauci|advertencia"
  r"|distributed|distribu[ée]|dist(?:r)?\.? ?by|manufactured|fabriqu|mfd\b|mfg\b|made (?:in|with|for|by)\b|hecho en|packaged|imported|formulated"
  r"|questions?\b|comments?\b|call (?:us|1)|keep out|for external|external use|store (?:in|at|below|away)|net (?:wt|weight|cont)|fl\.? ?oz|exp(?:iry| date|\.:)|lot\b|patent"
  r"|cruelty|not tested|dermatolog|recycl|satisfaction|guarantee|other information|do not\b|avoid\b|apply\b|rinse\b|see (?:www|our|side|back)|visit\b|learn more|p\.? ?o\.? box|all rights|trademark"
  r"|(?:code )?f\.?i\.?l\.?[: #]|(?:llc|inc|ltd|corp|co)\b[.,]? ?(?:$|[A-Z\n]))"
  r"|www|https?:|\.com\b|@\w|©|™"
  r"|\b1?[- ]?\(?8\d\d\)?[- .]\d{3}[- .]\d{4}|\b(?!c[il1])[A-Z]{2},? \d{5}\b"
  r"|\*+ ?(?:certified|organic|natural|from|denotes|component|ingredient|contains|occurring)",
  caseSensitive: false,
);

// The counts below are limited to keep long text from slowing the search down.

/// "Paraben-free", also as "sulfate & silicone free, and fragrance-free". A name
/// follows the one in "Gluten-Free Oat", so that is an ingredient.
const _free =
    r"(?<!\p{L})\p{L}+(?:\s{1,3}(?:&|\+|and)\s{1,3}\p{L}+){0,3}[-–\s]\s{0,3}free(?!\p{L})";
const _allFree =
    "$_free(?:[\\s,;.&]{0,5}(?:and\\s{1,3})?$_free){0,9}"
    r"(?=[^\S\n]{0,3}(?:[^\s\p{L}\p{N}(]|$|\n))";

/// "Contains no parabens, dyes or fragrance", up to the end of the sentence. It
/// goes on after a line that ends in a comma, or before one that starts with "or".
/// Words without a name after them, as in "Free from:" above a column, stay: the
/// names alone would read as ingredients. So do "10.0% Zinc" and a misread "No S".
const _none =
    r"(?:(?<!\p{L})(?:made\s{1,3})?(?:(?:does\s{1,3}not|doesn['’]t|not)\s{1,3}contain|contain(?:s|ing)?\s{1,3}no|free\s{1,3}(?:of|from)|without)(?!\p{L})(?:\s{0,3}:(?![^\S\n]{0,3}\n))?(?=\s{0,3}[^\s.,:;!()\[\]•·∙●|])"
    r"|(?=[nz0])(?<=(?:^|[\n,;.:!•·∙●|(\[])\s{0,3})(?:(?:no|zero)\s{1,3}|(?<!\d[.,][^\S\n]{0,3})0\s?%\s{0,3})(?=\p{L}{3}))"
    r"(?:[^.:;!()\[\]\n•·∙●|]|(?<=(?:[,&]|(?<!\p{L})(?:or|and|no|of|from|without|contain))[^\S\n]{0,3})\n|\n(?=\s{0,3}(?:or|and|&)\s))*";

final _claim = RegExp(
  "[^\\S\\n]?(?:[(\\[]\\s{0,3}(?:$_free|$_none)\\s{0,3}[)\\]]|(?<![(\\[]\\s{0,3})(?:$_allFree|$_none))",
  caseSensitive: false,
  unicode: true,
);

/// Separators in a row, with a claim taken out between them.
final _gap = RegExp('[,;.!•·∙●|][\\s,;.!•·∙●|\u0000]*');
final _separator = RegExp('[,;.!•·∙●|]');

/// [text] without the ingredients that it says are not in the product. One that
/// is as long as a list may be a list: "No 1: Aqua, …" can be misread. It stays.
String _withoutClaims(String text) => text
    .replaceAllMapped(
      _claim,
      (match) => _names(match[0]!) > 8 ? match[0]! : '\u0000',
    )
    .replaceAllMapped(_gap, (match) {
      final gap = match[0]!;
      return gap.contains('\u0000')
          ? gap[0] + gap.substring(gap.lastIndexOf(_separator) + 1)
          : gap;
    })
    .replaceAll('\u0000', '');

/// Addresses also have commas. These words tell them from ingredients.
final _address = RegExp(
  r"\b(?:street|str?|road|rd|avenue|ave|drive|lane|suite|box|floor|usa|u\.s|uk|eu|new york|n\.?[yj]|london|dublin|chicago|paris|germany|canada|quebec|france|spain|italy|malta|ireland|bulgaria|england|kingdom|zealand|australia|m[eé]xico"
  r"|limited|gmbh|s\.?a|works|group|laborator\w*|beauty|cosmetics|consult\w*|licen[cs]\w*|phone|tel|dist\w*|tested|consumer|skin|hair)\b"
  r"|(?<!c\.?[il1]\.? ?)\b\d{4,5}\b(?!\))",
  caseSensitive: false,
);

/// The part of [text] before anything that is not an ingredient list.
String _untilOtherText(String text) =>
    text.substring(0, _otherText.firstMatch(text)?.start);

// Cameras often see a comma as a full stop.
final _comma = RegExp(r'[,;•·∙●]|\.(?=\s+[A-Z])');

/// Whether the text is mostly short names between separators.
bool _isList(String text) {
  final names = _names(text);
  final words = RegExp(r'\S+').allMatches(text).length;
  return names > 2 &&
      _letters(text) / names < 45 &&
      _prose.allMatches(text).length < words * .1;
}

int _names(String text) =>
    text.split(_comma).where((name) => name.trim().isNotEmpty).length;

int _letters(String text) =>
    RegExp(r'\p{L}', unicode: true).allMatches(text).length;

final _amount = RegExp(
  r"(\p{L}[^%:;\n]*?)[\s.,(]*\d+(?:[.,]\d+)?\s*%",
  unicode: true,
);

/// The names in the table of active ingredients that US medicines carry, as in
/// "Zinc oxide 10% ... Sunscreen".
String _activeIngredients(String text) {
  final end = RegExp(
    r'\b(?:uses?|warnings?|directions?)\b',
    caseSensitive: false,
  ).firstMatch(text)?.start;
  final table = text
      .substring(0, end)
      .replaceAll(
        RegExp(r'\b(?:purposes?|sunscreen)\b', caseSensitive: false),
        '\n',
      );
  return _amount
      .allMatches(table)
      .map((match) => match.group(1)!.trim())
      .join(', ');
}

String _tidy(String list) =>
    list.replaceAll(RegExp(r'^[\s:;.,•\-–|)\]]+|[\s,;•\-–|(\[]+$'), '').trim();

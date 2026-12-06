/// Search-word highlighting that ignores Arabic diacritics and letter variants,
/// and also marks a small built-in glossary of equivalent words in other
/// languages (names and key terms). Words outside the glossary are only
/// matched in the language they were typed in.
const _marks = r'[\u0640\u064B-\u065F\u0670\u06D6-\u06ED\u0591-\u05C7\u0300-\u036F]*';

String _normAr(String s) {
  var t = s
      .replaceAll(RegExp(r'[\u0640\u064B-\u065F\u0670\u06D6-\u06ED]'), '')
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .toLowerCase()
      .trim();
  return t;
}

String _stem(String s) {
  var t = _normAr(s);
  if (t.startsWith('وال')) t = t.substring(3);
  if (t.startsWith('ال') && t.length > 3) t = t.substring(2);
  return t;
}

/// Each group: the first item is the Arabic stem, the rest are equivalents.
const List<List<String>> _glossary = [
  ['مسيح', 'Christ', 'Messiah', 'Christus', 'Messie', 'Cristo', 'Mesías', 'Messias', 'משיח', 'Χριστός', 'Χριστὸς', 'Μεσσίας'],
  ['يسوع', 'Jesus', 'Jésus', 'Jesús', 'Iesus', 'Jesu', 'Iesu', 'ישוע', 'Ἰησοῦς', 'Ιησους'],
  ['الله', 'God', 'Dieu', 'Dios', 'Gott', 'Deus', 'אלוהים', 'θεός', 'Θεός'],
  ['رب', 'Lord', 'Seigneur', 'Señor', 'Herr', 'Dominus', 'Κύριος', 'יהוה'],
  ['روح القدس', 'Holy Spirit', 'Holy Ghost', 'Saint-Esprit', 'Espíritu Santo', 'Heiliger Geist'],
  ['موسي', 'Moses', 'Moïse', 'Moisés', 'Mose', 'Moyses', 'משה', 'Μωϋσῆς'],
  ['ابراهيم', 'Abraham', 'אברהם', 'Ἀβραάμ'],
  ['داود', 'David', 'Davi', 'דוד', 'Δαυίδ'],
  ['مريم', 'Mary', 'Marie', 'María', 'Maria', 'מרים', 'Μαρία'],
  ['نوح', 'Noah', 'Noé', 'Noe', 'נח'],
  ['ادم', 'Adam', 'אדם', 'Ἀδάμ'],
  ['يوحنا', 'John', 'Jean', 'Juan', 'Johannes', 'Joannes'],
  ['بطرس', 'Peter', 'Pierre', 'Pedro', 'Petrus', 'Πέτρος'],
  ['بولس', 'Paul', 'Paulus', 'Pablo', 'Παῦλος'],
  ['اسرائيل', 'Israel', 'ישראל', 'Ἰσραήλ'],
  ['يوسف', 'Joseph', 'José', 'Josef', 'יוסף'],
  ['ايمان', 'faith', 'foi', 'Glaube', 'fides', 'πίστις'],
  ['خطيه', 'sin', 'péché', 'pecado', 'Sünde', 'peccatum'],
  ['صلاه', 'prayer', 'prière', 'oración', 'Gebet'],
];

String _arPattern(String s) {
  final b = StringBuffer();
  for (final r in _normAr(s).runes) {
    final c = String.fromCharCode(r);
    switch (c) {
      case 'ا': b.write('[ا\u0623\u0625\u0622\u0671]');
      case 'ي': b.write('[ي\u0649]');
      case 'ه': b.write('[ه\u0629]');
      case ' ': b.write(r'\s+');
      default: b.write(RegExp.escape(c));
    }
    b.write(_marks);
  }
  return b.toString();
}

bool _isArabic(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

/// A regex matching the searched word in any diacritic form, plus glossary
/// equivalents. Null when the query is too short to highlight.
RegExp? buildHighlightRegex(String query) {
  final q = query.trim();
  if (q.length < 2) return null;
  final parts = <String>[];
  final qs = _stem(q);
  final ql = q.toLowerCase();
  List<String>? group;
  for (final g in _glossary) {
    if (_stem(g[0]) == qs || g.skip(1).any((t) => t.toLowerCase() == ql)) { group = g; break; }
  }
  if (_isArabic(q)) {
    parts.add(_arPattern(q));
    if (qs != _normAr(q) && qs.length >= 2) parts.add(_arPattern(qs));
  } else {
    parts.add('(?<![\\p{L}])${RegExp.escape(q)}');
  }
  if (group != null) {
    parts.add(_arPattern(group[0]));
    for (final t in group.skip(1)) {
      parts.add(_isArabic(t) ? _arPattern(t) : '(?<![\\p{L}])${RegExp.escape(t)}(?![\\p{L}])');
    }
  }
  return RegExp(parts.join('|'), caseSensitive: false, unicode: true);
}

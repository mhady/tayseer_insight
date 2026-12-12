/// Search by sura name or by a piece of an ayah, for the voice-search screen.
///
/// Pure Dart (no Flutter, no I/O) so it can be unit-tested. The speech
/// recogniser returns plain Arabic without diacritics and with its own spelling
/// choices (ة/ه, ى/ي, أ/ا), so everything is compared in a normalised form.
library;

import 'package:tayseer_insight/utils/aya_utils.dart';

/// One row of the result list: where the ayah is and a short piece of its text.
class AyaHit {
  const AyaHit({
    required this.sura,
    required this.suraName,
    required this.aya,
    required this.snippet,
  });

  final int sura;
  final String suraName;
  final int aya;
  final String snippet;

  @override
  String toString() => 'AyaHit($suraName $aya: $snippet)';
}

class SearchResult {
  const SearchResult({
    required this.query,
    required this.hits,
    this.suraName,
    this.truncated = false,
  });

  static const empty = SearchResult(query: '', hits: []);

  /// What was searched for, as shown to the user.
  final String query;
  final List<AyaHit> hits;

  /// Set when the query was a sura name: [hits] are the ayat of that sura.
  final String? suraName;

  /// More ayat matched than are listed in [hits].
  final bool truncated;

  bool get isEmpty => hits.isEmpty;
}

/// Removes diacritics, tatweel and punctuation and unifies letter variants.
String normalizeArabic(String input) {
  final b = StringBuffer();
  for (final r in normalizeDigits(input).runes) {
    // Harakat, superscript alef and Quranic annotation marks.
    if ((r >= 0x064B && r <= 0x065F) ||
        r == 0x0670 ||
        (r >= 0x06D6 && r <= 0x06ED) ||
        r == 0x0640) {
      continue;
    }
    switch (r) {
      case 0x0623: // أ
      case 0x0625: // إ
      case 0x0622: // آ
      case 0x0671: // ٱ
        b.write('ا');
      case 0x0649: // ى
        b.write('ي');
      case 0x0629: // ة
        b.write('ه');
      case 0x0624: // ؤ
        b.write('و');
      case 0x0626: // ئ
        b.write('ي');
      default:
        final ch = String.fromCharCode(r);
        // Keep Arabic letters, ASCII digits and spaces; everything else
        // (punctuation, Latin) becomes a space.
        final isArabic = r >= 0x0621 && r <= 0x064A;
        final isDigit = r >= 0x30 && r <= 0x39;
        b.write(isArabic || isDigit ? ch : ' ');
    }
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

class QuranSearch {
  /// [ayat] rows have `sura`, `ayah` (both strings) and `ayahtext`.
  /// [suras] rows have `sura_order` and `sura_name`; repeats are ignored.
  ///
  /// Matching always uses the plain text; [displayText] (sura, aya) may give the
  /// same ayah with full vowels, which is what the list then shows and the
  /// screen reader reads.
  QuranSearch({
    required List<Map> ayat,
    required List<Map> suras,
    this.maxHits = 60,
    String? Function(int sura, int aya)? displayText,
  }) {
    for (final s in suras) {
      final order = s['sura_order'];
      if (order is! int || _names.containsKey(order)) continue;
      _names[order] = '${s['sura_name']}';
    }
    for (final a in ayat) {
      final sura = int.tryParse('${a['sura']}');
      final aya = int.tryParse('${a['ayah']}');
      final text = '${a['ayahtext'] ?? ''}';
      if (sura == null || aya == null || text.isEmpty) continue;
      final norm = normalizeArabic(text);
      _rows.add(_Row(sura, aya, displayText?.call(sura, aya) ?? text, text, norm));
    }
    _rows.sort((x, y) =>
        x.sura != y.sura ? x.sura.compareTo(y.sura) : x.aya.compareTo(y.aya));
  }

  final int maxHits;
  final Map<int, String> _names = {};
  final List<_Row> _rows = [];

  int get ayahCount => _rows.length;

  String suraName(int sura) => _names[sura] ?? 'سورة $sura';

  /// Ayat of one sura, in order.
  List<AyaHit> ayatOfSura(int sura) =>
      [for (final r in _rows) if (r.sura == sura) _hit(r, null)];

  SearchResult search(String raw) {
    var q = normalizeArabic(raw);
    if (q.isEmpty) return SearchResult.empty;

    // "سورة البقرة آية 255" / "البقرة 255": pick out a trailing ayah number.
    int? wantedAya;
    final numberAtEnd = RegExp(r'^(.*?)\s*(?:(?:ايه|اية|رقم)\s*)?(\d{1,3})$')
        .firstMatch(q);
    if (numberAtEnd != null && numberAtEnd.group(1)!.isNotEmpty) {
      wantedAya = int.tryParse(numberAtEnd.group(2)!);
      q = numberAtEnd.group(1)!.trim();
    }
    final hadSuraWord = q.startsWith('سوره ');
    final name = hadSuraWord ? q.substring(5).trim() : q;

    final sura = _findSura(name);
    if (sura != null && (wantedAya != null || hadSuraWord || _isWholeName(name, sura))) {
      final all = ayatOfSura(sura);
      if (wantedAya != null) {
        final one = all.where((h) => h.aya == wantedAya).toList();
        return SearchResult(
          query: raw.trim(),
          suraName: suraName(sura),
          hits: one,
        );
      }
      return SearchResult(query: raw.trim(), suraName: suraName(sura), hits: all);
    }

    final byText = _searchText(q, raw.trim());
    if (!byText.isEmpty || sura == null) return byText;
    // Nothing in the text, but part of a sura name was said ("عمران").
    return SearchResult(
      query: raw.trim(),
      suraName: suraName(sura),
      hits: ayatOfSura(sura),
    );
  }

  // ---------------------------------------------------------------- suras

  static String _bare(String s) =>
      s.startsWith('ال') && s.length > 3 ? s.substring(2) : s;

  bool _isWholeName(String name, int sura) {
    final n = normalizeArabic(suraName(sura));
    return n == name ||
        n.replaceAll(' ', '') == name.replaceAll(' ', '') ||
        _bare(n) == _bare(name);
  }

  /// The sura whose name equals [name] (with or without "ال"), or whose name
  /// has [name] as one of its words ("عمران" → آل عمران).
  int? _findSura(String name) {
    if (name.length < 3) return null;
    final bareQuery = _bare(name).replaceAll(' ', '');
    int? partial;
    for (final e in _names.entries) {
      final full = normalizeArabic(e.value);
      if (_bare(full).replaceAll(' ', '') == bareQuery ||
          full.replaceAll(' ', '') == name.replaceAll(' ', '')) {
        return e.key;
      }
      partial ??= full.split(' ').any((w) => w.length >= 3 && _bare(w) == bareQuery)
          ? e.key
          : null;
    }
    return partial;
  }

  // ----------------------------------------------------------------- text

  /// Only ayat that contain the spoken words one after the other, in the same
  /// order, are listed (a piece of an ayah). Ayat that merely share some of the
  /// words are not: they were the "lots of results nobody needed".
  ///
  /// Whole words in sequence come first. If there are none, the phrase may start
  /// or end inside a word (the recogniser drops or adds a letter such as the
  /// "و" of "والذين", or an attached pronoun), still as one unbroken sequence.
  SearchResult _searchText(String q, String shown) {
    if (q.isEmpty) return SearchResult.empty;

    final padded = ' $q ';
    var found = [for (final r in _rows) if (r.padded.contains(padded)) r];
    if (found.isEmpty) {
      found = [for (final r in _rows) if (r.norm.contains(q)) r];
    }

    final words = q.split(' ');
    return SearchResult(
      query: shown,
      hits: [for (final r in found.take(maxHits)) _hit(r, words)],
      truncated: found.length > maxHits,
    );
  }

  // -------------------------------------------------------------- snippet

  AyaHit _hit(_Row r, List<String>? words) => AyaHit(
        sura: r.sura,
        suraName: suraName(r.sura),
        aya: r.aya,
        snippet: _snippet(r.text, r.plain, words),
      );

  /// About ten words of the ayah, starting just before the first matched word.
  static String _snippet(String text, String plain, List<String>? words,
      {int span = 10}) {
    List<String> split(String s) =>
        s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final parts = split(text);
    if (parts.length <= span) return parts.join(' ');
    var first = 0;
    if (words != null) {
      // Find the matched word in the plain text when both have the same words.
      final plainParts = split(plain);
      final basis = plainParts.length == parts.length ? plainParts : parts;
      first = basis.indexWhere((p) {
        final n = normalizeArabic(p);
        return n.contains(words.first);
      });
      if (first < 0) first = 0;
    }
    final start = (first - 2).clamp(0, parts.length - span);
    final end = (start + span).clamp(0, parts.length);
    return '${start > 0 ? '… ' : ''}${parts.sublist(start, end).join(' ')}'
        '${end < parts.length ? ' …' : ''}';
  }
}

class _Row {
  _Row(this.sura, this.aya, this.text, this.plain, this.norm)
      : padded = ' $norm ';
  final int sura;
  final int aya;

  /// What is shown (voweled when available) and the plain original.
  final String text;
  final String plain;
  final String norm;

  /// [norm] with a space on both sides, to match whole words.
  final String padded;
}

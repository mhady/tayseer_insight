import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:tayseer_insight/services/quran_search.dart'
    show normalizeArabic;
import 'package:tayseer_insight/utils/log.dart';

/// The ayat and sura names with full vowels (tashkeel).
///
/// A screen reader pronounces plain Arabic by guessing the vowels, which it
/// often gets wrong; voweled text is read correctly. Built by
/// `tool/build_voweled_quran.py`.
///
/// Anything missing is `null`, so callers fall back to the plain text.
class VoweledQuran {
  VoweledQuran._(this._suras, this._ayat);

  /// For tests: a Quran made of the given sura names and ayat (`'1'` -> ayat).
  @visibleForTesting
  VoweledQuran.fromData(List<String> suras, Map<String, List<String>> ayat)
    : this._(suras, ayat);

  final List<String> _suras;
  final Map<String, List<String>> _ayat;

  static const String assetPath = 'assets/data/quran_voweled.json';

  static VoweledQuran? _memory;
  static final VoweledQuran empty = VoweledQuran._([], {});

  /// Never throws: if the asset cannot be read everything is `null`.
  static Future<VoweledQuran> load() async {
    final cached = _memory;
    if (cached != null) return cached;
    try {
      final data =
          jsonDecode(await rootBundle.loadString(assetPath))
              as Map<String, dynamic>;
      return _memory =
          VoweledQuran._(List<String>.from(data['suras'] as List), {
            for (final e in (data['ayat'] as Map<String, dynamic>).entries)
              e.key: List<String>.from(e.value as List),
          });
    } catch (e) {
      log('voweled quran: could not load: $e');
      return empty;
    }
  }

  String? suraName(int sura) =>
      sura >= 1 && sura <= _suras.length ? _suras[sura - 1] : null;

  String? ayaText(int sura, int aya) {
    final list = _ayat['$sura'];
    return list != null && aya >= 1 && aya <= list.length
        ? list[aya - 1]
        : null;
  }

  /// The number (1-114) of the sura written [plain] (any spelling the server
  /// files use: with or without hamza forms, ta marbuta / ha...), or `null`.
  int? suraOrderForPlain(String plain) {
    final wanted = normalizeArabic(plain);
    if (wanted.isEmpty) return null;
    if (_plainOrders.isEmpty) {
      for (var i = 0; i < _suras.length; i++) {
        _plainOrders.putIfAbsent(normalizeArabic(_suras[i]), () => i + 1);
      }
    }
    return _plainOrders[wanted];
  }

  /// The voweled name of the sura written [plain], or `null`.
  String? suraNameForPlain(String plain) {
    final order = suraOrderForPlain(plain);
    return order == null ? null : suraName(order);
  }

  final Map<String, int> _plainOrders = {};

  /// The first [words] words of an ayah, voweled (with [ellipsis], "..." is
  /// added when the ayah goes on). `null` when the ayah is unknown.
  String? ayaStart(int sura, int aya, {int words = 3, bool ellipsis = true}) {
    final text = ayaText(sura, aya);
    if (text == null) return null;
    final all = text.split(' ').where((w) => w.isNotEmpty).toList();
    if (all.length <= words) return all.join(' ');
    return '${all.take(words).join(' ')}${ellipsis ? '...' : ''}';
  }

  // ------------------------------------------------------- voweling a label

  /// Gives [plain] the vowels of the Quran text it quotes.
  ///
  /// The recordings lists the server serves label each recording with the
  /// first words of its ayah, written without vowels ("الم(1)ذلك الكتاب لا ريب
  /// فيه هدى..."). A screen reader guesses the vowels of such a text, so the
  /// label is put back into the Quran: the same words with their vowels, and
  /// whatever is not a word (the "(1)" ayah mark, the "..." at the end) kept
  /// as it was.
  ///
  /// [sura] / [aya] are a hint on where the quote is (from the recording's
  /// file name, `S002A004...`). Returns `null` when the text is not a quote
  /// that can be found, so callers keep [plain].
  String? voweledLabel(String plain, {int? sura, int? aya}) {
    final label = _Label.parse(plain);
    if (label == null || _ayat.isEmpty) return null;

    if (sura != null && _ayat['$sura'] != null) {
      final last = _ayat['$sura']!.length;
      if (aya != null && aya >= 1 && aya <= last) {
        // Anywhere inside the hinted ayah, then the ones that follow it (the
        // file name may say the ayah the recording starts at, the label the
        // first words said after the basmala).
        final inside = _tryAya(label, sura, aya, anyWord: true);
        if (inside != null) return inside;
        for (var a = aya + 1; a <= last && a <= aya + 2; a++) {
          final found = _tryAya(label, sura, a);
          if (found != null) return found;
        }
      }
      // Only the sura is known: a title of one word is too little to call a
      // quote ("الأول").
      if (label.wordCount < 2) return null;
      for (var a = 1; a <= last; a++) {
        final found = _tryAya(label, sura, a);
        if (found != null) return found;
      }
      return null;
    }

    // No hint: search the whole Quran, but only trust a quote of three words
    // or more, spelled exactly like the Quran (no leniency about doubled
    // letters), so an ordinary title ("الجزء الأول") is never taken for an ayah.
    if (label.wordCount < 3) return null;
    final key = label.startKey;
    for (var s = 1; s <= _suras.length; s++) {
      final count = _ayat['$s']?.length ?? 0;
      for (var a = 1; a <= count; a++) {
        // Cheap test first: the first consonant has to agree.
        final here = _startKey(s, a);
        if (key.isNotEmpty && here.isNotEmpty && key != here) continue;
        final found = _tryAya(label, s, a, strict: true);
        if (found != null) return found;
      }
    }
    return null;
  }

  /// The first consonant of an ayah, `''` if its first words have none.
  String _startKey(int sura, int aya) {
    final skeleton = _wordsOf(sura, aya).take(3).map((w) => w.strict).join();
    return skeleton.isEmpty ? '' : skeleton[0];
  }

  String? _tryAya(
    _Label label,
    int sura,
    int aya, {
    bool anyWord = false,
    bool strict = false,
  }) {
    final words = _wordsOf(sura, aya);
    for (var start = 0; start < (anyWord ? words.length : 1); start++) {
      final found = label.alignAt(
        sura,
        aya,
        start,
        _wordsOf,
        _ayat['$sura']!.length,
        strict: strict,
      );
      if (found != null) return found;
    }
    return null;
  }

  final Map<String, List<_Word>> _wordCache = {};

  List<_Word> _wordsOf(int sura, int aya) =>
      _wordCache.putIfAbsent('$sura:$aya', () {
        final text = ayaText(sura, aya) ?? '';
        return [
          for (final w in text.split(' '))
            if (w.isNotEmpty) _Word(w, _skeleton(w, collapse: false)),
        ];
      });

  /// The recording's place from its file name (`S002A004I.mp3` -> sura 2, aya
  /// 4; `S001-...mp3` -> sura 1, no aya), or `null`.
  static ({int sura, int? aya})? locationOfFile(String file) {
    final m = RegExp(r'S(\d{3})(?:A(\d{3}))?').firstMatch(file);
    if (m == null) return null;
    final sura = int.parse(m.group(1)!);
    if (sura < 1 || sura > 114) return null;
    final aya = m.group(2) == null ? null : int.parse(m.group(2)!);
    return (sura: sura, aya: aya == 0 ? null : aya);
  }

  /// A server item (`text` + `file`) as it should be shown and read: the text
  /// with vowels when it quotes the Quran, else as it is.
  String itemLabel(Map item) {
    final plain = '${item['text'] ?? ''}';
    final place = locationOfFile('${item['file'] ?? ''}');
    return voweledLabel(plain, sura: place?.sura, aya: place?.aya) ??
        voweledSuraMentions(plain) ??
        plain;
  }

  /// [plain] with the sura names that follow the word "سورة" voweled ("أول
  /// سورة الأنبياء"), or `null` if it names none.
  String? voweledSuraMentions(String plain) {
    final words = plain.split(' ');
    final out = <String>[];
    var changed = false;
    for (var i = 0; i < words.length; i++) {
      out.add(words[i]);
      if (normalizeArabic(words[i]) != 'سوره') continue;
      // Longest first: "آل عمران" is two words, "المؤمنون" one.
      for (var n = 3; n >= 1; n--) {
        if (i + 1 + n > words.length) continue;
        final name = suraNameForPlain(words.sublist(i + 1, i + 1 + n).join(' '));
        if (name != null) {
          out.add(name);
          i += n;
          changed = true;
          break;
        }
      }
    }
    return changed ? out.join(' ') : null;
  }

  /// For tests: forget the in-memory copy.
  static void resetForTest() => _memory = null;
}

/// A word of the voweled Quran with its consonant skeleton (`strict`: as it
/// is; `loose`: doubled letters counted once).
class _Word {
  _Word(this.text, this.strict) : loose = _collapse(strict);
  final String text;
  final String strict;
  final String loose;

  String skeleton(bool strictMode) => strictMode ? strict : loose;
}

/// What two spellings of the same word share: its consonants. The vowels, the
/// Quranic marks and the letters the Uthmani and the ordinary spelling write
/// differently (alef, waw, ya, hamza seats, ta marbuta / ha) are left out, so
/// "الْكِتَٰبُ" and "الكتاب", or "يَٰٓأَيُّهَا" and "يا أيها", compare equal.
String _skeleton(String word, {bool collapse = true}) {
  final b = StringBuffer();
  for (final r in word.runes) {
    final mark =
        (r >= 0x064B && r <= 0x065F) ||
        r == 0x0670 ||
        (r >= 0x06D6 && r <= 0x06ED) ||
        r == 0x0640;
    if (mark) continue;
    switch (r) {
      case 0x0621: // ء
      case 0x0622: // آ
      case 0x0623: // أ
      case 0x0624: // ؤ
      case 0x0625: // إ
      case 0x0626: // ئ
      case 0x0627: // ا
      case 0x0629: // ة
      case 0x0647: // ه
      case 0x0648: // و
      case 0x0649: // ى
      case 0x064A: // ي
      case 0x0671: // ٱ
        continue;
      default:
        if (r >= 0x0621 && r <= 0x064A) b.writeCharCode(r);
    }
  }
  return collapse ? _collapse(b.toString()) : b.toString();
}

/// The Uthmani spelling writes a sun letter once, with a shadda ("الَّيْلِ"),
/// the ordinary one twice ("الليل"): doubled letters count as one.
String _collapse(String letters) {
  final collapsed = StringBuffer();
  for (var k = 0; k < letters.length; k++) {
    if (k == 0 || letters[k] != letters[k - 1]) collapsed.write(letters[k]);
  }
  return collapsed.toString();
}

/// The words of the Quran from a starting point on, read lazily: following
/// ayat of the sura are fetched only when a label is long enough to need them.
class _Stream {
  _Stream(this._wordsOf, this._sura, int aya, int start, this._lastAya)
    : _nextAya = aya + 1 {
    _buf.addAll(_wordsOf(_sura, aya).skip(start));
  }

  final List<_Word> Function(int sura, int aya) _wordsOf;
  final int _sura;
  final int _lastAya;
  int _nextAya;
  final List<_Word> _buf = [];

  _Word? at(int i) {
    while (_buf.length <= i) {
      if (_nextAya > _lastAya) return null;
      _buf.addAll(_wordsOf(_sura, _nextAya++));
    }
    return _buf[i];
  }
}

/// A label split into words (grouped into runs: words separated by spaces
/// only) and the text between the runs.
class _Label {
  _Label._(this.pieces, this.wordCount);

  /// Alternating: literal text (kept as is) and runs of words.
  final List<Object> pieces;
  final int wordCount;

  /// The first consonant of the first words, `''` if they have none.
  String get startKey {
    final first = pieces.firstWhere((p) => p is List<String>) as List<String>;
    final skeleton = first.take(3).map(_skeleton).join();
    return skeleton.isEmpty ? '' : skeleton[0];
  }

  static final _wordRe = RegExp('[ء-ٰٟٱ]+');

  static _Label? parse(String text) {
    final pieces = <Object>[];
    var wordCount = 0;
    var last = 0;
    var run = <String>[];

    for (final m in _wordRe.allMatches(text)) {
      final between = text.substring(last, m.start);
      if (run.isNotEmpty && between.trim().isNotEmpty) {
        pieces.add(run);
        run = <String>[];
      }
      if (run.isEmpty && between.isNotEmpty) pieces.add(between);
      run.add(m.group(0)!);
      wordCount++;
      last = m.end;
    }
    if (run.isNotEmpty) pieces.add(run);
    final tail = text.substring(last);
    if (tail.isNotEmpty) pieces.add(tail);
    if (wordCount == 0) return null;
    return _Label._(pieces, wordCount);
  }

  /// Aligns every run to the words of the Quran from word [start] of
  /// [sura]:[aya] on (going on into the following ayat). Returns the label
  /// rebuilt with the voweled words, or `null` if it does not match.
  String? alignAt(
    int sura,
    int aya,
    int start,
    List<_Word> Function(int sura, int aya) wordsOf,
    int lastAya, {
    required bool strict,
  }) {
    final stream = _Stream(wordsOf, sura, aya, start, lastAya);
    var at = 0;
    final out = StringBuffer();
    for (final piece in pieces) {
      if (piece is String) {
        out.write(piece);
        continue;
      }
      final run = [
        for (final w in piece as List<String>) _skeleton(w, collapse: !strict),
      ];
      final found = _match(run, 0, stream, at, strict);
      if (found == null) return null;
      at = found.end;
      out.write(found.words.map((w) => w.text).join(' '));
    }
    return out.toString();
  }

  /// Matches the plain words [plain] (their skeletons) from index [p] with the
  /// Quran words of [s] from [v]. A voweled word may be two plain words
  /// ("يَٰٓأَيُّهَا" = "يا أيها") and the other way round; the first way that
  /// matches to the end wins.
  static ({int end, List<_Word> words})? _match(
    List<String> plain,
    int p,
    _Stream s,
    int v,
    bool strict,
  ) {
    if (p == plain.length) return (end: v, words: const []);
    final w = s.at(v);
    if (w == null) return null;

    // One voweled word for one, two or three plain words.
    var joined = '';
    for (var k = 1; k <= 3 && p + k <= plain.length; k++) {
      joined += plain[p + k - 1];
      if (joined == w.skeleton(strict)) {
        final rest = _match(plain, p + k, s, v + 1, strict);
        if (rest != null) return (end: rest.end, words: [w, ...rest.words]);
      }
    }
    // Two or three voweled words for one plain word.
    var acc = w.skeleton(strict);
    final group = [w];
    for (var j = 2; j <= 3; j++) {
      final x = s.at(v + j - 1);
      if (x == null) break;
      acc += x.skeleton(strict);
      group.add(x);
      if (acc == plain[p]) {
        final rest = _match(plain, p + 1, s, v + j, strict);
        if (rest != null) {
          return (end: rest.end, words: [...group, ...rest.words]);
        }
      }
    }
    return null;
  }
}

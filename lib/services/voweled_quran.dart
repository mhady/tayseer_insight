import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:tayseer_insight/utils/log.dart';

/// The ayat and sura names with full vowels (tashkeel).
///
/// A screen reader pronounces plain Arabic by guessing the vowels, which it
/// often gets wrong; voweled text is read correctly. Built by
/// `tool/build_voweled_quran.py`.
///
/// Anything missing is `null`, so callers fall back to the plain text.
class VoweledQuran {
  const VoweledQuran._(this._suras, this._ayat);

  final List<String> _suras;
  final Map<String, List<String>> _ayat;

  static const String assetPath = 'assets/data/quran_voweled.json';

  static VoweledQuran? _memory;
  static const VoweledQuran empty = VoweledQuran._([], {});

  /// Never throws: if the asset cannot be read everything is `null`.
  static Future<VoweledQuran> load() async {
    final cached = _memory;
    if (cached != null) return cached;
    try {
      final data =
          jsonDecode(await rootBundle.loadString(assetPath)) as Map<String, dynamic>;
      return _memory = VoweledQuran._(
        List<String>.from(data['suras'] as List),
        {
          for (final e in (data['ayat'] as Map<String, dynamic>).entries)
            e.key: List<String>.from(e.value as List),
        },
      );
    } catch (e) {
      log('voweled quran: could not load: $e');
      return empty;
    }
  }

  String? suraName(int sura) =>
      sura >= 1 && sura <= _suras.length ? _suras[sura - 1] : null;

  String? ayaText(int sura, int aya) {
    final list = _ayat['$sura'];
    return list != null && aya >= 1 && aya <= list.length ? list[aya - 1] : null;
  }

  /// For tests.
  static void resetForTest() => _memory = null;
}

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/services/remote_json.dart';
import 'package:tayseer_insight/utils/log.dart';

/// One "taqdema" (the introduction recorded for an ayah), in its short
/// (الصغرى) and/or long (الكبرى) form.
class Taqdema {
  const Taqdema({
    required this.sura,
    required this.aya,
    required this.file,
    required this.type,
    required this.suraName,
    required this.text,
  });

  final int sura;
  final int aya;

  /// The MP3 name, the same on both servers.
  final String file;

  /// `S` (short only), `K` (long only) or `B` (both).
  final String type;

  /// Plain text from the list, used when the voweled Quran cannot be read.
  final String suraName;
  final String text;

  bool get hasSoghra => type != 'K';
  bool get hasKobra => type != 'S';

  String get soghraUrl => 'https://addons.quraat.info/$file';
  String get kobraUrl => 'https://addonk.quraat.info/$file';

  static final RegExp _file = RegExp(r'^[A-Za-z0-9_-]+\.mp3$');

  /// `null` for an entry that cannot be shown or played.
  static Taqdema? tryParse(Object? entry) {
    if (entry is! Map) return null;
    final sura = int.tryParse('${entry['sura_order']}');
    final aya = int.tryParse('${entry['aya_number']}');
    final file = '${entry['mp3']}'.trim();
    final type = '${entry['type']}'.trim().toUpperCase();
    if (sura == null || sura < 1 || sura > 114 || aya == null || aya < 1) return null;
    if (!_file.hasMatch(file) || !const ['S', 'K', 'B'].contains(type)) return null;
    if ('${entry['active']}' == '0') return null;
    return Taqdema(
      sura: sura,
      aya: aya,
      file: file,
      type: type,
      suraName: '${entry['sura_name'] ?? ''}'.trim(),
      text: '${entry['ayahtext'] ?? ''}'.trim(),
    );
  }
}

/// The list of taqdemat (`intro.json`).
///
/// Works like the tashabohat list: the app ships a copy, [refresh] (called at
/// every start) downloads the server's file when it changed, and [items] uses
/// the newest copy we have.
class TaqdematStore {
  TaqdematStore._();

  static const String url = 'https://quraat.info/sound/common_files/intro.json';
  static const String assetPath = 'assets/data/taqdemat.json';

  static const String _kCache = 'taqdemat_json';
  static const String _kModified = 'taqdemat_last_modified';

  static List<Taqdema>? _memory;

  /// Throws only if not even the bundled copy can be read.
  static Future<List<Taqdema>> items() async {
    final memory = _memory;
    if (memory != null) return memory;
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_kCache);
    if (stored != null) {
      final list = _parse(stored);
      if (list.isNotEmpty) return _memory = list;
      // Forget the bad copy AND its date, or the server keeps answering 304.
      log('taqdemat: stored copy unreadable, discarding');
      await prefs.remove(_kCache);
      await prefs.remove(_kModified);
    }
    final bundled = _parse(await rootBundle.loadString(assetPath));
    if (bundled.isEmpty) throw StateError('bundled $assetPath has no taqdemat');
    return _memory ??= bundled;
  }

  /// Downloads the server's list when it changed. Returns true when the stored
  /// list was replaced. Never throws.
  static Future<bool> refresh({http.Client? client}) async {
    final c = client ?? httpClientFactory();
    try {
      final prefs = await SharedPreferences.getInstance();
      final modified = prefs.getString(_kModified);
      final response = await c.get(Uri.parse(url), headers: {
        if (modified != null) 'If-Modified-Since': modified,
      }).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return false;

      final text = utf8.decode(response.bodyBytes);
      final list = _parse(text);
      if (list.isEmpty) {
        log('taqdemat: server file rejected');
        return false;
      }
      final changed = text != prefs.getString(_kCache);
      if (changed) await prefs.setString(_kCache, text);
      final date = response.headers['last-modified'];
      if (date != null) await prefs.setString(_kModified, date);
      _memory = list;
      return changed;
    } catch (e) {
      log('taqdemat: refresh failed: $e');
      return false;
    } finally {
      if (client == null) c.close();
    }
  }

  /// Accepts plain JSON and the server's `intro_index=[...]` form. Entries that
  /// cannot be used are skipped; anything else unreadable gives an empty list.
  static List<Taqdema> _parse(String text) {
    try {
      final start = text.indexOf('[');
      final end = text.lastIndexOf(']');
      if (start < 0 || end < start) return const [];
      final decoded = jsonDecode(text.substring(start, end + 1));
      if (decoded is! List) return const [];
      return [
        for (final e in decoded)
          if (Taqdema.tryParse(e) case final item?) item,
      ];
    } on FormatException catch (e) {
      log('taqdemat: bad list: $e');
      return const [];
    }
  }

  /// For tests: forget the in-memory copy.
  static void resetForTest() => _memory = null;
}

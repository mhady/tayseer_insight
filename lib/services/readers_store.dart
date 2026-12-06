import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/services/remote_json.dart';
import 'package:tayseer_insight/utils/log.dart';

/// The list of readers (`switch_n.json`).
///
/// The app ships a copy as an asset, but the server's list changes (readers are
/// added / retired), so on every start [refresh] downloads the server file and,
/// when it differs, keeps it in local storage. [load] always returns the newest
/// copy we have: the downloaded one, or the bundled asset when nothing has been
/// downloaded yet (first run, offline).
class ReadersStore {
  ReadersStore._();

  static const String url = 'https://sound.quraat.info/common_files/switch_n.json';
  static const String assetPath = 'assets/data/switch_n.json';

  /// The server file is `alkobra=[ ... ]`, which is not valid JSON.
  static const String serverPrefix = 'alkobra=';

  static const String _kCache = 'readers_json';

  static List<Map>? _memory;

  /// Readers for the screens. Never throws.
  static Future<List<Map>> load() async {
    final cached = _memory;
    if (cached != null) return cached;
    return _memory = await _readStored() ?? await _readAsset();
  }

  /// Downloads the server list and stores it if it changed.
  ///
  /// Returns true when the stored list was replaced. Never throws: offline, a
  /// bad response, or a list that fails [isValid] simply keeps what we have.
  static Future<bool> refresh({http.Client? client}) async {
    try {
      final remote = await fetchJsonList(url, stripPrefix: serverPrefix, client: client);
      if (!isValid(remote)) {
        log('readers: server list rejected (${remote.length} entries)');
        return false;
      }
      final current = await load();
      final encoded = jsonEncode(remote);
      if (encoded == jsonEncode(current)) return false;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kCache, encoded);
      _memory = remote;
      log('readers: updated from server (${remote.length} readers)');
      return true;
    } catch (e) {
      log('readers: refresh failed: $e');
      return false;
    }
  }

  /// A downloaded list replaces the one we trust only if every reader has what
  /// the player needs, so a half-written or wrong file cannot break playback.
  static bool isValid(List<Map> readers) =>
      readers.isNotEmpty &&
      readers.every((r) =>
          '${r['folder'] ?? ''}'.isNotEmpty && '${r['shikh'] ?? ''}'.isNotEmpty);

  static Future<List<Map>?> _readStored() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(_kCache);
      if (text == null) return null;
      final list = List<Map>.from(jsonDecode(text) as List);
      return isValid(list) ? list : null;
    } catch (e) {
      log('readers: stored copy unreadable: $e');
      return null;
    }
  }

  static Future<List<Map>> _readAsset() async =>
      List<Map>.from(jsonDecode(await rootBundle.loadString(assetPath)) as List);

  /// For tests: forget the in-memory copy.
  static void resetForTest() => _memory = null;
}

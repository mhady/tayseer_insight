import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/services/remote_json.dart';
import 'package:tayseer_insight/utils/log.dart';

/// A reference to one ayah (`S007A059` in the JSON files).
class AyaRef {
  const AyaRef(this.sura, this.aya);

  final int sura;
  final int aya;

  // Group ids on the server may end in `_` (`S007A059_`) when an ayah starts a
  // second group; the suffix only keeps the ids unique.
  static final RegExp _pattern = RegExp(r'^S(\d{1,3})A(\d{1,3})_*$');

  /// `null` for anything that is not a well-formed id.
  static AyaRef? tryParse(Object? id) {
    if (id is! String) return null;
    final match = _pattern.firstMatch(id.trim());
    if (match == null) return null;
    final sura = int.parse(match.group(1)!);
    final aya = int.parse(match.group(2)!);
    if (sura < 1 || sura > 114 || aya < 1) return null;
    return AyaRef(sura, aya);
  }

  int get _key => sura * 1000 + aya;

  @override
  bool operator ==(Object other) =>
      other is AyaRef && other.sura == sura && other.aya == aya;

  @override
  int get hashCode => _key;

  @override
  String toString() => 'AyaRef($sura:$aya)';
}

/// One set of ayat that share the same wording (a "tashaboh").
class TashabohGroup {
  const TashabohGroup({
    required this.id,
    required this.text,
    required this.hint,
    required this.members,
  });

  final String id;

  /// The shared wording, e.g. `مالكم من إله غيره`.
  final String text;

  /// How the ayat differ from each other, e.g. `بالأعراف في 4 قصص ...`.
  final String hint;

  /// Every ayah of the group, in the order of the file (the ayah being
  /// read is one of them).
  final List<AyaRef> members;
}

/// Look-up of the tashabohat groups by ayah.
class TashabohIndex {
  TashabohIndex._(this.groups) {
    for (final group in groups) {
      for (final member in group.members) {
        (_byAya[member._key] ??= []).add(group);
      }
    }
  }

  static final TashabohIndex empty = TashabohIndex._(const []);

  /// Reads the server / bundled list. Malformed entries are skipped (and
  /// logged) rather than failing the whole file; a group needs at least two
  /// ayat, otherwise there is nothing to compare.
  factory TashabohIndex.parse(List<dynamic> raw) {
    final groups = <TashabohGroup>[];
    for (final entry in raw) {
      final group = entry is Map ? _parseGroup(entry) : null;
      if (group == null) {
        log('tashaboh: skipping malformed entry: $entry');
      } else {
        groups.add(group);
      }
    }
    return TashabohIndex._(List.unmodifiable(groups));
  }

  static TashabohGroup? _parseGroup(Map entry) {
    final id = entry['tashaboh_id'];
    final list = entry['tshabohat'];
    if (id is! String || id.trim().isEmpty || list is! List) return null;
    final members = <AyaRef>[];
    for (final item in list) {
      final ref = AyaRef.tryParse(item);
      if (ref != null && !members.contains(ref)) members.add(ref);
    }
    if (members.length < 2) return null;
    return TashabohGroup(
      id: id.trim(),
      text: '${entry['text'] ?? ''}'.trim(),
      hint: '${entry['hint'] ?? ''}'.trim(),
      members: List.unmodifiable(members),
    );
  }

  final List<TashabohGroup> groups;
  final Map<int, List<TashabohGroup>> _byAya = {};

  bool get isEmpty => groups.isEmpty;

  /// The groups [sura]:[aya] belongs to (an ayah can be in up to three).
  List<TashabohGroup> groupsFor(int sura, int aya) =>
      _byAya[AyaRef(sura, aya)._key] ?? const [];

  /// How many distinct ayat the groups of [sura]:[aya] cover, the ayah itself
  /// included. This is the number shown on the "المتشابهات" button.
  int countFor(int sura, int aya) => {
        for (final group in groupsFor(sura, aya)) ...group.members,
      }.length;
}

/// The tashabohat list (`tashaboh.json`).
///
/// The app ships a copy as an asset. On every start [refresh] asks the server
/// whether its file changed (using the `ETag` / `Last-Modified` it sent last
/// time, so an unchanged file costs a tiny `304`), and keeps a changed file in
/// local storage. [index] always uses the newest copy we have: the downloaded
/// one, or the bundled asset when nothing was downloaded yet. Offline, or
/// when the server sends something unusable, the current copy simply stays.
class TashabohStore {
  TashabohStore._();

  static const String url = 'https://sound.quraat.info/common_files/tashaboh.json';
  static const String assetPath = 'assets/data/tashaboh.json';

  static const String _kCache = 'tashaboh_json';
  static const String _kEtag = 'tashaboh_etag';
  static const String _kModified = 'tashaboh_last_modified';

  static _Snapshot? _memory;
  static Future<_Snapshot>? _loading;

  /// The index for the screens. Never throws: if even the bundled copy cannot
  /// be read the index is empty and the feature stays hidden.
  static Future<TashabohIndex> index() async {
    try {
      return (await _snapshot()).index;
    } catch (e) {
      log('tashaboh: could not load: $e');
      return TashabohIndex.empty;
    }
  }

  /// Checks the server and stores its file when it changed.
  ///
  /// Returns true when the stored list was replaced. Never throws.
  static Future<bool> refresh({http.Client? client}) async {
    final c = client ?? httpClientFactory();
    try {
      final current = await _snapshot();
      final prefs = await SharedPreferences.getInstance();

      // The validators describe the server file we saw last; the server answers
      // 304 when nothing changed since.
      final etag = prefs.getString(_kEtag);
      final modified = prefs.getString(_kModified);
      final response = await c.get(Uri.parse(url), headers: {
        if (etag != null && etag.isNotEmpty) 'If-None-Match': etag,
        if (modified != null && modified.isNotEmpty) 'If-Modified-Since': modified,
      }).timeout(const Duration(seconds: 20));

      if (response.statusCode == 304) return false;
      if (response.statusCode != 200) {
        log('tashaboh: server answered ${response.statusCode}');
        return false;
      }

      final remote = _parse(utf8.decode(response.bodyBytes));
      if (remote == null || TashabohIndex.parse(remote).isEmpty) {
        log('tashaboh: server file rejected');
        return false;
      }

      final changed = jsonEncode(remote) != jsonEncode(current.raw);
      // Body first, validators second: validators must never claim we hold a
      // version that failed to be saved.
      if (changed) await prefs.setString(_kCache, jsonEncode(remote));
      await _saveValidator(prefs, _kEtag, response.headers['etag']);
      await _saveValidator(prefs, _kModified, response.headers['last-modified']);
      if (!changed) return false;

      _memory = _Snapshot(remote);
      log('tashaboh: updated from server (${_memory!.index.groups.length} groups)');
      return true;
    } catch (e) {
      log('tashaboh: refresh failed: $e');
      return false;
    } finally {
      if (client == null) c.close();
    }
  }

  static Future<_Snapshot> _snapshot() {
    final memory = _memory;
    if (memory != null) return Future.value(memory);
    // One read at a time, so a refresh and a screen opening together cannot
    // overwrite each other's result.
    return _loading ??= _read().then((snapshot) {
      _loading = null;
      return _memory ??= snapshot;
    }, onError: (Object e) {
      _loading = null;
      throw e;
    });
  }

  static Future<_Snapshot> _read() async =>
      await _readStored() ?? _Snapshot(await _readAsset());

  static Future<_Snapshot?> _readStored() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final text = prefs.getString(_kCache);
      if (text == null) return null;
      final list = _parse(text);
      if (list == null || TashabohIndex.parse(list).isEmpty) {
        throw const FormatException('stored copy is not a tashabohat list');
      }
      return _Snapshot(list);
    } catch (e) {
      // Forget the bad copy AND its validators, otherwise the server would
      // keep answering 304 and we would never fetch a good one.
      log('tashaboh: stored copy unreadable, discarding: $e');
      await prefs.remove(_kCache);
      await prefs.remove(_kEtag);
      await prefs.remove(_kModified);
      return null;
    }
  }

  static Future<List<Map>> _readAsset() async {
    final list = _parse(await rootBundle.loadString(assetPath));
    if (list == null) throw StateError('bundled $assetPath is not a JSON list');
    return list;
  }

  static List<Map>? _parse(String text) {
    if (text.startsWith('﻿')) text = text.substring(1);
    final decoded = jsonDecode(text);
    if (decoded is! List) return null;
    return [for (final e in decoded) if (e is Map) e];
  }

  static Future<void> _saveValidator(
      SharedPreferences prefs, String key, String? value) async {
    if (value == null || value.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
  }

  /// For tests: forget the in-memory copy.
  static void resetForTest() {
    _memory = null;
    _loading = null;
  }
}

class _Snapshot {
  _Snapshot(this.raw) : index = TashabohIndex.parse(raw);

  final List<Map> raw;
  final TashabohIndex index;
}

import 'dart:io';

import 'package:external_path/external_path.dart';
import 'package:flutter/foundation.dart';
import 'package:tayseer_insight/utils/aya_utils.dart';
import 'package:tayseer_insight/utils/log.dart';

/// Where downloaded recitations live: `<storage root>/Tayseer/Sound/<reader>/...`.
///
/// One place for both the player (does a downloaded ayah exist?) and the reader
/// picker (is this reader downloaded?). Before, they looked in different
/// folders, and the picker crashed when external storage was unavailable.
class LocalAudio {
  LocalAudio._();

  /// Overridable in tests.
  @visibleForTesting
  static Future<List<String>> Function() rootsProvider = _defaultRoots;

  static Future<List<String>> _defaultRoots() async {
    if (defaultTargetPlatform != TargetPlatform.android) return const [];
    try {
      return await ExternalPath.getExternalStorageDirectories() ?? const [];
    } catch (e) {
      log('external storage unavailable: $e');
      return const [];
    }
  }

  static Future<List<String>> roots() => rootsProvider();

  static String ayaPath(String root, String reader, int sora, int aya) {
    final s = pad3(sora);
    final a = pad3(aya);
    return '$root/Tayseer/Sound/$reader/S$s/S${s}A$a.mp3';
  }

  /// Path of the downloaded file for this ayah, or `null` if there is none.
  static Future<String?> findAya(String reader, int sora, int aya) async {
    for (final root in await roots()) {
      final path = ayaPath(root, reader, sora, aya);
      try {
        if (await File(path).exists()) return path;
      } catch (e) {
        log('cannot check $path: $e');
      }
    }
    return null;
  }

  /// Whether any recitation of [reader] has been downloaded.
  static Future<bool> hasReader(String reader) async {
    for (final root in await roots()) {
      try {
        if (await Directory('$root/Tayseer/Sound/$reader').exists()) return true;
      } catch (e) {
        log('cannot check reader folder: $e');
      }
    }
    return false;
  }
}

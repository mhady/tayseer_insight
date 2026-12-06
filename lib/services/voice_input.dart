import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart' show PlatformException;
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:tayseer_insight/utils/log.dart';

/// Why voice input could not start or stopped, in words safe to speak.
enum VoiceProblem {
  /// Microphone / speech permission refused, or no recogniser on the device.
  unavailable,

  /// Nothing was heard.
  noSpeech,

  /// Speech was heard but could not be turned into words.
  noMatch,

  /// The phone has no Arabic speech recogniser (or it is not downloaded).
  noArabic,

  /// Microphone permission was refused; asking again will show the dialog.
  permissionDenied,

  /// Microphone permission was refused for good ("don't ask again"): only the
  /// app's settings page can allow it.
  permissionBlocked,

  /// The phone has no speech-recognition service at all (no Google speech
  /// services installed or enabled, as on some Huawei or stripped-down phones).
  noRecognizer,

  /// The recogniser needs the internet and there is none (or it is too slow).
  network,

  /// The recogniser is busy with another request.
  busy,

  /// The microphone itself could not be used (another app is recording).
  audio,

  /// Anything else.
  other,
}

/// Minimal speech-to-text surface used by the voice search screen.
///
/// An interface so tests can drive the screen without a microphone.
abstract class VoiceInput {
  /// Asks for permission and prepares the recogniser. `false` when voice input
  /// cannot be used on this device.
  Future<bool> initialize({
    required void Function(VoiceProblem problem) onProblem,
    required void Function(bool listening) onListening,
  });

  /// Starts listening. [onWords] gets the text so far; [isFinal] is true once
  /// the recogniser considers the sentence finished.
  Future<void> listen({
    required void Function(String words, bool isFinal) onWords,
  });

  /// The language code used for recognition (for example `ar-SA`), once
  /// initialised. Shown to the user so a wrong language is easy to spot.
  String? get localeId;

  /// Stops listening and delivers the final result.
  Future<void> stop();

  /// Stops without delivering a result.
  Future<void> cancel();
}

/// The raw code of the last error the recogniser reported (for example
/// `error_network`). Shown with "unknown" errors so a failing phone can be
/// diagnosed from a screenshot.
String? lastVoiceErrorCode;

/// Creates the voice input used when none is passed in. Tests replace this.
VoiceInput Function() voiceInputFactory = SpeechToTextVoiceInput.new;

class SpeechToTextVoiceInput implements VoiceInput {
  final SpeechToText _speech = SpeechToText();
  String? _localeId;

  /// Used when the device does not list its recognisers: Arabic is requested
  /// anyway, instead of silently falling back to the phone's own language.
  static const _defaultArabic = 'ar-SA';

  /// How long silence is tolerated before anything was said. Long on purpose:
  /// a TalkBack user first hears the announcement, then starts to speak. (The
  /// plugin counts from the moment listening starts; its old 2 seconds ended
  /// the session before a screen-reader user could say a word, silently.)
  static const _pauseBeforeSpeech = Duration(seconds: 8);

  /// Silence that ends the sentence once speech has started.
  static const _pauseAfterSpeech = Duration(seconds: 3);

  bool _shortened = false;

  @override
  String? get localeId => _localeId;

  @override
  Future<bool> initialize({
    required void Function(VoiceProblem problem) onProblem,
    required void Function(bool listening) onListening,
  }) async {
    final bool ok;
    try {
      ok = await _speech.initialize(
        onError: (e) {
          log('speech error: ${e.errorMsg} permanent=${e.permanent}');
          lastVoiceErrorCode = e.errorMsg;
          onProblem(_problemOf(e.errorMsg));
        },
        onStatus: (s) => onListening(s == 'listening'),
      );
    } on PlatformException catch (e) {
      // With no recogniser on the phone the plugin THROWS instead of returning
      // false, which used to leave the button silently dead.
      log('speech initialize failed: ${e.code} ${e.message}');
      onProblem(e.code.toLowerCase().contains('recognizer')
          ? VoiceProblem.noRecognizer
          : VoiceProblem.other);
      return false;
    } catch (e) {
      log('speech initialize failed: $e');
      onProblem(VoiceProblem.other);
      return false;
    }
    if (!ok) {
      onProblem(await _whyNotReady());
      return false;
    }
    _localeId = await _arabicLocale();
    return true;
  }

  /// `initialize` said no: the only reason left is the microphone permission.
  Future<VoiceProblem> _whyNotReady() async {
    try {
      if (Platform.isAndroid) {
        final status = await Permission.microphone.status;
        if (status.isGranted) return VoiceProblem.noRecognizer;
        return status.isPermanentlyDenied
            ? VoiceProblem.permissionBlocked
            : VoiceProblem.permissionDenied;
      }
    } catch (e) {
      log('permission check failed: $e');
    }
    // iOS never asks twice: the settings page is the only way.
    return VoiceProblem.permissionBlocked;
  }

  /// The device's Arabic recogniser (ar-SA, ar-EG...), preferring the one that
  /// matches the phone's own language when that is Arabic.
  ///
  /// The plugin's `locales()` NEVER ANSWERS on Android 13+ phones that have no
  /// on-device recogniser (it has no "else" branch), which used to freeze the
  /// button forever with no message. So it only gets a few seconds.
  Future<String> _arabicLocale() async {
    try {
      return await _findArabicLocale().timeout(const Duration(seconds: 3));
    } catch (e) {
      log('locales unavailable ($e): using $_defaultArabic');
      return _defaultArabic;
    }
  }

  Future<String> _findArabicLocale() async {
    final locales = await _speech.locales();
    final arabic = locales
        .where((l) => l.localeId.toLowerCase().startsWith('ar'))
        .toList();
    if (arabic.isEmpty) return _defaultArabic;
    final system = await _speech.systemLocale();
    final sys = system?.localeId;
    if (sys != null && arabic.any((l) => l.localeId == sys)) return sys;
    return arabic.first.localeId;
  }

  @override
  Future<void> listen({
    required void Function(String words, bool isFinal) onWords,
  }) {
    _shortened = false;
    return _speech.listen(
      onResult: (r) {
        if (!_shortened && r.recognizedWords.trim().isNotEmpty) {
          _shortened = true;
          try {
            _speech.changePauseFor(_pauseAfterSpeech);
          } catch (_) {}
        }
        onWords(r.recognizedWords, r.finalResult);
      },
      listenOptions: SpeechListenOptions(
        listenFor: const Duration(seconds: 30),
        pauseFor: _pauseBeforeSpeech,
        localeId: _localeId,
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.search,
      ),
    );
  }

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() => _speech.cancel();

  static VoiceProblem _problemOf(String code) {
    switch (code) {
      case 'error_speech_timeout':
        return VoiceProblem.noSpeech;
      case 'error_no_match':
        return VoiceProblem.noMatch;
      case 'error_permission':
        return VoiceProblem.unavailable;
      case 'error_network':
      case 'error_network_timeout':
      case 'error_server':
      case 'error_server_disconnected':
        return VoiceProblem.network;
      case 'error_busy':
      case 'error_too_many_requests':
        return VoiceProblem.busy;
      case 'error_audio_error':
        return VoiceProblem.audio;
      case 'error_language_not_supported':
      case 'error_language_unavailable':
        return VoiceProblem.noArabic;
      default:
        return VoiceProblem.other;
    }
  }
}

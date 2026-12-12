import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tayseer_insight/app/theme.dart';
import 'package:tayseer_insight/audio/audio_engine.dart';
import 'package:tayseer_insight/audio/just_audio_engine.dart';
import 'package:tayseer_insight/utils/aya_utils.dart';
import 'package:tayseer_insight/utils/log.dart';
import 'package:tayseer_insight/widgets/app_button.dart';

/// Message shown/announced when audio cannot start (usually no connection).
const String audioErrorMessage = 'تعذر تشغيل الصوت. تأكد من الاتصال بالإنترنت.';

/// Plays one MP3 at a time (an ayah, a "khedma" or a "khatma" recording) and
/// renders the play/stop/seek controls.
///
/// Playback itself is done by an [AudioEngine] (`just_audio` in the app), which
/// provides the lock-screen / notification / headset controls and handles phone
/// calls and unplugged headphones. This class keeps the app's own state
/// (started / paused / finished / error) in sync with it, including when the
/// system or the notification pauses playback.
///
/// Owner screens MUST call [dispose] from `State.dispose`.
class audioPlayerQuraat {
  audioPlayerQuraat({
    required this.onStateChanged,
    required this.oncompeleted,
    this.onError,
  });

  /// Creates the audio backend. Tests replace this with a scripted fake.
  static AudioEngine Function() engineFactory = JustAudioEngine.new;

  final VoidCallback onStateChanged;
  final VoidCallback oncompeleted;

  /// Called when playback fails to start or breaks (with a user-facing message).
  final void Function(String message)? onError;

  /// Skip buttons only make sense for long recordings (khedma/khatma), not for
  /// a single ayah.
  static const Duration _skipButtonsMinDuration = Duration(seconds: 30);
  static const Duration _skipStep = Duration(seconds: 10);

  AudioEngine? _engine;
  final List<StreamSubscription<dynamic>> _subs = [];

  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _disposed = false;
  bool _dragging = false;
  bool _loading = false;

  /// Incremented by every play()/stop()/dispose(); an in-flight play() that
  /// finds its token stale quietly gives up.
  int _token = 0;

  bool isStarted = false;
  bool isPaused = false;
  bool isComplete = false;
  String audio_url = '';
  bool isLocal = false;

  /// Online address to use if the local file cannot be played.
  String _fallbackUrl = '';

  /// Shown in the lock-screen notification.
  String _title = 'تيسير القراءات';
  String? _subtitle;

  /// Non-null after a failure, until the next play().
  String? errorMessage;

  // ---------------------------------------------------------------- controls

  /// Lets widget tests render the controls with a known position/length
  /// without starting any audio.
  @visibleForTesting
  void debugSetProgress({required Duration position, required Duration duration}) {
    _position = position;
    _duration = duration;
  }

  /// Play/pause + stop buttons, skip buttons (long audio only) and the slider.
  Widget player_buttons(MediaQueryData AppMediaQueryData) {
    return SizedBox(
      width: AppMediaQueryData.size.width,
      child: Padding(
        padding: const EdgeInsets.only(top: 5.0),
        child: Column(
          children: <Widget>[
            AppButtonWrap(
              children: <Widget>[
                AppButton(
                  label: isStarted ? 'إيقاف مؤقت' : 'تشغيل',
                  fontSize: 20.0,
                  minHeight: 80,
                  bold: true,
                  autofocus: true,
                  onPressed: _onPlayPressed,
                ),
                AppButton(
                  label: 'إيقاف تام',
                  fontSize: 20.0,
                  minHeight: 80,
                  bold: true,
                  onPressed: () => stop(),
                ),
              ],
            ),
            if (_duration >= _skipButtonsMinDuration)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: AppButtonWrap(
                  children: <Widget>[
                    AppButton(
                      label: 'تقديم 10 ثوان',
                      fontSize: 18,
                      minHeight: 64,
                      onPressed: () => seekBy(_skipStep),
                    ),
                    AppButton(
                      label: 'رجوع 10 ثوان',
                      fontSize: 18,
                      minHeight: 64,
                      onPressed: () => seekBy(-_skipStep),
                    ),
                  ],
                ),
              ),
            slider(),
          ],
        ),
      ),
    );
  }

  void _onPlayPressed() {
    if (isStarted) {
      pause();
    } else if (isPaused) {
      resume();
    } else if (audio_url.isNotEmpty) {
      play();
    } else {
      log('nothing to play');
    }
    onStateChanged();
  }

  /// Seek slider. It is spoken as a time ("الموضع دقيقة و5 ثانية من ...") rather
  /// than a percentage, and is disabled until the length of the audio is known.
  Widget slider() {
    final maxSeconds = _duration.inSeconds.toDouble();
    final enabled = maxSeconds > 0;
    final value = enabled
        ? _position.inSeconds.toDouble().clamp(0.0, maxSeconds).toDouble()
        : 0.0;
    return Padding(
      padding: const EdgeInsets.only(top: 16.0, left: 8, right: 8),
      // Merged, so TalkBack stops ONCE, on a control that has both a name and a
      // value. Without this the name was a stop of its own that did nothing, and
      // the slider after it had no name.
      child: MergeSemantics(
        child: Semantics(
          // The control's NAME; its value is the spoken time (below).
          label: 'موضع التشغيل',
          child: SliderTheme(
            data: SliderThemeData(
              activeTrackColor: AppColors.ink,
              inactiveTrackColor: AppColors.ink.withValues(alpha: 0.3),
              thumbColor: AppColors.ink,
              overlayColor: AppColors.ink.withValues(alpha: 0.15),
              trackHeight: 6,
            ),
            child: Slider(
              value: value,
              min: 0.0,
              max: enabled ? maxSeconds : 1.0,
              // Only shown (and spoken) while dragging.
              label: _dragging ? spokenDuration(Duration(seconds: value.round())) : null,
              semanticFormatterCallback: (v) =>
                  'الموضع ${spokenDuration(Duration(seconds: v.round()))} '
                  'من ${spokenDuration(_duration)}',
              onChangeStart: enabled ? (_) => _dragging = true : null,
              onChanged: enabled
                  ? (v) {
                      _position = Duration(seconds: v.round());
                      onStateChanged();
                    }
                  : null,
              onChangeEnd: enabled
                  ? (v) {
                      _dragging = false;
                      seek(Duration(seconds: v.round()));
                      onStateChanged();
                    }
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ setup

  Future PlayGoogleDriveFile(fileID) async {
    audio_url = 'https://drive.google.com/uc?export=mp3&id=$fileID';
    isLocal = false;
    _fallbackUrl = '';
    await play();
  }

  void setIsLocal(bool isLocalSetting) => isLocal = isLocalSetting;

  void setPlayUrl(String url) {
    log('setPlayUrl: $url');
    audio_url = url;
  }

  /// Online address to switch to when [isLocal] and the local file fails
  /// (for example because Android 11+ blocks reading that folder).
  void setFallbackUrl(String url) => _fallbackUrl = url;

  /// Title/subtitle for the lock-screen notification of the NEXT play().
  void setMetadata({required String title, String? subtitle}) {
    _title = title;
    _subtitle = subtitle;
  }

  // ----------------------------------------------------------------- engine

  AudioEngine _ensureEngine() {
    final existing = _engine;
    if (existing != null) return existing;
    final engine = engineFactory();
    _engine = engine;
    _subs
      ..add(engine.positionStream.listen(_onPosition))
      ..add(engine.durationStream.listen(_onDuration))
      ..add(engine.playingStream.listen(_onPlaying))
      ..add(engine.completedStream.listen((_) => _onFinished()))
      ..add(engine.errorStream.listen(_onEngineError));
    return engine;
  }

  void _notify() {
    if (!_disposed) onStateChanged();
  }

  void _onPosition(Duration p) {
    if (_disposed || _dragging) return;
    final secondChanged = p.inSeconds != _position.inSeconds;
    _position = p;
    if (secondChanged) _notify(); // the slider only shows whole seconds
  }

  void _onDuration(Duration? d) {
    if (_disposed || d == null || d == _duration) return;
    _duration = d;
    _notify();
  }

  /// The engine's own play/pause state: this is how a pause from the
  /// notification, a headset button, a phone call or unplugged headphones
  /// reaches the screen.
  void _onPlaying(bool _) {
    if (_disposed || _loading || isComplete) return;
    // Use the engine's CURRENT state, not the event's value: events can arrive
    // late (e.g. the "paused" caused by our own pause, after a quick resume).
    final playing = _engine?.playing ?? false;
    if (playing && !isStarted) {
      isStarted = true;
      isPaused = false;
      _notify();
    } else if (!playing && isStarted) {
      isStarted = false;
      isPaused = true;
      _notify();
    }
  }

  void _onFinished() {
    if (_disposed || _loading) return;
    isStarted = false;
    isPaused = false;
    isComplete = true;
    _position = _duration;
    _notify();
    final token = _token;
    oncompeleted();
    // The engine still counts a finished track as "playing". Left like that, any
    // short interruption (TalkBack speaking after a swipe) pauses it and then
    // "resumes" it, which plays the whole clip again. Pause it for real, unless
    // the owner has already started or stopped something.
    if (!_disposed && token == _token) unawaited(_release());
  }

  Future<void> _release() async {
    try {
      await _engine?.pause();
    } catch (e) {
      log('pause after finish failed: $e');
    }
  }

  void _onEngineError(Object error) {
    if (_disposed || _loading) return;
    log('playback error: $error');
    isStarted = false;
    isPaused = false;
    errorMessage = audioErrorMessage;
    onError?.call(audioErrorMessage);
    _notify();
  }

  // ---------------------------------------------------------------- playback

  Future<void> play({String onlineURL = ''}) async {
    if (_disposed) return;
    if (onlineURL.isNotEmpty) audio_url = onlineURL;
    if (audio_url.isEmpty) return;

    final token = ++_token;
    bool stale() => _disposed || token != _token;

    errorMessage = null;
    isComplete = false;
    isStarted = false;
    isPaused = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _loading = true;
    try {
      final engine = _ensureEngine();
      try {
        await engine.stop(); // drop whatever was loaded before
      } catch (e) {
        log('stop before play failed: $e');
      }
      if (stale()) return;

      Duration? length;
      try {
        length = await _load(engine, audio_url, isFile: isLocal);
      } catch (e) {
        if (stale()) return;
        if (isLocal && _fallbackUrl.isNotEmpty) {
          log('local file failed ($e); using the online copy');
          isLocal = false;
          audio_url = _fallbackUrl;
          length = await _load(engine, audio_url, isFile: false);
        } else {
          rethrow;
        }
      }
      if (stale()) return;

      _duration = length ?? Duration.zero;
      isStarted = true;
      isPaused = false;
      _loading = false;
      engine.play();
      _notify();
    } catch (e) {
      log('play failed: $e');
      if (stale()) return;
      isStarted = false;
      isPaused = false;
      errorMessage = audioErrorMessage;
      onError?.call(audioErrorMessage);
      _notify();
    } finally {
      if (token == _token) _loading = false;
    }
  }

  Future<Duration?> _load(AudioEngine engine, String url, {required bool isFile}) async {
    if (isFile) {
      try {
        final status = await Permission.storage.status;
        if (!status.isGranted) await Permission.storage.request();
      } catch (e) {
        log('storage permission check failed: $e');
      }
    }
    return engine.load(source: url, isFile: isFile, title: _title, subtitle: _subtitle);
  }

  Future<void> seek(Duration newDuration) async {
    final engine = _engine;
    if (engine == null) return;
    try {
      await engine.seek(newDuration);
      _position = newDuration;
    } catch (e) {
      log('seek failed: $e');
    }
  }

  Future<void> seekBy(Duration delta) {
    var target = _position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (_duration > Duration.zero && target > _duration) target = _duration;
    return seek(target);
  }

  bool getIsStarted() => isStarted;
  Duration getDuration() => _duration;
  Duration getPosition() => _position;

  Future<void> pause() async {
    final engine = _engine;
    if (engine == null || !isStarted) return;
    try {
      await engine.pause();
    } catch (e) {
      log('pause failed: $e');
    }
    if (_disposed) return;
    isStarted = false;
    isPaused = true;
    _notify();
  }

  Future<void> resume() async {
    final engine = _engine;
    if (!isPaused || engine == null) return;
    engine.play();
    isPaused = false;
    isStarted = true;
    _notify();
  }

  Future<void> stop() async {
    _token++; // cancels any play() still starting
    _loading = false;
    try {
      await _engine?.stop();
    } catch (e) {
      log('stop failed: $e');
    }
    if (_disposed) return;
    isStarted = false;
    isPaused = false;
    _position = Duration.zero;
    _notify();
  }

  /// Call from `State.dispose`. Safe to call more than once.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _token++;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      unawaited(engine.stop().then((_) => engine.dispose()).catchError((Object e) {
        log('engine dispose failed: $e');
      }));
    }
  }
}

import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:tayseer_insight/audio/audio_engine.dart';
import 'package:tayseer_insight/utils/log.dart';

/// [AudioEngine] backed by `just_audio`.
///
/// With `JustAudioBackground.init()` called at startup (see `main.dart`) this
/// also gives a media notification, lock-screen controls, headset buttons and
/// background playback. Audio focus is configured for spoken audio: a phone
/// call or another app pauses us, and unplugging headphones pauses playback.
class JustAudioEngine implements AudioEngine {
  JustAudioEngine() {
    // Spoken-word profile: interruptions pause instead of just ducking, which
    // is what a listener following a recitation wants.
    unawaited(AudioSession.instance
        .then((s) => s.configure(const AudioSessionConfiguration.speech()))
        .catchError((Object e) => log('audio session configure failed: $e')));

    _errors = StreamController<Object>.broadcast();
    _errorSub = _player.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace st) => _errors.add(e),
    );
  }

  final AudioPlayer _player = AudioPlayer();
  late final StreamController<Object> _errors;
  late final StreamSubscription<PlaybackEvent> _errorSub;

  @override
  bool get playing => _player.playing;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Stream<Duration?> get durationStream => _player.durationStream;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<void> get completedStream => _player.processingStateStream
      .where((s) => s == ProcessingState.completed)
      .map((_) {});

  @override
  Stream<Object> get errorStream => _errors.stream;

  @override
  Future<Duration?> load({
    required String source,
    required bool isFile,
    required String title,
    String? subtitle,
  }) {
    final tag = MediaItem(
      id: source,
      title: title,
      album: 'تيسير القراءات',
      artist: subtitle,
    );
    final audio = isFile
        ? AudioSource.file(source, tag: tag)
        : AudioSource.uri(Uri.parse(source), tag: tag);
    return _player.setAudioSource(audio);
  }

  @override
  void play() {
    // `AudioPlayer.play()` completes only when playback ends; do not await.
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> dispose() async {
    await _errorSub.cancel();
    await _errors.close();
    await _player.dispose();
  }
}

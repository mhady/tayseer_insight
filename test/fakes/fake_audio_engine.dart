import 'dart:async';

import 'package:tayseer_insight/audio/audio_engine.dart';

/// Scripted [AudioEngine] for tests. Records every call and lets a test push
/// the events a real engine would produce (position, completion, a pause by
/// the system, a stream error).
class FakeAudioEngine implements AudioEngine {
  FakeAudioEngine({this.duration = const Duration(seconds: 6), this.failWhen});

  /// Length returned by [load].
  Duration? duration;

  /// Return true to make [load] throw for that source.
  bool Function(String source, bool isFile)? failWhen;

  /// When set, [load] waits for it (to simulate a slow connection).
  Completer<void>? loadGate;

  final List<String> calls = [];
  final List<({String source, bool isFile, String title, String? subtitle})> loads = [];
  bool disposed = false;
  bool _isPlaying = false;

  @override
  bool get playing => _isPlaying;

  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<void>.broadcast();
  final _errors = StreamController<Object>.broadcast();

  @override
  Stream<Duration> get positionStream => _position.stream;
  @override
  Stream<Duration?> get durationStream => _duration.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<void> get completedStream => _completed.stream;
  @override
  Stream<Object> get errorStream => _errors.stream;

  @override
  Future<Duration?> load({
    required String source,
    required bool isFile,
    required String title,
    String? subtitle,
  }) async {
    calls.add('load');
    loads.add((source: source, isFile: isFile, title: title, subtitle: subtitle));
    final gate = loadGate;
    if (gate != null) await gate.future;
    if (failWhen?.call(source, isFile) ?? false) {
      throw StateError('cannot load $source');
    }
    _duration.add(duration);
    return duration;
  }

  @override
  void play() {
    calls.add('play');
    _isPlaying = true;
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _isPlaying = false;
    _playing.add(false);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _isPlaying = false;
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inSeconds}');
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    disposed = true;
  }

  // ---- things the outside world does to a real engine
  void emitPosition(Duration p) => _position.add(p);
  void emitComplete() => _completed.add(null);
  void emitSystemPause() {
    // call, headphones, notification
    _isPlaying = false;
    _playing.add(false);
  }

  void emitSystemPlay() {
    _isPlaying = true;
    _playing.add(true);
  }
  void emitError(Object e) => _errors.add(e);

  int count(String call) => calls.where((c) => c == call).length;
}

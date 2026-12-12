import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tayseer_insight/audioPlayerQuraat.dart';

import 'fakes/fake_audio_engine.dart';

/// Tests for the player's state machine, driven by a scripted engine instead
/// of real audio.
void main() {
  late FakeAudioEngine engine;
  late int factoryCalls;
  late int stateChanges;
  late int finished;
  late List<String> errors;
  late audioPlayerQuraat player;

  setUp(() {
    engine = FakeAudioEngine();
    factoryCalls = 0;
    stateChanges = 0;
    finished = 0;
    errors = [];
    audioPlayerQuraat.engineFactory = () {
      factoryCalls++;
      return engine;
    };
    player = audioPlayerQuraat(
      onStateChanged: () => stateChanges++,
      oncompeleted: () => finished++,
      onError: errors.add,
    );
  });

  tearDown(() => player.dispose());

  group('starting playback', () {
    test('loads the url with lock-screen metadata, then plays', () async {
      player.setMetadata(title: 'سورة الفاتحة، الآية 1', subtitle: 'أحمد - حفص');
      player.setPlayUrl('https://x/a.mp3');
      await player.play();

      expect(engine.loads.single.source, 'https://x/a.mp3');
      expect(engine.loads.single.isFile, isFalse);
      expect(engine.loads.single.title, 'سورة الفاتحة، الآية 1');
      expect(engine.loads.single.subtitle, 'أحمد - حفص');
      expect(engine.count('play'), 1);
      expect(player.isStarted, isTrue);
      expect(player.isPaused, isFalse);
      expect(player.getDuration(), const Duration(seconds: 6));
      expect(stateChanges, greaterThan(0));
      expect(errors, isEmpty);
    });

    test('does nothing without an address', () async {
      await player.play();
      expect(engine.calls, isEmpty);
      expect(factoryCalls, 0, reason: 'the engine is created lazily');
    });

    test('one engine is reused for every play; the old audio is stopped first', () async {
      player.setPlayUrl('https://x/1.mp3');
      await player.play();
      player.setPlayUrl('https://x/2.mp3');
      await player.play();

      expect(factoryCalls, 1);
      expect(engine.loads.map((l) => l.source), ['https://x/1.mp3', 'https://x/2.mp3']);
      expect(engine.calls, ['stop', 'load', 'play', 'stop', 'load', 'play']);
    });

    test('PlayGoogleDriveFile builds the drive address', () async {
      await player.PlayGoogleDriveFile('abc123');
      expect(engine.loads.single.source, 'https://drive.google.com/uc?export=mp3&id=abc123');
    });
  });

  group('pause / resume / stop', () {
    setUp(() async {
      player.setPlayUrl('https://x/a.mp3');
      await player.play();
    });

    test('pause then resume', () async {
      await player.pause();
      expect(player.isStarted, isFalse);
      expect(player.isPaused, isTrue);
      expect(engine.count('pause'), 1);

      await player.resume();
      expect(player.isStarted, isTrue);
      expect(player.isPaused, isFalse);
      expect(engine.count('play'), 2);
      expect(engine.count('load'), 1, reason: 'resume must not reload');
    });

    test('pause when nothing is playing does nothing', () async {
      await player.pause();
      final before = engine.count('pause');
      await player.pause();
      expect(engine.count('pause'), before);
    });

    test('stop resets everything', () async {
      engine.emitPosition(const Duration(seconds: 3));
      await pumpEventQueue();
      await player.stop();
      expect(player.isStarted, isFalse);
      expect(player.isPaused, isFalse);
      expect(player.getPosition(), Duration.zero);
      expect(engine.count('stop'), greaterThanOrEqualTo(2));
    });

    test('Play after Pause+Resume+finish starts again (it used to resume a dead track)',
        () async {
      await player.pause();
      await player.resume();
      engine.emitComplete();
      await pumpEventQueue();
      expect(player.isStarted, isFalse);
      expect(player.isPaused, isFalse);

      await player.play();
      expect(engine.count('load'), 2);
      expect(player.isStarted, isTrue);
    });
  });

  group('after the audio finishes', () {
    /// What just_audio does around TalkBack's speech: it pauses a player that
    /// says it is playing, and plays it again when the speech ends.
    Future<void> talkBackSpeaks() async {
      final interrupted = engine.playing;
      if (interrupted) await engine.pause();
      await pumpEventQueue();
      if (interrupted) engine.play();
      await pumpEventQueue();
    }

    test('a screen reader speaking does not play the finished clip again', () async {
      player.setPlayUrl('https://x/a.mp3');
      await player.play();
      engine.emitComplete();
      await pumpEventQueue();
      expect(engine.playing, isFalse);

      await talkBackSpeaks();
      await talkBackSpeaks();

      expect(engine.count('play'), 1);
      expect(player.isStarted, isFalse);
      expect(finished, 1);
    });

    test('speech during playback still pauses and then resumes it', () async {
      player.setPlayUrl('https://x/a.mp3');
      await player.play();
      await talkBackSpeaks();
      expect(engine.playing, isTrue);
      expect(player.isStarted, isTrue);
    });

    test('the next clip started from the completion callback is not paused', () async {
      player.dispose();
      engine = FakeAudioEngine();
      player = audioPlayerQuraat(
        onStateChanged: () {},
        oncompeleted: () {
          if (engine.count('load') == 1) player.play(onlineURL: 'https://x/2.mp3');
        },
      );
      player.setPlayUrl('https://x/1.mp3');
      await player.play();
      engine.emitComplete();
      await pumpEventQueue();

      expect(engine.loads.map((l) => l.source), ['https://x/1.mp3', 'https://x/2.mp3']);
      expect(engine.playing, isTrue);
      expect(player.isStarted, isTrue);
      expect(engine.count('pause'), 0);
    });
  });

  group('the system / notification changes playback', () {
    setUp(() async {
      player.setPlayUrl('https://x/a.mp3');
      await player.play();
      stateChanges = 0;
    });

    test('a pause from the notification, a call or unplugged headphones shows as paused',
        () async {
      engine.emitSystemPause();
      await pumpEventQueue();
      expect(player.isStarted, isFalse);
      expect(player.isPaused, isTrue);
      expect(stateChanges, 1);

      // ...and Play on the screen resumes without reloading.
      await player.resume();
      expect(player.isStarted, isTrue);
      expect(engine.count('load'), 1);
    });

    test('a play from the notification is picked up too', () async {
      engine.emitSystemPause();
      await pumpEventQueue();
      engine.emitSystemPlay();
      await pumpEventQueue();
      expect(player.isStarted, isTrue);
      expect(player.isPaused, isFalse);
    });
  });

  group('finishing', () {
    test('completion clears the flags and notifies the owner exactly once', () async {
      player.setPlayUrl('https://x/a.mp3');
      await player.play();
      engine.emitComplete();
      await pumpEventQueue();

      expect(player.isStarted, isFalse);
      expect(player.isComplete, isTrue);
      expect(player.getPosition(), player.getDuration());
      expect(finished, 1);
    });

    test('a pause event after completion does not mark it paused', () async {
      player.setPlayUrl('https://x/a.mp3');
      await player.play();
      engine.emitComplete();
      engine.emitSystemPause();
      await pumpEventQueue();
      expect(player.isPaused, isFalse);
    });
  });

  group('position and seeking', () {
    setUp(() async {
      engine.duration = const Duration(minutes: 5);
      player.setPlayUrl('https://x/long.mp3');
      await player.play();
      stateChanges = 0;
    });

    test('only repaints when the whole second changes', () async {
      engine.emitPosition(const Duration(milliseconds: 100));
      engine.emitPosition(const Duration(milliseconds: 600));
      await pumpEventQueue();
      expect(stateChanges, 0);
      engine.emitPosition(const Duration(milliseconds: 1200));
      await pumpEventQueue();
      expect(stateChanges, 1);
      expect(player.getPosition(), const Duration(milliseconds: 1200));
    });

    test('seekBy moves relative to the position and is clamped to the audio', () async {
      engine.emitPosition(const Duration(seconds: 100));
      await pumpEventQueue();
      await player.seekBy(const Duration(seconds: 10));
      expect(engine.calls.last, 'seek:110');
      await player.seekBy(const Duration(seconds: -500));
      expect(engine.calls.last, 'seek:0');
      await player.seekBy(const Duration(hours: 1));
      expect(engine.calls.last, 'seek:300');
    });

    test('seeking before anything was loaded is a no-op', () async {
      final fresh = audioPlayerQuraat(onStateChanged: () {}, oncompeleted: () {});
      await fresh.seek(const Duration(seconds: 5));
      await fresh.seekBy(const Duration(seconds: 5));
      expect(fresh.getPosition(), Duration.zero);
      fresh.dispose();
    });

    test('a later duration report updates the length', () async {
      engine.duration = null;
      player.setPlayUrl('https://x/unknown-length.mp3');
      await player.play();
      expect(player.getDuration(), Duration.zero);
      // the engine learns the length after loading
      engine.duration = const Duration(seconds: 42);
      await engine.load(source: 's', isFile: false, title: 't');
      await pumpEventQueue();
      expect(player.getDuration(), const Duration(seconds: 42));
    });
  });

  group('failures', () {
    test('a failed load is reported once and leaves a clean state', () async {
      engine.failWhen = (_, __) => true;
      player.setPlayUrl('https://x/a.mp3');
      await player.play();

      expect(errors, [audioErrorMessage]);
      expect(player.errorMessage, audioErrorMessage);
      expect(player.isStarted, isFalse);
      expect(engine.count('play'), 0);
    });

    test('the player recovers: the next play works and clears the error', () async {
      engine.failWhen = (_, __) => true;
      player.setPlayUrl('https://x/a.mp3');
      await player.play();
      engine.failWhen = null;
      await player.play();

      expect(player.errorMessage, isNull);
      expect(player.isStarted, isTrue);
      expect(errors.length, 1);
    });

    test('a stream error during playback is reported', () async {
      player.setPlayUrl('https://x/a.mp3');
      await player.play();
      engine.emitError(StateError('connection lost'));
      await pumpEventQueue();

      expect(errors, [audioErrorMessage]);
      expect(player.isStarted, isFalse);
    });

    test('a local file that cannot be read falls back to the online copy', () async {
      engine.failWhen = (src, isFile) => isFile;
      player
        ..setIsLocal(true)
        ..setPlayUrl('/storage/Tayseer/Sound/S001A001.mp3')
        ..setFallbackUrl('https://x/online.mp3');
      await player.play();

      expect(engine.loads.map((l) => (l.source, l.isFile)),
          [('/storage/Tayseer/Sound/S001A001.mp3', true), ('https://x/online.mp3', false)]);
      expect(errors, isEmpty, reason: 'the user just hears the ayah');
      expect(player.isStarted, isTrue);
      expect(player.isLocal, isFalse);
    });

    test('a local file with no fallback is an error', () async {
      engine.failWhen = (src, isFile) => isFile;
      player
        ..setIsLocal(true)
        ..setPlayUrl('/storage/a.mp3');
      await player.play();
      expect(errors, [audioErrorMessage]);
    });
  });

  group('cancellation', () {
    test('stop() while a slow load is in flight cancels the play', () async {
      engine.loadGate = Completer<void>();
      player.setPlayUrl('https://x/slow.mp3');
      final playing = player.play();
      await pumpEventQueue();

      await player.stop();
      engine.loadGate!.complete();
      await playing;

      expect(engine.count('play'), 0, reason: 'the cancelled load must not start audio');
      expect(player.isStarted, isFalse);
      expect(errors, isEmpty);
    });

    test('a newer play() supersedes an older, slower one', () async {
      final oldGate = Completer<void>();
      engine.loadGate = oldGate;
      player.setPlayUrl('https://x/old.mp3');
      final first = player.play();
      await pumpEventQueue();

      engine.loadGate = null;
      player.setPlayUrl('https://x/new.mp3');
      await player.play();

      expect(engine.count('play'), 1);
      expect(player.isStarted, isTrue);
      oldGate.complete();
      await first; // finishing the old one must change nothing
      expect(engine.count('play'), 1);
    });

    test('engine events while a track is loading are ignored', () async {
      engine.loadGate = Completer<void>();
      player.setPlayUrl('https://x/slow.mp3');
      final playing = player.play();
      await pumpEventQueue();
      engine.emitSystemPause();
      engine.emitComplete();
      await pumpEventQueue();
      expect(player.isPaused, isFalse);
      expect(finished, 0);
      engine.loadGate!.complete();
      await playing;
    });
  });

  group('dispose', () {
    test('releases the engine and ignores everything afterwards', () async {
      player.setPlayUrl('https://x/a.mp3');
      await player.play();
      player.dispose();
      await pumpEventQueue();
      expect(engine.disposed, isTrue);

      stateChanges = 0;
      engine.emitPosition(const Duration(seconds: 9));
      engine.emitComplete();
      engine.emitError(StateError('late'));
      await pumpEventQueue();
      expect(stateChanges, 0);
      expect(finished, 0);
      expect(errors, isEmpty);

      await player.play();
      await player.pause();
      await player.stop();
      expect(engine.count('load'), 1);
    });

    test('is safe to call twice and before any play', () {
      player.dispose();
      player.dispose();
      expect(factoryCalls, 0);
    });

    test('dispose during a load discards the result', () async {
      engine.loadGate = Completer<void>();
      player.setPlayUrl('https://x/slow.mp3');
      final playing = player.play();
      await pumpEventQueue();
      player.dispose();
      engine.loadGate!.complete();
      await playing;
      expect(engine.count('play'), 0);
    });
  });
}

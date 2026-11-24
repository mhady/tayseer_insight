/// What the app needs from an audio backend.
///
/// The player ([audioPlayerQuraat]) talks only to this interface, so the real
/// engine (`just_audio`, with lock-screen / headset controls) can be replaced
/// by a scripted fake in tests, and the app's play/pause/finish/error logic can
/// be tested without a phone.
abstract class AudioEngine {
  /// Whether audio is playing right now. Read this instead of trusting the
  /// order of [playingStream] events (a late "paused" event can arrive after
  /// the user has already resumed).
  bool get playing;

  /// Current playback position (emitted a few times per second).
  Stream<Duration> get positionStream;

  /// Length of the loaded audio, once known.
  Stream<Duration?> get durationStream;

  /// `true` while audio is actually playing; goes `false` on pause, and also
  /// when the system pauses us (phone call, headphones unplugged, lock-screen
  /// pause button).
  Stream<bool> get playingStream;

  /// Fires once when the loaded audio plays to its end.
  Stream<void> get completedStream;

  /// Playback errors that happen after the audio was loaded (stream dropped).
  Stream<Object> get errorStream;

  /// Loads [source] (a URL, or a file path when [isFile]) and returns its
  /// length if known. Throws if it cannot be loaded. [title] / [subtitle] are
  /// shown on the lock screen and in the notification.
  Future<Duration?> load({
    required String source,
    required bool isFile,
    required String title,
    String? subtitle,
  });

  /// Starts or resumes playback. Does not wait for the audio to finish.
  void play();

  Future<void> pause();

  /// Stops playback and releases the loaded audio.
  Future<void> stop();

  Future<void> seek(Duration position);

  Future<void> dispose();
}

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

/// Speaks [message] through the active screen reader (TalkBack / VoiceOver).
/// Does nothing audible when no screen reader is running.
///
/// Kept in one place so the Flutter API can be swapped in a single line
/// (`SemanticsService.sendAnnouncement` on newer Flutter versions).
class Announcer {
  Announcer._();

  /// For use right before a screen is popped, when its context is about to be
  /// gone. The app is Arabic / right-to-left.
  static Future<void> sayArabic(String message) {
    // ignore: deprecated_member_use
    return SemanticsService.announce(message, TextDirection.rtl);
  }

  static Future<void> say(BuildContext context, String message) {
    // ignore: deprecated_member_use
    return SemanticsService.announce(message, Directionality.of(context));
  }
}

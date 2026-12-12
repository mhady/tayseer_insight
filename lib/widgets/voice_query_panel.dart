import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tayseer_insight/app/theme.dart';
import 'package:tayseer_insight/services/voice_input.dart';
import 'package:tayseer_insight/utils/log.dart';
import 'package:tayseer_insight/widgets/app_button.dart';

/// The speak-or-type part of a search screen: the "اضغط وتحدث" button, the text
/// box with its search button, and the status line that says what is happening
/// (listening, what went wrong and what to do about it, how many results).
///
/// It knows nothing about what is searched: [onQuery] gets the words (typed or
/// heard) and returns the sentence to show as the status, usually the number of
/// results. Used by the Quran voice search and by the farshiat search.
class VoiceQueryPanel extends StatefulWidget {
  const VoiceQueryPanel({
    super.key,
    required this.onQuery,
    required this.idleStatus,
    required this.emptyQueryStatus,
    required this.fieldLabel,
    required this.speakHint,
    this.onNothingHeard,
    this.liveSearch = false,
  });

  /// Runs the search for [query] (never empty unless [liveSearch]); returns the
  /// status sentence.
  final String Function(String query) onQuery;

  /// Shown before anything was done.
  final String idleStatus;

  /// Shown when a search is asked for with nothing written (not [liveSearch]).
  final String emptyQueryStatus;

  /// Label of the text box.
  final String fieldLabel;

  /// What the screen reader says about the speak button, after "زر التحدث".
  final String speakHint;

  /// Listening ended and nothing was heard: the old results should go.
  final VoidCallback? onNothingHeard;

  /// Search on every change of the text and on every partial result of the
  /// speech, not only when it is submitted or final. Also searches for an
  /// empty text (so the results can be cleared).
  final bool liveSearch;

  @override
  State<VoiceQueryPanel> createState() => VoiceQueryPanelState();
}

class VoiceQueryPanelState extends State<VoiceQueryPanel> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  VoiceInput? _voice;
  bool _voiceReady = false;
  bool _listening = false;
  bool _heardWords = false;

  /// A search ran since listening started (from speech or from typing).
  bool _searchedThisListen = false;

  /// Waits a moment before saying nothing was heard: the recogniser may still
  /// deliver its words after it reports that listening ended.
  Timer? _noSpeechTimer;

  /// Set when the only fix is in the phone's settings (permission refused for
  /// good): a button to open them is shown under the status.
  bool _offerSettings = false;

  /// A specific reason was already shown for the failed start-up.
  bool _problemShown = false;

  /// Last words heard, and the last words a search was run for: when listening
  /// ends with words that were never searched (the recogniser did not mark them
  /// final), the search runs by itself.
  String _lastWords = '';
  String _searchedWords = '';

  late String _status = widget.idleStatus;

  @override
  void dispose() {
    _noSpeechTimer?.cancel();
    _voice?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Leaving the screen with a result chosen: stop the microphone and do not
  /// search for the words of the cancelled listening.
  void cancelListening() {
    _searchedWords = _lastWords;
    _voice?.cancel();
  }

  // ---------------------------------------------------------------- speech

  Future<void> _toggleListening() async {
    if (_listening) {
      await _voice?.stop();
      return;
    }
    final voice = _voice ??= voiceInputFactory();
    if (!_voiceReady) {
      _problemShown = false;
      // Something is heard at once, even if the phone is slow to answer.
      _setStatus('جارٍ تجهيز الميكروفون…');
      _voiceReady = await voice.initialize(
        onProblem: _onProblem,
        onListening: (on) {
          if (!mounted) return;
          final was = _listening;
          setState(() => _listening = on);
          // The recogniser reports "not listening" twice (end of speech, done).
          if (!on && was) _searchWhenDone();
        },
      );
      if (!mounted) return;
      if (!_voiceReady) {
        // The service normally says why (permission, no recogniser...).
        if (!_problemShown) {
          _setStatus('تعذر استخدام الميكروفون. اسمح للتطبيق باستخدام الميكروفون '
              'والتعرف على الكلام من إعدادات الجهاز، أو اكتب في الخانة.');
        }
        _focus.requestFocus();
        return;
      }
    }
    _offerSettings = false;
    _problemShown = false;
    _noSpeechTimer?.cancel();
    _searchedThisListen = false;
    _heardWords = false;
    _lastWords = '';
    _searchedWords = '';
    lastVoiceErrorCode = null;
    // The status is a live region: the screen reader says it by itself.
    setState(() {
      _listening = true;
      _status = 'جارٍ الاستماع (${voice.localeId ?? '?'}). تحدث الآن';
    });
    // With a screen reader on, let it finish speaking first, or the
    // microphone hears the phone talking instead of the user.
    if (MediaQuery.of(context).accessibleNavigation) {
      await Future<void>.delayed(const Duration(milliseconds: 1800));
      if (!mounted || !_listening) return;
    }
    try {
      await voice.listen(onWords: _onWords);
    } catch (e, st) {
      log('listen failed: $e\n$st');
      if (mounted) {
        setState(() => _listening = false);
        _setStatus('تعذر بدء الاستماع. حاول مرة أخرى.');
      }
    }
  }

  void _onWords(String words, bool isFinal) {
    if (!mounted) return;
    if (words.trim().isEmpty) {
      // An empty final result after good words must not wipe them.
      if (_heardWords) return;
    } else {
      _heardWords = true;
      _noSpeechTimer?.cancel();
    }
    _lastWords = words;
    _controller.text = words;
    _controller.selection = TextSelection.collapsed(offset: words.length);
    if (isFinal || (widget.liveSearch && words.trim().isNotEmpty)) _runSearch(words);
  }

  /// Listening has ended: search what was heard, with no button to press.
  void _searchWhenDone() {
    if (_lastWords.trim().isEmpty) {
      // Listening ended with nothing heard: say so, never end in silence. But
      // not when words were heard, a search already ran, or a reason was shown.
      bool settled() => _heardWords || _searchedThisListen || _problemShown;
      if (settled()) return;
      _noSpeechTimer?.cancel();
      _noSpeechTimer = Timer(const Duration(milliseconds: 2500), () {
        if (!mounted || settled()) return;
        _problemShown = true;
        // Old results beside "nothing heard" would contradict each other.
        widget.onNothingHeard?.call();
        _setStatus('لم أسمع شيئًا. اضغط على زر التحدث وحاول مرة أخرى');
      });
      return;
    }
    if (_lastWords == _searchedWords) return;
    _runSearch(_lastWords);
  }

  void _onProblem(VoiceProblem problem) {
    if (!mounted) return;
    // The recogniser often reports "no match" right after a good result.
    if (_heardWords &&
        problem != VoiceProblem.unavailable &&
        problem != VoiceProblem.noArabic) {
      return;
    }
    _problemShown = true;
    _offerSettings = problem == VoiceProblem.permissionBlocked ||
        problem == VoiceProblem.unavailable;
    setState(() => _listening = false);
    _setStatus(switch (problem) {
      VoiceProblem.permissionDenied =>
        'لم يُسمح للتطبيق باستخدام الميكروفون. اضغط على زر التحدث مرة أخرى '
            'ثم اختر «السماح»، أو اكتب في الخانة.',
      VoiceProblem.permissionBlocked =>
        'إذن الميكروفون مرفوض للتطبيق. اضغط على زر «فتح إعدادات التطبيق» ثم '
            'الأذونات ثم الميكروفون ثم السماح، أو اكتب في الخانة.',
      VoiceProblem.noRecognizer =>
        'لا توجد خدمة للتعرف على الكلام في هذا الجهاز. ثبّت أو فعّل تطبيق '
            '«خدمات الكلام من Google» من متجر Play، أو اكتب في الخانة.',
      VoiceProblem.network =>
        'التعرف على الكلام يحتاج اتصالًا جيدًا بالإنترنت وهو غير متاح الآن. '
            'تأكد من الاتصال وحاول مرة أخرى، أو اكتب في الخانة.',
      VoiceProblem.busy =>
        'خدمة التعرف على الكلام مشغولة. انتظر قليلًا ثم اضغط على زر التحدث',
      VoiceProblem.audio =>
        'تعذر استخدام الميكروفون الآن، ربما يستخدمه تطبيق آخر. أغلق التطبيقات '
            'الأخرى وحاول مرة أخرى',
      VoiceProblem.noSpeech => 'لم أسمع شيئًا. اضغط على زر التحدث وحاول مرة أخرى',
      VoiceProblem.noMatch => 'لم أفهم الكلام. اضغط على زر التحدث وحاول مرة أخرى',
      VoiceProblem.unavailable =>
        'التعرف على الكلام غير متاح. تأكد من السماح للتطبيق باستخدام الميكروفون، أو اكتب في الخانة.',
      VoiceProblem.noArabic =>
        'التعرف على الكلام العربي غير متاح على هذا الجهاز. ثبّت اللغة العربية '
            'في إعدادات الصوت لخدمة جوجل، أو اكتب في الخانة.',
      VoiceProblem.other => 'حدث خطأ أثناء التعرف على الكلام. حاول مرة أخرى'
          '${lastVoiceErrorCode == null ? '' : ' (رمز الخطأ: $lastVoiceErrorCode)'}',
    });
  }

  // ---------------------------------------------------------------- search

  void _runSearch(String text) {
    final query = text.trim();
    _searchedWords = text;
    if (query.isEmpty && !widget.liveSearch) {
      _setStatus(widget.emptyQueryStatus);
      return;
    }
    _searchedThisListen = true;
    _noSpeechTimer?.cancel();
    final status = widget.onQuery(query);
    if (mounted) setState(() => _status = status);
  }

  void _setStatus(String text) {
    setState(() => _status = text);
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppButton(
          label: _listening ? 'جارٍ الاستماع… اضغط للإيقاف' : 'اضغط وتحدث',
          semanticLabel:
              _listening ? 'إيقاف الاستماع' : 'زر التحدث. ${widget.speakHint}',
          expand: true,
          minHeight: 80,
          fontSize: 26,
          bold: true,
          autofocus: true,
          onPressed: _toggleListening,
        ),
        const SizedBox(height: 8),
        _queryField(),
        const SizedBox(height: 8),
        _statusLine(),
        const SizedBox(height: 8),
        if (_offerSettings) ...[
          AppButton(
            label: 'فتح إعدادات التطبيق',
            semanticLabel: 'فتح إعدادات التطبيق لتفعيل إذن الميكروفون',
            expand: true,
            minHeight: 64,
            fontSize: 22,
            onPressed: openAppSettings,
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _queryField() {
    return Container(
      color: AppColors.parchment,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      // The search button sits BESIDE the field, not inside it, and its name is
      // the icon's own label. As a suffix icon with a tooltip, TalkBack found an
      // empty "بحث" that did nothing and then a working button with no name.
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _focus,
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 24, color: AppColors.ink),
              decoration: InputDecoration(
                labelText: widget.fieldLabel,
                labelStyle: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 18, color: AppColors.ink),
              ),
              onChanged: widget.liveSearch ? _runSearch : null,
              onSubmitted: _runSearch,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.search,
                color: AppColors.ink, size: 30, semanticLabel: 'بحث'),
            onPressed: () => _runSearch(_controller.text),
          ),
        ],
      ),
    );
  }

  Widget _statusLine() {
    // A live region, so the screen reader reads every new status by itself.
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        color: AppColors.parchment,
        padding: const EdgeInsets.all(10),
        child: Text(
          _status,
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: AppColors.ink, fontSize: 19, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}

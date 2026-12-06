import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tayseer_insight/app/theme.dart';
import 'package:tayseer_insight/globals.dart' as globals;
import 'package:tayseer_insight/services/quran_search.dart';
import 'package:tayseer_insight/services/voice_input.dart';
import 'package:tayseer_insight/utils/aya_utils.dart';
import 'package:tayseer_insight/utils/log.dart';
import 'package:tayseer_insight/utils/nav.dart';
import 'package:tayseer_insight/widgets/TyseerButton.dart';
import 'package:tayseer_insight/widgets/app_button.dart';
import 'package:tayseer_insight/widgets/app_scaffold.dart';
import 'package:tayseer_insight/widgets/loading_view.dart';

/// Find a sura or an ayah by speaking: the user says a sura name or a piece of
/// an ayah and gets a list of (sura, ayah number, text snippet) to open.
/// Typing in the box works too, and is the fallback when the device has no
/// Arabic speech recogniser.
class VoiceSearch extends StatelessWidget {
  const VoiceSearch({super.key});

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'البحث الصوتي',
      body: const VoiceSearchBody(),
      bottomBar: AppBottomBar(
        children: [
          TyseerButton(
            buttonHeight: 70,
            text: 'الرئيسية',
            onPressed: () => goHome(context),
          ),
        ],
      ),
    );
  }
}

/// The voice-search content without a scaffold, so the home screen can show it
/// directly when the phone is online. [header] widgets go above the mic button.
class VoiceSearchBody extends StatefulWidget {
  const VoiceSearchBody({super.key, this.header = const []});

  final List<Widget> header;

  @override
  State<VoiceSearchBody> createState() => VoiceSearchBodyState();
}

class VoiceSearchBodyState extends State<VoiceSearchBody> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  QuranSearch? _search;
  bool _failed = false;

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

  SearchResult _result = SearchResult.empty;
  String _status = 'اضغط على زر التحدث ثم قل اسم سورة أو جزءًا من آية';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _noSpeechTimer?.cancel();
    _voice?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      if (globals.AyaTextList.isEmpty) await globals.LoadData().getAyaTextList();
      final suras = List<Map>.from(
          jsonDecode(await rootBundle.loadString('assets/data/sura_data.json'))
              as List);
      if (!mounted) return;
      setState(() {
        _search = QuranSearch(ayat: globals.AyaTextList, suras: suras);
        _failed = false;
      });
    } catch (e, st) {
      log('voice search load failed: $e\n$st');
      if (mounted) setState(() => _failed = true);
    }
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
    if (isFinal) _runSearch(words);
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
        setState(() => _result = SearchResult.empty);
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
    final search = _search;
    if (search == null) return;
    final query = text.trim();
    _searchedWords = text;
    if (query.isEmpty) {
      _setStatus('اكتب أو قل اسم سورة أو جزءًا من آية');
      return;
    }
    final result = search.search(query);
    _searchedThisListen = true;
    _noSpeechTimer?.cancel();
    setState(() {
      _result = result;
      _status = _summary(result);
    });
  }

  String _summary(SearchResult r) {
    if (r.isEmpty) {
      return r.suraName != null
          ? 'لم أجد هذه الآية في سورة ${r.suraName}'
          : 'لا توجد نتائج لـ «${r.query}». جرّب كلمات أخرى';
    }
    if (r.suraName != null) {
      return r.hits.length == 1
          ? 'سورة ${r.suraName}، آية واحدة'
          : 'سورة ${r.suraName}، ${r.hits.length} آية. اختر الآية';
    }
    final count = r.truncated ? 'أول ${r.hits.length}' : '${r.hits.length}';
    return 'عدد النتائج: $count. اختر الآية';
  }

  void _setStatus(String text) {
    setState(() => _status = text);
  }

  void _open(AyaHit hit) {
    _searchedWords = _lastWords; // leaving: no search for the cancelled listen
    _voice?.cancel();
    Navigator.pushNamed(
      context,
      'subPage',
      arguments: globals.AyaSoraNumber(aya: pad3(hit.aya), sora: pad3(hit.sura)),
    );
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return ErrorView(
        message: 'تعذر تحميل بيانات البحث.',
        onRetry: () {
          setState(() => _failed = false);
          _load();
        },
      );
    }
    if (_search == null) return const LoadingView();

    final hits = _result.hits;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          sliver: SliverList.list(children: [
            for (final w in widget.header) ...[w, const SizedBox(height: 8)],
            AppButton(
              label: _listening
                  ? 'جارٍ الاستماع… اضغط للإيقاف'
                  : 'اضغط وتحدث',
              semanticLabel: _listening
                  ? 'إيقاف الاستماع'
                  : 'زر التحدث. اضغط ثم قل اسم السورة أو جزءًا من الآية',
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
                semanticLabel:
                    'فتح إعدادات التطبيق لتفعيل إذن الميكروفون',
                expand: true,
                minHeight: 64,
                fontSize: 22,
                onPressed: openAppSettings,
              ),
              const SizedBox(height: 8),
            ],
          ]),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          sliver: SliverList.separated(
            itemCount: hits.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, i) => _ResultRow(
              hit: hits[i],
              onTap: () => _open(hits[i]),
            ),
          ),
        ),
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
              decoration: const InputDecoration(
                labelText: 'اسم السورة أو جزء من الآية',
                labelStyle: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 18, color: AppColors.ink),
              ),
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

/// One result: "sura name — ayah number" over a snippet of the ayah.
class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.hit, required this.onTap});

  final AyaHit hit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: 'سورة ${hit.suraName}، الآية ${hit.aya}. ${hit.snippet}',
      onTap: onTap,
      child: ElevatedButton(
        onPressed: onTap,
        style: AppTheme.buttonStyle(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${hit.suraName} — آية ${hit.aya}',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 2),
              Text(
                hit.snippet,
                style: const TextStyle(fontSize: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

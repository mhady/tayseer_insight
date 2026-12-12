import 'support/sura_names.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tayseer_insight/globals.dart' as globals;
import 'package:tayseer_insight/screens/voice_search.dart';
import 'package:tayseer_insight/services/quran_search.dart';
import 'package:tayseer_insight/services/voice_input.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';

import 'support/harness.dart';

List<Map> _json(String path) =>
    List<Map>.from(jsonDecode(utf8.decode(File(path).readAsBytesSync()).replaceFirst('﻿', '')) as List);

class FakeVoice implements VoiceInput {
  void Function(VoiceProblem)? onProblem;
  void Function(bool)? onListening;
  void Function(String, bool)? onWords;
  bool allow = true;

  /// Why start-up fails when [allow] is false (null: no reason given).
  VoiceProblem? whyNot;
  int cancels = 0;

  @override
  Future<bool> initialize({
    required void Function(VoiceProblem problem) onProblem,
    required void Function(bool listening) onListening,
  }) async {
    this.onProblem = onProblem;
    this.onListening = onListening;
    if (!allow && whyNot != null) onProblem(whyNot!);
    return allow;
  }

  @override
  Future<void> listen({required void Function(String words, bool isFinal) onWords}) async {
    this.onWords = onWords;
    onListening?.call(true);
  }

  @override
  String? get localeId => 'ar-SA';

  @override
  Future<void> stop() async => onListening?.call(false);

  @override
  Future<void> cancel() async => cancels++;
}

void main() {
  final ayat = _json('assets/data/tafseer_json/1.json');
  final suras = _json('assets/data/sura_data.json');
  late QuranSearch search;

  setUpAll(() => search = QuranSearch(ayat: ayat, suras: suras));

  group('normalizeArabic', () {
    test('drops diacritics and unifies letter variants', () {
      expect(normalizeArabic('بِسْمِ ٱللَّهِ'), 'بسم الله');
      expect(normalizeArabic('آل عِمْرَانَ'), 'ال عمران');
      expect(normalizeArabic('الفاتحةُ'), 'الفاتحه');
      expect(normalizeArabic('هُدًى'), 'هدي');
    });
    test('turns Arabic-Indic digits into ASCII and drops punctuation', () {
      expect(normalizeArabic('البقرة، ٢٥٥'), 'البقره 255');
    });
  });

  group('QuranSearch data', () {
    test('has the whole Quran and 114 sura names', () {
      expect(search.ayahCount, 6236);
      expect(search.suraName(114), 'الناس');
      expect(search.ayatOfSura(1), hasLength(7));
      expect(search.ayatOfSura(2), hasLength(286));
    });
  });

  group('voweled display', () {
    test('the list shows the ayah with vowels while matching stays on plain text',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final voweled = await VoweledQuran.load();
      final withVowels =
          QuranSearch(ayat: ayat, suras: suras, displayText: voweled.ayaText);
      final r = withVowels.search('الحمد لله رب العالمين');
      expect(r.hits, isNotEmpty);
      final hit = r.hits.firstWhere((h) => h.sura == 1 && h.aya == 2);
      expect(hit.snippet, contains('َ')); // has a fatha
      // The voweled spelling writes الْعَٰلَمِينَ with a dagger alef.
      expect(normalizeArabic(hit.snippet), contains('الحمد لله رب العلمين'));
      // Same hits as without vowels.
      final plain = search.search('الحمد لله رب العالمين');
      expect([for (final h in r.hits) (h.sura, h.aya)],
          [for (final h in plain.hits) (h.sura, h.aya)]);
    });
  });

  group('by sura name', () {
    test('plain name lists every ayah of the sura', () {
      final r = search.search('البقرة');
      expect(r.suraName, 'البقرة');
      expect(r.hits, hasLength(286));
      expect(r.hits.first.aya, 1);
    });
    test('works with "سورة", without "ال", and with other spellings', () {
      for (final q in ['سورة الفاتحة', 'فاتحة', 'سورة الفاتحه', 'الفاتحَةِ']) {
        final r = search.search(q);
        expect(r.suraName, 'الفاتحة', reason: q);
        expect(r.hits, hasLength(7), reason: q);
      }
    });
    test('two-word names and a single word of them', () {
      expect(search.search('آل عمران').suraName, 'آل عمران');
      expect(search.search('ال عمران').hits, hasLength(200));
      expect(search.search('سورة عمران').suraName, 'آل عمران');
    });
    test('name plus ayah number jumps to that ayah', () {
      for (final q in ['البقرة 255', 'سورة البقرة آية 255', 'البقرة آية ٢٥٥']) {
        final r = search.search(q);
        expect(r.hits, hasLength(1), reason: q);
        expect(r.hits.single.suraName, 'البقرة');
        expect(r.hits.single.aya, 255);
        expect(r.hits.single.snippet, contains('الله لا إله إلا هو'));
      }
    });
    test('ayah number beyond the sura finds nothing, and says which sura', () {
      final r = search.search('الفاتحة 99');
      expect(r.isEmpty, isTrue);
      expect(r.suraName, 'الفاتحة');
    });
  });

  group('by ayah text', () {
    test('a piece of an ayah finds it, with sura and ayah number', () {
      final r = search.search('الحمد لله رب العالمين');
      expect(r.hits.first.suraName, 'الفاتحة');
      expect(r.hits.first.aya, 2);
    });
    test('diacritics in the query do not matter', () {
      final r = search.search('ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَالَمِينَ');
      expect(r.hits.first.suraName, 'الفاتحة');
    });
    test('only ayat with the words in sequence are listed', () {
      // 2:5 has all three words, but not one after the other.
      final r = search.search('هدى ربهم المفلحون');
      expect(r.isEmpty, isTrue);
      // The same words in the ayah's own order find it.
      final ok = search.search('على هدى من ربهم واولئك هم المفلحون');
      expect(ok.hits.map((h) => '${h.sura}:${h.aya}'), ['2:5', '31:5']); // Baqara and Luqman
    });
    test('every result contains the whole phrase', () {
      final r = search.search('رب العالمين');
      expect(r.isEmpty, isFalse);
      for (final h in r.hits) {
        final row = ayat.firstWhere(
            (a) => a['sura'] == '${h.sura}' && a['ayah'] == '${h.aya}');
        expect(normalizeArabic('${row['ayahtext']}'), contains('رب العالمين'));
      }
      expect(r.hits.first.suraName, 'الفاتحة');
      expect(r.hits.first.aya, 2);
    });
    test('a misheard word means no results instead of unrelated ayat', () {
      expect(search.search('بسم الله زززز ظظظظ').isEmpty, isTrue);
      expect(search.search('الفاتحه الصمد').isEmpty, isTrue);
    });
    test('whole words are preferred; a missing "و" prefix still finds it', () {
      // 2:62 and others have "والذين"; "الذين امنوا" as whole words exists too.
      final whole = search.search('الذين امنوا');
      expect(whole.isEmpty, isFalse);
      // "لله" alone is a whole word in many ayat and ends "ولله" in others.
      expect(search.search('لله ما في السماوات').isEmpty, isFalse);
    });
    test('results are capped and flagged as truncated', () {
      final r = search.search('الله');
      expect(r.hits.length, search.maxHits);
      expect(r.truncated, isTrue);
    });
    test('snippet is short and starts near the match', () {
      final r = search.search('يوم القيامة');
      for (final h in r.hits) {
        expect(h.snippet.split(' ').length, lessThanOrEqualTo(12));
      }
    });
    test('nonsense and empty queries give an empty result', () {
      expect(search.search('زززززز ظظظظظ').isEmpty, isTrue);
      expect(search.search('   ').isEmpty, isTrue);
      expect(search.search('hello').isEmpty, isTrue);
    });
  });

  group('voice search screen', () {
    late FakeVoice voice;

    setUp(() {
      rootBundle.clear();
      globals.AyaTextList = ayat;
      voice = FakeVoice();
      voiceInputFactory = () => voice;
    });
    tearDown(() => voiceInputFactory = SpeechToTextVoiceInput.new);

    Future<Harness> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final h = Harness({
        'voiceSearch': (_) => const VoiceSearch(),
        'subPage': (c) => Text('sub:${(ModalRoute.of(c)!.settings.arguments as globals.AyaSoraNumber).sora}'
            ':${(ModalRoute.of(c)!.settings.arguments as globals.AyaSoraNumber).aya}'),
      });
      await tester.pumpWidget(h.app);
      await h.open(tester, 'voiceSearch');
      await waitFor(tester, find.text('اضغط وتحدث'));
      return h;
    }

    testWidgets('saying an ayah lists sura, ayah number and snippet; tapping opens it',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      expect(find.text('جارٍ الاستماع… اضغط للإيقاف'), findsOneWidget);

      voice.onWords!('الحمد لله', false);
      await tester.pump();
      expect(find.text('الحمد لله'), findsOneWidget); // shown in the box
      voice.onWords!('الحمد لله رب العالمين', true);
      await tester.pumpAndSettle();

      expect(find.text('$fatiha — آية 2'), findsOneWidget);
      expect(find.textContaining('الحمد لله رب العالمين'), findsWidgets);
      expect(find.textContaining('عدد النتائج'), findsOneWidget);

      await tester.tap(find.text('$fatiha — آية 2'));
      await tester.pumpAndSettle();
      expect(find.text('sub:001:002'), findsOneWidget);
      expect(voice.cancels, greaterThan(0));
    });

    testWidgets('search runs when listening ends, with no search button pressed',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      // The recogniser never marks the words final, it just stops.
      voice.onWords!('الحمد لله رب العالمين', false);
      await tester.pump();
      expect(find.text('$fatiha — آية 2'), findsNothing);
      voice.onListening!(false);
      await tester.pumpAndSettle();
      expect(find.text('$fatiha — آية 2'), findsOneWidget);
    });

    testWidgets('final words and the stop that follows search only once',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onWords!('سورة الإخلاص', true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('$ikhlas — آية 1'));
      await tester.pumpAndSettle();
      expect(find.text('sub:112:001'), findsOneWidget);
    });

    testWidgets('saying a sura name lists its ayat', (tester) async {
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onWords!('سورة الإخلاص', true);
      await tester.pumpAndSettle();
      expect(find.textContaining('سورة $ikhlas، 4 آية'), findsOneWidget);
      expect(find.text('$ikhlas — آية 1'), findsOneWidget);
      expect(find.text('$ikhlas — آية 4'), findsOneWidget);
    });

    testWidgets('typing works without a microphone', (tester) async {
      voice.allow = false;
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      expect(find.textContaining('تعذر استخدام الميكروفون'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'الناس');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('$nas — آية 1'), findsOneWidget);
    });

    testWidgets('a phone with no recogniser is told what to install', (tester) async {
      voice
        ..allow = false
        ..whyNot = VoiceProblem.noRecognizer;
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      expect(find.textContaining('لا توجد خدمة للتعرف على الكلام'), findsOneWidget);
      expect(find.textContaining('تعذر استخدام الميكروفون'), findsNothing);
      expect(find.text('فتح إعدادات التطبيق'), findsNothing);
    });

    testWidgets('a refused-for-good permission offers the settings page', (tester) async {
      voice
        ..allow = false
        ..whyNot = VoiceProblem.permissionBlocked;
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      expect(find.textContaining('إذن الميكروفون مرفوض'), findsOneWidget);
      expect(find.text('فتح إعدادات التطبيق'), findsOneWidget);
    });

    testWidgets('a refused permission asks again on the next tap', (tester) async {
      voice
        ..allow = false
        ..whyNot = VoiceProblem.permissionDenied;
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      expect(find.textContaining('لم يُسمح للتطبيق باستخدام الميكروفون'), findsOneWidget);
      expect(find.text('فتح إعدادات التطبيق'), findsNothing);

      voice
        ..allow = true
        ..whyNot = null;
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      expect(find.text('جارٍ الاستماع… اضغط للإيقاف'), findsOneWidget);
    });

    testWidgets('listening that ends with nothing heard says so', (tester) async {
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onListening!(false); // end of speech, nothing was said
      await tester.pump();
      expect(find.textContaining('لم أسمع شيئًا'), findsNothing); // still waiting
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining('لم أسمع شيئًا'), findsOneWidget);
    });

    testWidgets('words that arrive after "listening ended" cancel "nothing heard"',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onListening!(false);
      await tester.pump(const Duration(seconds: 1));
      voice.onWords!('سورة الإخلاص', true);
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining('لم أسمع شيئًا'), findsNothing);
      expect(find.text('$ikhlas — آية 1'), findsOneWidget);
    });

    testWidgets('an empty final result after good words keeps the results',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onWords!('سورة الإخلاص', false);
      voice.onListening!(false); // searches the words by itself
      await tester.pump();
      voice.onWords!('', true); // the recogniser's empty final result
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining('لم أسمع شيئًا'), findsNothing);
      expect(find.text('$ikhlas — آية 1'), findsOneWidget);
      expect(find.text('سورة الإخلاص'), findsOneWidget); // still in the box
    });

    testWidgets('nothing heard clears the old results instead of contradicting them',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onWords!('سورة الإخلاص', true);
      await tester.pumpAndSettle();
      expect(find.text('$ikhlas — آية 1'), findsOneWidget);

      await tester.tap(find.text('جارٍ الاستماع… اضغط للإيقاف'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onListening!(false); // second try: silence
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining('لم أسمع شيئًا'), findsOneWidget);
      expect(find.text('$ikhlas — آية 1'), findsNothing);
    });

    testWidgets('network and busy errors say what to do', (tester) async {
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onProblem!(VoiceProblem.network);
      await tester.pumpAndSettle();
      expect(find.textContaining('اتصالًا جيدًا بالإنترنت'), findsOneWidget);
      voice.onProblem!(VoiceProblem.audio);
      await tester.pumpAndSettle();
      expect(find.textContaining('يستخدمه تطبيق آخر'), findsOneWidget);
    });

    testWidgets('no results and recogniser errors are reported in words', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField), 'زززززز');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.textContaining('لا توجد نتائج'), findsOneWidget);

      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onProblem!(VoiceProblem.noSpeech);
      await tester.pumpAndSettle();
      expect(find.textContaining('لم أسمع شيئًا'), findsOneWidget);
      expect(find.text('اضغط وتحدث'), findsOneWidget);
    });

    testWidgets('does not overflow at 3x text size', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 3.0;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await open(tester);
      await tester.enterText(find.byType(TextField), 'سورة الفاتحة');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('$fatiha — آية 1'), findsOneWidget);
    });

    testWidgets('a late "no match" error after good words is ignored', (tester) async {
      await open(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onWords!('سورة الفلق', true);
      voice.onProblem!(VoiceProblem.noMatch);
      await tester.pumpAndSettle();
      expect(find.text('$falaq — آية 1'), findsOneWidget);
      expect(find.textContaining('لم أفهم'), findsNothing);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tayseer_insight/audioPlayerQuraat.dart';
import 'package:tayseer_insight/screens/farshiat.dart';
import 'package:tayseer_insight/services/farshiat_db.dart';
import 'package:tayseer_insight/services/voice_input.dart';

import 'fakes/fake_audio_engine.dart';
import 'support/fake_farshiat.dart';
import 'support/harness.dart';

class _FakeVoice implements VoiceInput {
  void Function(bool)? onListening;
  void Function(String, bool)? onWords;

  @override
  Future<bool> initialize({
    required void Function(VoiceProblem problem) onProblem,
    required void Function(bool listening) onListening,
  }) async {
    this.onListening = onListening;
    return true;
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
  Future<void> cancel() async {}
}

void main() {
  late FakeAudioEngine engine;
  late _FakeVoice voice;

  setUp(() {
    farshiatRepositoryFactory = FakeFarshiatRepository.new;
    engine = FakeAudioEngine(duration: const Duration(seconds: 5));
    audioPlayerQuraat.engineFactory = () => engine;
    voice = _FakeVoice();
    voiceInputFactory = () => voice;
  });
  tearDown(() {
    farshiatRepositoryFactory = SqliteFarshiatRepository.new;
    voiceInputFactory = SpeechToTextVoiceInput.new;
  });

  Future<Harness> openSearch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final h = Harness({
      'farshiat': (_) => const FarshiatSearch(),
      'farshiatDetails': (_) => const FarshiatDetails(),
    });
    await tester.pumpWidget(h.app);
    await h.open(tester, 'farshiat');
    await waitFor(tester, find.text('اضغط وتحدث'));
    return h;
  }

  group('search', () {
    testWidgets('lists nothing until letters are typed, then narrows as they come',
        (tester) async {
      await openSearch(tester);
      expect(find.text('رضوان'), findsNothing);
      expect(find.textContaining('قل الكلمة الفرشية'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'ر');
      await tester.pump();
      expect(find.text('رضوان'), findsOneWidget);
      expect(find.text('الصراط'), findsOneWidget); // contains a ra
      expect(find.textContaining('عدد النتائج'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'رض');
      await tester.pump();
      expect(find.text('رضوان'), findsOneWidget);
      expect(find.text('الصراط'), findsNothing);
      expect(find.text('فرشية واحدة. اخترها'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'ززز');
      await tester.pump();
      expect(find.textContaining('لا توجد فرشية تطابق'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(find.text('رضوان'), findsNothing);
    });

    testWidgets('speaking narrows the list while the words come, with no button',
        (tester) async {
      await openSearch(tester);
      await tester.tap(find.text('اضغط وتحدث'));
      await tester.pumpAndSettle();
      voice.onWords!('محصنات', false);
      await tester.pump();
      expect(find.text('المحصنات، محصنات'), findsOneWidget);
      expect(find.text('رضوان'), findsNothing);
      expect(find.byType(TextField).evaluate().isNotEmpty, isTrue);
      expect(find.text('محصنات'), findsOneWidget); // in the text box
    });

    testWidgets('choosing a farsh opens its details', (tester) async {
      await openSearch(tester);
      await tester.enterText(find.byType(TextField), 'رضوان');
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'رضوان'));
      await tester.pumpAndSettle();
      expect(find.textContaining('دليل الشاطبية'), findsOneWidget);
    });
  });

  group('details', () {
    Future<void> openDetails(WidgetTester tester, int id) async {
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final h = Harness({'farshiatDetails': (_) => const FarshiatDetails()});
      await tester.pumpWidget(h.app);
      await h.open(tester, 'farshiatDetails', arguments: FarshiatArgs(id));
      await waitFor(tester, find.textContaining('كيفية قراءته'));
    }

    testWidgets('paragraphs come in the order: dalil, exception, then each reading',
        (tester) async {
      await openDetails(tester, 1);
      final order = [
        find.textContaining('دليل الشاطبية: البيت 548'),
        find.textContaining('دليل الدرة: البيت 12'),
        find.textContaining('الاستثناء: في سورة المائدة'),
        find.textContaining('الوجه الأول. الرواة: نافع'),
        find.textContaining('كيفية قراءته: «رِضوان»، بكسر الراء'),
        find.text('استماع إلى الوجه الأول'),
        find.textContaining('الوجه الثاني. الرواة: شعبة عن عاصم'),
        find.textContaining('كيفية قراءته: «رُضوان»، بضم الراء'),
      ];
      var last = -1.0;
      for (final f in order) {
        expect(f, findsOneWidget, reason: '$f');
        final y = tester.getTopLeft(f).dy;
        expect(y, greaterThan(last), reason: 'order of $f');
        last = y;
      }
      // The title of the screen is the farsh.
      expect(find.text('رضوان'), findsWidgets);
    });

    testWidgets('a reading with no recording has no listen button', (tester) async {
      await openDetails(tester, 1);
      expect(find.text('استماع إلى الوجه الأول'), findsOneWidget);
      expect(find.text('استماع إلى الوجه الثاني'), findsNothing);
    });

    testWidgets('missing dalil and exceptions are simply left out', (tester) async {
      await openDetails(tester, 3);
      expect(find.textContaining('دليل'), findsNothing);
      expect(find.textContaining('الاستثناء'), findsNothing);
      expect(find.textContaining('الوجه الأول. الرواة'), findsOneWidget);
    });

    testWidgets('without a rule for the whole Quran: places, then readings, no "استثناء"',
        (tester) async {
      await openDetails(tester, 4);
      expect(find.textContaining('الاستثناء'), findsNothing);
      final order = [
        find.textContaining('الحالة الأولى. الموضع: سورة الفاتحة، الآية 4'),
        find.textContaining('الوجه الأول. الرواة: عاصم'),
        find.textContaining('الوجه الثاني. الرواة: نافع'),
        find.textContaining('الحالة الثانية. المواضع: سورة آل عمران، الآية 26؛ سورة الناس'),
        find.textContaining('الوجه الأول. الرواة: جميع القراء'),
      ];
      var last = -1.0;
      for (final f in order) {
        expect(f, findsOneWidget, reason: '$f');
        final y = tester.getTopLeft(f).dy;
        expect(y, greaterThan(last), reason: 'order of $f');
        last = y;
      }
    });

    testWidgets('listening plays that reading and the button then stops it',
        (tester) async {
      await openDetails(tester, 1);
      await tester.tap(find.text('استماع إلى الوجه الأول'));
      await tester.pumpAndSettle();
      expect(engine.loads.single.source, 'https://Awgoh.quraat.info/88.mp3');
      expect(find.text('إيقاف الاستماع'), findsOneWidget);

      await tester.tap(find.text('إيقاف الاستماع'));
      await tester.pumpAndSettle();
      expect(find.text('استماع إلى الوجه الأول'), findsOneWidget);
      expect(engine.calls, contains('stop'));
    });

    testWidgets('the details stay readable at large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await openDetails(tester, 1);
      expect(tester.takeException(), isNull);
    });
  });
}

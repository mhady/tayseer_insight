import 'support/sura_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/audioPlayerQuraat.dart';
import 'package:tayseer_insight/globals.dart' as globals;
import 'package:tayseer_insight/main.dart';
import 'package:tayseer_insight/services/connectivity.dart';
import 'package:tayseer_insight/services/favorites_store.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';
import 'package:tayseer_insight/widgets/app_back_button.dart';
import 'package:tayseer_insight/widgets/app_button.dart';
import 'package:tayseer_insight/widgets/app_dialog.dart';
import 'package:tayseer_insight/widgets/app_scaffold.dart';
import 'package:tayseer_insight/widgets/loading_view.dart';

import 'fakes/fake_audio_engine.dart';
import 'support/harness.dart' show waitFor;

Widget _wrap(Widget child, {double textScale = 1.0}) {
  return MaterialApp(
    locale: const Locale('ar'),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: Directionality(textDirection: TextDirection.rtl, child: child!),
    ),
    home: child,
  );
}

/// Boots the app and waits (in real time) for Home to finish loading its
/// bundled JSON, which `pumpAndSettle` alone does not wait for.
Future<void> _pumpApp(WidgetTester tester) async {
  await tester.pumpWidget(const TayseerApp());
  for (var i = 0; i < 100; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    if (find.text('المفضلات').evaluate().isNotEmpty) break;
  }
  await tester.pumpAndSettle();
  expect(find.text('المفضلات'), findsOneWidget, reason: 'Home did not finish loading');
}

late FakeAudioEngine engine;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // Offline: Home shows the sura groups (online it shows voice search).
    Connectivity.checker = () async => false;
    // flutter_test stalls repeated asset loads in later tests unless the
    // bundle's cache is cleared between tests.
    rootBundle.clear();
    engine = FakeAudioEngine();
    audioPlayerQuraat.engineFactory = () => engine;
  });

  group('shared widgets', () {
    testWidgets('AppBackButton is a real button, labelled, >= 48dp', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(const Scaffold(body: Center(child: AppBackButton()))));

      expect(find.bySemanticsLabel('الرجوع'), findsOneWidget);
      final size = tester.getSize(find.byType(TextButton));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(
        tester.getSemantics(find.byType(TextButton)),
        matchesSemantics(
          label: 'الرجوع',
          isButton: true,
          isEnabled: true,
          isFocusable: true,
          hasEnabledState: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('AppButton uses semanticLabel for speech but shows its label', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(Scaffold(
        body: AppButton(label: 'الفاتحة', semanticLabel: 'سورة الفاتحة', onPressed: () {}),
      )));
      expect(find.text('الفاتحة'), findsOneWidget);
      expect(find.bySemanticsLabel('سورة الفاتحة'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('AppScaffold screen meets Android tap-target and label guidelines',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(AppScaffold(
        title: 'اختبار',
        body: Center(child: AppButton(label: 'زر', onPressed: () {})),
        bottomBar: AppBottomBar(children: [
          AppButton(label: 'أ', minHeight: 70, onPressed: () {}),
          AppButton(label: 'ب', minHeight: 70, onPressed: () {}),
        ]),
      )));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    testWidgets('AppButtonWrap uses 2 columns normally and 1 at large text', (tester) async {
      Widget build(double scale) => _wrap(
            Scaffold(
              body: AppButtonWrap(children: [
                AppButton(label: 'أ', onPressed: () {}),
                AppButton(label: 'ب', onPressed: () {}),
              ]),
            ),
            textScale: scale,
          );
      await tester.pumpWidget(build(1.0));
      final a1 = tester.getTopLeft(find.text('أ'));
      final b1 = tester.getTopLeft(find.text('ب'));
      expect(a1.dy, b1.dy, reason: 'same row at normal size');

      await tester.pumpWidget(build(2.0));
      final a2 = tester.getTopLeft(find.text('أ'));
      final b2 = tester.getTopLeft(find.text('ب'));
      expect(b2.dy, greaterThan(a2.dy), reason: 'stacked at 200% text');
    });

    testWidgets('LoadingView announces a live region and hides the GIF', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(const LoadingView()));
      expect(find.text('جاري التحميل'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('جاري التحميل')),
        matchesSemantics(label: 'جاري التحميل', isLiveRegion: true),
      );
      handle.dispose();
    });

    testWidgets('ErrorView offers a working retry button', (tester) async {
      var retried = 0;
      await tester.pumpWidget(_wrap(ErrorView(onRetry: () => retried++)));
      await tester.tap(find.text('إعادة المحاولة'));
      expect(retried, 1);
    });

    testWidgets('text dialog copies inline instead of opening a second dialog',
        (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      final controller = TextEditingController(text: 'نص تجريبي');
      late BuildContext ctx;
      await tester.pumpWidget(_wrap(Builder(builder: (context) {
        ctx = context;
        return const Scaffold();
      })));
      showTextActionsDialog(ctx, title: 'التفسير', source: controller);
      await tester.pumpAndSettle();

      expect(find.text('التفسير'), findsOneWidget);
      expect(find.text('نص تجريبي'), findsOneWidget);
      expect(find.text('تم النسخ'), findsNothing);

      await tester.tap(find.text('نسخ'));
      await tester.pumpAndSettle();

      expect(copied, ['نص تجريبي']);
      expect(find.text('تم النسخ'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget, reason: 'no nested dialog');

      // Text that finishes loading later still shows up.
      controller.text = 'نص محدّث';
      await tester.pump();
      expect(find.text('نص محدّث'), findsOneWidget);

      await tester.tap(find.text('خروج'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('FavoritesStore', () {
    test('round-trips and keeps the existing storage format', () async {
      SharedPreferences.setMockInitialValues({
        'favorite2': ['2', '255', 'البقرة(255) الله لا إله'],
      });
      var entries = await FavoritesStore.load();
      expect(entries[0], isNull);
      expect(entries[1]!.sora, 2);
      expect(entries[1]!.aya, 255);
      expect(FavoritesStore.labelFor(entries, 0), 'المفضلة الأولى');
      expect(FavoritesStore.labelFor(entries, 1), 'البقرة(255) الله لا إله');

      await FavoritesStore.save(4, sora: 36, aya: 1, label: 'يس(1) يس');
      entries = await FavoritesStore.load();
      expect(entries[4]!.label, 'يس(1) يس');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('favorite5'), ['36', '1', 'يس(1) يس']);
    });

    test('ignores corrupt entries instead of crashing', () async {
      SharedPreferences.setMockInitialValues({
        'favorite1': ['x'],
        'favorite3': ['a', 'b', 'c'],
      });
      final entries = await FavoritesStore.load();
      expect(entries[0], isNull);
      expect(entries[2], isNull);
    });
  });

  // NOTE: everything that boots the real Home screen lives in ONE test on
  // purpose. Home loads a ~4.5 MB bundled JSON via rootBundle, and under
  // flutter_test a second large-asset load in the same process never
  // completes (reproducible with a bare `rootBundle.loadString`, unrelated to
  // app code). Booting once avoids that harness quirk.
  testWidgets('app: RTL, Home content, large text, Favorites and back navigation',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'favorite1': ['2', '255', 'البقرة(255) الله لا إله'],
      'shawahed_setting': [
        '{"type":"twgeh","value":"توجيهات","selected":"false"}',
      ],
    });
    globals.myshawahed.clear();
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await _pumpApp(tester);

    // --- saved settings are restored on startup (they never were) ---
    expect(globals.myshawahed.firstWhere((e) => e['type'] == 'twgeh')['selected'], 'false');
    expect(globals.myshawahed.firstWhere((e) => e['type'] == 'elsab3')['selected'], 'true');

    // --- Arabic / right-to-left ---
    final context = tester.element(find.byType(Scaffold).first);
    expect(Directionality.of(context), TextDirection.rtl);
    expect(Localizations.localeOf(context).languageCode, 'ar');

    // --- Home content and spoken labels ---
    expect(find.byType(ElevatedButton), findsNWidgets(1 + 12 + 6)); // search + 12 groups + 6 nav
    expect(find.bySemanticsLabel('البحث الصوتي. قل اسم سورة أو جزءًا من آية'), findsOneWidget);
    expect(find.bySemanticsLabel('من سورة $fatiha إلى سورة $anfal'), findsOneWidget);
    expect(find.bySemanticsLabel('من سورة العَصْر إلى سورة $nas'), findsOneWidget);
    expect(find.text('الخدمات'), findsOneWidget);
    expect(find.text('التقدمات'), findsOneWidget);
    // First group (after the search button) sits on the right in RTL.
    expect(tester.getTopRight(find.byType(ElevatedButton).at(1)).dx,
        greaterThan(tester.getTopRight(find.byType(ElevatedButton).at(2)).dx));

    // --- Every screen survives large system text without overflow ---
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    for (final scale in [1.0, 1.5, 2.0, 3.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Home overflow at ${scale}x');
      expect(find.text('المفضلات'), findsOneWidget);
      for (final route in ['settings', 'favorites']) {
        navigator.pushNamed(route);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$route overflow at ${scale}x');
        expect(find.text('الرجوع'), findsOneWidget, reason: 'back button at ${scale}x');
        final back = tester.getSize(find.widgetWithText(TextButton, 'الرجوع'));
        expect(back.height, greaterThanOrEqualTo(48));
        navigator.pop();
        await tester.pumpAndSettle();
      }
    }
    tester.platformDispatcher.clearAllTestValues();
    await tester.pumpAndSettle();

    // --- Favorites: saved + empty slots, back returns Home ---
    await tester.tap(find.text('المفضلات'));
    await tester.pumpAndSettle();
    // A favourite saved as plain text is shown with vowels.
    expect(find.text(await baqara255Label()), findsOneWidget);
    expect(find.text('المفضلة الثانية'), findsOneWidget);
    expect(find.text('المفضلة الخامسة'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    await tester.tap(find.text('الرجوع'));
    await tester.pumpAndSettle();
    expect(find.text('تيسير القراءات'), findsOneWidget);

    // --- Open Al-Fatiha, ayah 7 (the LAST ayah) ---
    await tester.tap(find.bySemanticsLabel('من سورة $fatiha إلى سورة $anfal'));
    await tester.pumpAndSettle();
    await waitFor(tester, find.text(fatiha));
    await tester.tap(find.text(fatiha));
    await tester.pumpAndSettle();
    expect(find.text('رقم الآية (من 1 إلى 7)'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '٧'); // Arabic-Indic digit
    await tester.tap(find.text('ذهاب'));
    await tester.pumpAndSettle();
    await waitFor(tester, find.text('سورة $fatiha، الآية 7 من 7'));
    expect(tester.takeException(), isNull);

    // Next on the last ayah: stays put and does not crash (it used to throw).
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    expect(find.text('سورة $fatiha، الآية 7 من 7'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Previous moves one back...
    await tester.tap(find.text('السابق'));
    await waitFor(tester, find.text('سورة $fatiha، الآية 6 من 7'));

    // ...and rapid taps are queued; the newest target wins and nothing mixes.
    await tester.tap(find.text('السابق'));
    await tester.tap(find.text('السابق'));
    await tester.tap(find.text('السابق'));
    await waitFor(tester, find.text('سورة $fatiha، الآية 3 من 7'));
    expect(tester.takeException(), isNull);

    // Previous on the first ayah: stays put and does not crash.
    await tester.tap(find.text('السابق'));
    await waitFor(tester, find.text('سورة $fatiha، الآية 2 من 7'));
    await tester.tap(find.text('السابق'));
    await waitFor(tester, find.text('سورة $fatiha، الآية 1 من 7'));
    await tester.tap(find.text('السابق'));
    await tester.pumpAndSettle();
    expect(find.text('سورة $fatiha، الآية 1 من 7'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Text dialog opens with the ayah and closes again.
    await tester.tap(find.text('نص الآية'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    // The ayah is shown (and read) with full vowels.
    final voweled = (await VoweledQuran.load()).ayaText(1, 1)!;
    expect(voweled, contains('َ')); // has a fatha
    expect(find.text(voweled), findsOneWidget);
    await tester.tap(find.text('خروج'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    // --- Favorites: pick a slot, confirm before replacing, empty slots save directly ---
    Future<List<String>?> favorite(int n) async =>
        (await SharedPreferences.getInstance()).getStringList('favorite$n');
    await tester.ensureVisible(find.text('إضافة إلى المفضلات'));
    await tester.pump();
    await tester.tap(find.text('إضافة إلى المفضلات'));
    await waitFor(tester, find.text('من فضلك اختر المفضلة'));
    // Slot 1 already holds something: it asks first, and Cancel changes nothing.
    await tester.tap(find.text(await baqara255Label()));
    await tester.pumpAndSettle();
    expect(find.text('استبدال المفضلة؟'), findsOneWidget);
    expect(find.textContaining('(255)'), findsWidgets);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect((await favorite(1))![2], 'البقرة(255) الله لا إله');
    expect(find.text('من فضلك اختر المفضلة'), findsOneWidget, reason: 'picker stays open');
    // Replace: saved with sura 1 / aya 1, picker closes.
    await tester.tap(find.text(await baqara255Label()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('استبدال'));
    await tester.pumpAndSettle();
    final replaced = (await favorite(1))!;
    expect(replaced.sublist(0, 2), ['1', '1']);
    expect(replaced[2], startsWith('$fatiha(1)'));
    expect(find.text('من فضلك اختر المفضلة'), findsNothing);
    // An empty slot is saved straight away, without a confirmation.
    await tester.tap(find.text('إضافة إلى المفضلات'));
    await waitFor(tester, find.text('المفضلة الثانية'));
    await tester.tap(find.text('المفضلة الثانية'));
    await tester.pumpAndSettle();
    expect(find.text('استبدال المفضلة؟'), findsNothing);
    expect((await favorite(2))!.sublist(0, 2), ['1', '1']);

    // --- Real playback through the (fake) engine ---
    await tester.ensureVisible(find.text('تشغيل')); // the favorites steps scrolled down
    await tester.pump();
    await tester.tap(find.text('تشغيل'));
    await waitFor(tester, find.text('إيقاف مؤقت'));
    expect(engine.loads.single.source, 'https://sound.quraat.info/ATolbaHfs/S001/S001A001.mp3');
    expect(engine.loads.single.title, 'سورة $fatiha، الآية 1');
    expect(engine.count('play'), 1);

    // The notification / a phone call pauses audio -> the screen follows.
    engine.emitSystemPause();
    await tester.pump();
    await tester.pump();
    expect(find.text('تشغيل'), findsOneWidget);
    // ...and Play resumes the same track without reloading it.
    await tester.tap(find.text('تشغيل'));
    await tester.pump();
    expect(find.text('إيقاف مؤقت'), findsOneWidget);
    expect(engine.loads.length, 1);

    // --- Continuous listening is a real on/off switch ---
    await tester.ensureVisible(find.text('استماع متواصل'));
    await tester.pump();
    await tester.tap(find.text('استماع متواصل'));
    await tester.pump();
    expect(find.text('إيقاف الاستماع المتواصل'), findsOneWidget);

    // When an ayah finishes, the next one is loaded and played by itself...
    engine.emitComplete();
    await waitFor(tester, find.text('سورة $fatiha، الآية 2 من 7'));
    await waitFor(tester, find.text('إيقاف مؤقت'));
    expect(engine.loads.last.source, 'https://sound.quraat.info/ATolbaHfs/S001/S001A002.mp3');
    expect(engine.loads.last.title, 'سورة $fatiha، الآية 2');

    // ...up to the end of the sura, where it switches itself off.
    for (var aya = 3; aya <= 7; aya++) {
      engine.emitComplete();
      await waitFor(tester, find.text('سورة $fatiha، الآية $aya من 7'));
    }
    engine.emitComplete();
    await waitFor(tester, find.text('استماع متواصل'));
    expect(find.text('سورة $fatiha، الآية 7 من 7'), findsOneWidget);
    expect(find.text('إيقاف الاستماع المتواصل'), findsNothing);
    expect(tester.takeException(), isNull);

    // Turn it on and off by hand.
    await tester.ensureVisible(find.text('استماع متواصل'));
    await tester.pump();
    await tester.tap(find.text('استماع متواصل'));
    await tester.pump();
    expect(find.text('إيقاف الاستماع المتواصل'), findsOneWidget);
    await tester.ensureVisible(find.text('إيقاف الاستماع المتواصل'));
    await tester.pump();
    await tester.tap(find.text('إيقاف الاستماع المتواصل'));
    await tester.pump();
    expect(find.text('استماع متواصل'), findsOneWidget);

    // --- A reader for THIS ayah only ---
    expect(find.text('تغيير القارئ لهذه الآية'), findsOneWidget);
    await tester.ensureVisible(find.text('تغيير القارئ لهذه الآية'));
    await tester.pump();
    await tester.tap(find.text('تغيير القارئ لهذه الآية'));
    await waitFor(tester, find.text('اختر القارئ لهذه الآية فقط'));
    expect(find.textContaining('القارئ الحالي: أحمد طلبة - رواية حفص'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    final loadsBefore = engine.loads.length;
    await tester.tap(find.text('تغيير القارئ لهذه الآية'));
    await waitFor(tester, find.text('اختر القارئ لهذه الآية فقط'));
    final saleh = find.text('صالح عبدالمقصودصالح - بيان جمع الصغرى - المصحف كاملا');
    await tester.ensureVisible(saleh);
    await tester.pump();
    await tester.tap(saleh);
    await tester.pumpAndSettle();
    expect(find.text('اختر القارئ لهذه الآية فقط'), findsNothing);
    // The new address is prepared in the background.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    await tester.ensureVisible(find.text('تشغيل'));
    await tester.pump();
    await tester.tap(find.text('تشغيل'));
    await waitFor(tester, find.text('إيقاف مؤقت'));
    expect(engine.loads.length, greaterThan(loadsBefore));
    expect(engine.loads.last.source, contains('/Saleh/S001/S001A007.mp3'));
    // Moving to another ayah brings back the reader of the settings.
    await tester.ensureVisible(find.text('السابق'));
    await tester.pump();
    await tester.tap(find.text('السابق'));
    await waitFor(tester, find.text('سورة $fatiha، الآية 6 من 7'));
    await tester.ensureVisible(find.text('تشغيل'));
    await tester.pump();
    await tester.tap(find.text('تشغيل'));
    await waitFor(tester, find.text('إيقاف مؤقت'));
    expect(engine.loads.last.source, contains('/ATolbaHfs/S001/S001A006.mp3'));
    await tester.tap(find.text('إيقاف مؤقت'));
    await tester.pump();

    // --- The real ayah screen stays usable at large system text sizes ---
    for (final scale in [2.0, 3.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'ayah screen overflow at ${scale}x');
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    tester.platformDispatcher.clearAllTestValues();
    await tester.pumpAndSettle();

    // Leaving the screen stops the audio and releases the engine.
    final stopsBefore = engine.count('stop');

    // Back to the sura list, forward again, then Home clears the history.
    await tester.tap(find.text('الرجوع'));
    await tester.pumpAndSettle();
    expect(engine.count('stop'), greaterThan(stopsBefore));
    expect(engine.disposed, isTrue, reason: 'the screen released its audio engine');
    expect(find.text('$fatiha الى $anfal'), findsOneWidget);
    await tester.tap(find.text('الرئيسية'));
    await waitFor(tester, find.text('المفضلات'));
    expect(find.text('الرجوع'), findsNothing, reason: 'Home is the only route left');
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}

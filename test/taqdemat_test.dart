import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/audioPlayerQuraat.dart';
import 'package:tayseer_insight/screens/taqdemat.dart';
import 'package:tayseer_insight/services/taqdemat_store.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';

import 'fakes/fake_audio_engine.dart';
import 'support/harness.dart';

Map<String, Object> _entry(int aya, String type, {int sura = 2}) => {
      'sura_order': sura,
      'sura_name': 'البقرة',
      'aya_number': aya,
      'ayahtext': 'نص',
      'mp3': 'S${'$sura'.padLeft(3, '0')}A${'$aya'.padLeft(3, '0')}I.mp3',
      'type': type,
      'active': 1,
    };

final _three = jsonEncode([_entry(6, 'B'), _entry(7, 'S'), _entry(8, 'K')]);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'taqdemat_json': _three});
    TaqdematStore.resetForTest();
    rootBundle.clear();
  });

  group('the list', () {
    test('the bundled copy is readable and every entry has a recording', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final items = await TaqdematStore.items();
      expect(items.length, greaterThan(400));
      expect(items.first.soghraUrl, 'https://addons.quraat.info/S002A001I.mp3');
      expect(items.first.kobraUrl, 'https://addonk.quraat.info/S002A001I.mp3');
    });

    test('a newer server file (intro_index=[...]) replaces the stored one', () async {
      final client = MockClient((_) async =>
          http.Response.bytes(utf8.encode('intro_index=${jsonEncode([_entry(9, 'S')])}'), 200));
      expect(await TaqdematStore.refresh(client: client), isTrue);
      TaqdematStore.resetForTest();
      expect((await TaqdematStore.items()).single.aya, 9);
    });

    test('an unusable server answer keeps the current copy', () async {
      for (final response in [
        http.Response('<html></html>', 200),
        http.Response('intro_index=[{"x":1}]', 200),
        http.Response('gone', 404),
      ]) {
        expect(await TaqdematStore.refresh(client: MockClient((_) async => response)), isFalse);
        TaqdematStore.resetForTest();
        expect(await TaqdematStore.items(), hasLength(3));
      }
    });
  });

  group('the screen', () {
    late FakeAudioEngine engine;

    setUp(() {
      engine = FakeAudioEngine(duration: const Duration(minutes: 3));
      audioPlayerQuraat.engineFactory = () => engine;
    });

    Future<Harness> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final h = Harness({'taqdemat': (_) => const Taqdemat()});
      await tester.pumpWidget(h.app);
      await h.open(tester, 'taqdemat');
      await waitFor(tester, find.byType(Card));
      return h;
    }

    testWidgets('B has both buttons, S only the short, K only the long', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      List<int> buttons(String label) => [
            for (var row = 0; row < 3; row++)
              find
                  .descendant(
                    of: find.byType(Card).at(row),
                    matching: find.widgetWithText(ElevatedButton, label),
                  )
                  .evaluate()
                  .length,
          ];
      expect(buttons('الصغرى'), [1, 1, 0]);
      expect(buttons('الكبرى'), [1, 0, 1]);

      // The missing one says so, and is not offered as a button.
      for (final (shown, spoken) in [
        ('الكبرى غير متوفرة', 'التقدمة الكبرى'),
        ('الصغرى غير متوفرة', 'التقدمة الصغرى'),
      ]) {
        final node = tester.getSemantics(find.text(shown));
        expect(node.label, allOf(startsWith(spoken), endsWith('غير متوفرة')));
        expect(node.flagsCollection.isButton, isFalse);
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
      }
      semantics.dispose();
    });

    for (final (label, host) in [('الصغرى', 'addons'), ('الكبرى', 'addonk')]) {
      testWidgets('$label plays from $host, pauses, and خروج stops it', (tester) async {
        await open(tester);
        await tester.tap(find.text(label).first);
        await tester.pumpAndSettle();

        expect(engine.loads.single.source, 'https://$host.quraat.info/S002A006I.mp3');
        expect(engine.playing, isTrue);

        await tester.tap(find.text('إيقاف مؤقت'));
        await tester.pumpAndSettle();
        expect(engine.playing, isFalse);
        await tester.tap(find.text('تشغيل'));
        await tester.pumpAndSettle();
        expect(engine.playing, isTrue);

        await tester.tap(find.text('خروج'));
        await tester.pumpAndSettle();
        expect(engine.playing, isFalse);
        expect(engine.disposed, isTrue);
        expect(find.byType(Card), findsNWidgets(3));
      });
    }

    testWidgets('starts with all; one sura can be chosen, and all again', (tester) async {
      SharedPreferences.setMockInitialValues({
        'taqdemat_json': jsonEncode([
          _entry(6, 'B'),
          _entry(7, 'S'),
          _entry(19, 'K', sura: 4),
        ]),
      });
      final h = await open(tester);
      final quran = (await tester.runAsync(VoweledQuran.load))!;
      final nisaa = quran.suraName(4)!;
      expect(find.text('كل التقدمات'), findsOneWidget);
      expect(find.byType(Card), findsNWidgets(3));

      await tester.tap(find.text('كل التقدمات'));
      await tester.pumpAndSettle();
      // Only suras that have a taqdema are offered.
      expect(find.text(quran.suraName(2)!), findsOneWidget);
      expect(find.text(quran.suraName(3)!), findsNothing);
      await tester.tap(find.text(nisaa));
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsOneWidget);
      expect(find.text('سورة $nisaa'), findsOneWidget);

      // Leaving the picker without choosing keeps the sura.
      await tester.tap(find.text('سورة $nisaa'));
      await tester.pumpAndSettle();
      await h.nav.maybePop();
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsOneWidget);

      await tester.tap(find.text('سورة $nisaa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('كل التقدمات'));
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNWidgets(3));
    });

    testWidgets('the system back button stops the sound too', (tester) async {
      final h = await open(tester);
      await tester.tap(find.text('الصغرى').first);
      await tester.pumpAndSettle();
      await h.nav.maybePop();
      await tester.pumpAndSettle();
      expect(engine.playing, isFalse);
      expect(engine.disposed, isTrue);
    });
  });
}

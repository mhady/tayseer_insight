import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/audioPlayerQuraat.dart';
import 'package:tayseer_insight/globals.dart' as globals;
import 'package:tayseer_insight/screens/extraspage.dart';
import 'package:tayseer_insight/screens/khatamat.dart';
import 'package:tayseer_insight/screens/qare2Settings.dart';
import 'package:tayseer_insight/screens/shwahedSettings.dart';
import 'package:tayseer_insight/screens/tafseer_settings.dart';
import 'package:tayseer_insight/services/remote_json.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';

import 'fakes/fake_audio_engine.dart';
import 'support/harness.dart';

late FakeAudioEngine engine;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    rootBundle.clear();
    engine = FakeAudioEngine(duration: const Duration(minutes: 3));
    audioPlayerQuraat.engineFactory = () => engine;
    httpClientFactory = () => fakeServer();
  });
  tearDown(() => httpClientFactory = http.Client.new);

  /// What the server calls the first recording of 'quotes.quraat.info', as the
  /// screens must show and read it: with vowels.
  Future<String> voweledQuote() async {
    final ayah = (await VoweledQuran.load()).ayaText(2, 7)!.split(' ');
    return '${ayah.take(6).join(' ')}...';
  }

  group('Khadamat (الخدمات)', () {
    Future<Harness> open(WidgetTester tester, {Object? arguments}) async {
      final h = Harness({'extras': (_) => const Extras()});
      await tester.pumpWidget(h.app);
      await h.open(tester, 'extras', arguments: arguments);
      await waitFor(tester, find.text('التقدمات الصغرى'));
      return h;
    }

    testWidgets('list → recordings → player, with title and notification metadata',
        (tester) async {
      await open(tester);
      expect(find.text('خدمة أخرى'), findsOneWidget);

      await tester.tap(find.text('التقدمات الصغرى'));
      await waitFor(tester, find.text('تقدمة الفاتحة'));
      expect(find.text('تقدمة البقرة'), findsOneWidget);

      await tester.tap(find.text('تقدمة البقرة'));
      await waitFor(tester, find.text('إيقاف مؤقت'));
      expect(engine.loads.single.source,
          'https://drive.google.com/uc?export=mp3&id=id2');
      expect(engine.loads.single.title, 'تقدمة البقرة');
      expect(engine.loads.single.subtitle, 'التقدمات الصغرى');
    });

    testWidgets('recordings named by their first ayah are shown and read with vowels',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('أوائل الآيات'));
      final quote = await voweledQuote();
      await waitFor(tester, find.text(quote));
      expect(find.text('ختم الله على قلوبهم وعلى سمعهم...'), findsNothing);
      // A title that is not a quote stays as it is.
      expect(find.text('الجزء الأول'), findsOneWidget);

      await tester.tap(find.text(quote));
      await waitFor(tester, find.text('إيقاف مؤقت'));
      expect(engine.loads.single.title, quote);
    });

    testWidgets('Next/Previous move through the recordings and announce at the ends',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('التقدمات الصغرى'));
      await waitFor(tester, find.text('تقدمة الفاتحة'));
      await tester.tap(find.text('تقدمة الفاتحة'));
      await waitFor(tester, find.text('إيقاف مؤقت'));

      // first item: Previous does nothing (and must not throw)
      await tester.tap(find.text('السابق'));
      await tester.pump();
      expect(engine.loads.length, 1);

      await tester.tap(find.text('التالي'));
      await waitFor(tester, find.text('تقدمة البقرة'));
      await tester.tap(find.text('التالي'));
      await waitFor(tester, find.text('تقدمة آل عمران'));
      expect(engine.loads.last.source, endsWith('id3'));

      // last item: Next used to throw RangeError
      await tester.tap(find.text('التالي'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(engine.loads.length, 3);
      expect(find.text('تقدمة آل عمران'), findsOneWidget);
    });

    testWidgets('back goes up one level at a time, then leaves; audio is released',
        (tester) async {
      final h = await open(tester);
      await tester.tap(find.text('التقدمات الصغرى'));
      await waitFor(tester, find.text('تقدمة الفاتحة'));
      await tester.tap(find.text('تقدمة الفاتحة'));
      await waitFor(tester, find.text('إيقاف مؤقت'));

      // The system back gesture behaves like the on-screen button.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('تقدمة البقرة'), findsOneWidget, reason: 'back to the recordings');
      expect(engine.count('stop'), greaterThanOrEqualTo(2));

      await tester.tap(find.text('الرجوع'));
      await tester.pumpAndSettle();
      expect(find.text('خدمة أخرى'), findsOneWidget, reason: 'back to the services');

      await tester.tap(find.text('الرجوع'));
      await tester.pumpAndSettle();
      expect(find.text('الرئيسية-stub'), findsOneWidget);
      expect(h.nav.canPop(), isFalse);
      expect(engine.disposed, isTrue);
    });

    testWidgets('opened from an ayah: plays that ayah\'s recording straight away',
        (tester) async {
      final args = globals.AyaSoraNumber(aya: '055', sora: '002')..Khadamat_fileType = 3;
      await open(tester, arguments: args);
      await waitFor(tester, find.text('إيقاف مؤقت'));

      expect(engine.loads.single.source, endsWith('id2'));
      expect(find.text('تقدمة البقرة'), findsOneWidget);

      // Back leaves to where the user came from.
      await tester.tap(find.text('الرجوع'));
      await tester.pumpAndSettle();
      expect(find.text('الرئيسية-stub'), findsOneWidget);
    });

    testWidgets('opened from an ayah with no recording: says so and shows the list',
        (tester) async {
      final args = globals.AyaSoraNumber(aya: '009', sora: '009')..Khadamat_fileType = 3;
      await open(tester, arguments: args);
      await waitFor(tester, find.text('تقدمة الفاتحة'));
      expect(engine.loads, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('Khatamat (الختمات)', () {
    Future<Harness> open(WidgetTester tester) async {
      final h = Harness({'khatamat': (_) => const Khatamat()});
      await tester.pumpWidget(h.app);
      await h.open(tester, 'khatamat');
      await waitFor(tester, find.text('ختمة مع بيانات'));
      return h;
    }

    testWidgets('reader and reviewer are shown in the list and on the player',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('ختمة مع بيانات'));
      await waitFor(tester, find.text('الجزء الأول'));
      expect(find.text('القارئ: أحمد - المراجع: علي'), findsOneWidget);
      expect(find.text('القارئ: محمد - المراجع: عمر'), findsOneWidget);

      await tester.tap(find.text('الجزء الثاني'));
      await waitFor(tester, find.text('إيقاف مؤقت'));
      // They were never visible on the player screen before.
      expect(find.text('القارئ: محمد'), findsOneWidget);
      expect(find.text('المراجع: عمر'), findsOneWidget);
      expect(engine.loads.single.title, 'الجزء الثاني');
      expect(engine.loads.single.source, endsWith('k1b'));

      await tester.tap(find.text('السابق'));
      await waitFor(tester, find.text('القارئ: أحمد'));
      expect(engine.loads.last.source, endsWith('k1a'));
    });

    testWidgets('recordings named by their first ayah are shown and read with vowels',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('ختمة بأوائل الآيات'));
      final quote = await voweledQuote();
      await waitFor(tester, find.text(quote));
      expect(find.text('ختم الله على قلوبهم وعلى سمعهم...'), findsNothing);
      expect(find.text('الجزء الأول'), findsOneWidget);

      await tester.tap(find.text(quote));
      await waitFor(tester, find.text('إيقاف مؤقت'));
      expect(engine.loads.single.title, quote);
    });

    testWidgets('a khatma without reader data shows plain titles', (tester) async {
      await open(tester);
      await tester.tap(find.text('ختمة بسيطة'));
      await waitFor(tester, find.text('الجزء الأول'));
      expect(find.textContaining('القارئ'), findsNothing);
    });

    testWidgets('a broken reader file falls back to the plain list', (tester) async {
      httpClientFactory = () => fakeServer(brokenReaderFile: true);
      await open(tester);
      await tester.tap(find.text('ختمة مع بيانات'));
      await waitFor(tester, find.text('الجزء الأول'));
      expect(find.textContaining('القارئ'), findsNothing);
      await tester.tap(find.text('الجزء الأول'));
      await waitFor(tester, find.text('إيقاف مؤقت'));
      expect(engine.loads.single.source, endsWith('plain1'));
    });

    testWidgets('leaving the screen stops and releases the audio', (tester) async {
      final h = await open(tester);
      await tester.tap(find.text('ختمة بسيطة'));
      await waitFor(tester, find.text('الجزء الأول'));
      await tester.tap(find.text('الجزء الأول'));
      await waitFor(tester, find.text('إيقاف مؤقت'));

      h.nav.pop();
      await tester.pumpAndSettle();
      expect(engine.disposed, isTrue);
    });
  });

  group('settings screens', () {
    testWidgets('choosing a reader saves it and closes the screen', (tester) async {
      globals.qre2Folder = 'ATolbaHfs';
      final h = Harness({'qare': (_) => Qare2Settings()});
      await tester.pumpWidget(h.app);
      await h.open(tester, 'qare');
      await waitFor(tester, find.byType(RadioListTile<String>));

      final radios = find.byType(RadioListTile<String>);
      expect(radios, findsWidgets);
      final second = tester.widget<RadioListTile<String>>(radios.at(1));
      await tester.tap(radios.at(1));
      await tester.pumpAndSettle();

      expect(globals.qre2Folder, second.value);
      expect((await SharedPreferences.getInstance()).getString('Qare2'), second.value);
      expect(find.text('الرئيسية-stub'), findsOneWidget);
    });

    testWidgets('choosing a tafseer saves it (it was never saved)', (tester) async {
      globals.tafseerFolder = 1;
      final h = Harness({'tafseer': (_) => TafseerSettings()});
      await tester.pumpWidget(h.app);
      await h.open(tester, 'tafseer');
      await waitFor(tester, find.byType(RadioListTile<String>));

      final radios = find.byType(RadioListTile<String>);
      final other = tester.widgetList<RadioListTile<String>>(radios).firstWhere(
          (r) => r.value != '1');
      await tester.tap(find.byWidget(other));
      await tester.pumpAndSettle();

      expect(globals.tafseerFolder, int.parse(other.value));
      expect((await SharedPreferences.getInstance()).getInt('tafseer_folder'),
          int.parse(other.value));
    });

    testWidgets('toggling a shawahed type saves the list', (tester) async {
      globals.myshawahed
        ..clear()
        ..addAll([
          {'type': 'elsab3', 'value': 'شواهد السبع', 'selected': 'true'},
          {'type': 'twgeh', 'value': 'توجيهات', 'selected': 'true'},
        ]);
      final h = Harness({'shwahed': (_) => ShwahedSettings()});
      await tester.pumpWidget(h.app);
      await h.open(tester, 'shwahed');

      await tester.tap(find.text('توجيهات'));
      await tester.pumpAndSettle();

      expect(globals.myshawahed.last['selected'], 'false');
      final saved = (await SharedPreferences.getInstance()).getStringList('shawahed_setting')!;
      expect(saved.map((e) => jsonDecode(e)['selected']).toList(), ['true', 'false']);
    });
  });
}

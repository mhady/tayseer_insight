import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/audioPlayerQuraat.dart';
import 'package:tayseer_insight/globals.dart' as globals;
import 'package:tayseer_insight/globals.dart' show AyaSoraNumber;
import 'package:tayseer_insight/screens/subpage.dart';
import 'package:tayseer_insight/services/remote_json.dart';
import 'package:tayseer_insight/screens/tashabohat.dart';
import 'package:tayseer_insight/services/tashaboh_store.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';

import 'fakes/fake_audio_engine.dart';
import 'support/harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    rootBundle.clear();
    SharedPreferences.setMockInitialValues({});
    TashabohStore.resetForTest();
    VoweledQuran.resetForTest();
  });

  testWidgets('shows the wording, hint, count and every ayah of the group', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final pushed = <String, Object?>{};
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const Scaffold(body: Text('home')),
      onGenerateRoute: (s) => MaterialPageRoute(
        settings: s,
        builder: (c) {
          if (s.name == 'tashabohat') return const Tashabohat();
          pushed[s.name!] = s.arguments;
          return Scaffold(body: Text('stub:${s.name}'));
        },
      ),
    ));

    navigatorKey.currentState!.pushNamed('tashabohat',
        arguments: const TashabohatArgs(sura: 23, aya: 32));
    await waitFor(tester, find.text('مالكم من إله غيره'));

    expect(find.text('المتشابهات (9)'), findsOneWidget);
    expect(find.textContaining('بالأعراف في 4 قصص'), findsOneWidget);
    expect(find.textContaining('الآية الحالية: المُؤْمِنُون 32'), findsOneWidget);
    expect(find.text('الأَعْرَاف 59'), findsOneWidget);
    expect(find.text('هُود 50'), findsOneWidget);
    // The ayah text is shown under its title, with vowels (so it is read right).
    expect(find.textContaining('لَقَدْ أَرْسَلْنَا نُوحًا'), findsWidgets);

    await tester.tap(find.text('هُود 50'));
    await tester.pumpAndSettle();
    final args = pushed['subPage'] as AyaSoraNumber;
    expect([args.sora, args.aya], ['011', '050']);
  });

  testWidgets('an ayah in two groups shows both, one after the other', (tester) async {
    tester.view.physicalSize = const Size(900, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final h = Harness({'tashabohat': (_) => const Tashabohat()});
    await tester.pumpWidget(h.app);
    await h.open(tester, 'tashabohat', arguments: const TashabohatArgs(sura: 5, aya: 40));
    await waitFor(tester, find.text('ألم تعلم أن'));

    final first = tester.getTopLeft(find.text('ألم تعلم أن')).dy;
    final second = tester.getTopLeft(find.text('يغفر لمن يشاء ويعذب من يشاء')).dy;
    expect(first, lessThan(second));
    expect(find.text('المتشابهات (4)'), findsOneWidget);
    expect(find.text('المتشابهات (6)'), findsOneWidget);
    // the current ayah is marked in each of its groups
    expect(find.textContaining('الآية الحالية: المَائِدَة 40'), findsNWidgets(2));
  });

  testWidgets('TalkBack: every ayah is its own named button, and no stray hints',
      (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final h = Harness({'tashabohat': (_) => const Tashabohat()});
    await tester.pumpWidget(h.app);
    await h.open(tester, 'tashabohat',
        arguments: const TashabohatArgs(sura: 23, aya: 32));
    await waitFor(tester, find.text('مالكم من إله غيره'));

    final labels = <String>[];
    final hints = <String>[];
    void walk(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (data.hint.isNotEmpty) hints.add(data.hint);
      if (data.flagsCollection.toStrings().contains('isButton') &&
          data.label.startsWith('سورة')) {
        labels.add(data.label);
      }
      node.visitChildren((c) {
        walk(c);
        return true;
      });
    }

    walk(tester.getSemantics(find.byType(MaterialApp)));

    // Regression: a hint wrapped around each button used to merge into one big
    // node, and TalkBack repeated "يفتح الآية" for every tile before reading.
    expect(hints, isEmpty);
    // 9 ayat in the group, the current one is not a button.
    expect(labels, hasLength(8));
    expect(labels.first, startsWith('سورة الأَعْرَاف، الآية 59'));
    // The pronounceable (voweled) text is part of what is read.
    expect(labels.first, contains('نُوحًا'));
    handle.dispose();
  });

  group('"المتشابهات" button on the ayah screen', () {
    setUp(() {
      rootBundle.clear();
      audioPlayerQuraat.engineFactory =
          () => FakeAudioEngine(duration: const Duration(minutes: 3));
      httpClientFactory = () => fakeServer();
    });

    Future<void> openAyah(WidgetTester tester, String sora, String aya,
        {required String ershadat}) async {
      globals.myshawahed
        ..clear()
        ..add({'type': 'ershadat', 'value': ' متشابهات', 'selected': ershadat});
      final h = Harness({'ayah': (_) => const SubPage()});
      await tester.pumpWidget(h.app);
      await h.open(tester, 'ayah', arguments: AyaSoraNumber(aya: aya, sora: sora));
      await waitFor(tester, find.text('نص الآية'));
    }

    testWidgets('shows with its count when the switch is on', (tester) async {
      await openAyah(tester, '031', '004', ershadat: 'true');
      expect(find.text('المتشابهات (3)'), findsOneWidget);
    });

    testWidgets('is announced when the ayah is first opened, after the screen name',
        (tester) async {
      await openAyah(tester, '031', '004', ershadat: 'true');
      tester.takeAnnouncements();
      await tester.pump(const Duration(seconds: 2));
      final said = tester.takeAnnouncements().map((a) => a.message).toList();
      expect(said, hasLength(1));
      expect(said.single, startsWith('متاح لهذه الآية:'));
      expect(said.single, contains('المتشابهات، 3 مواضع'));
    });

    testWidgets('only readers who recorded the ayah are offered', (tester) async {
      Future<void> choose() async {
        await tester.ensureVisible(find.text('تغيير القارئ لهذه الآية'));
        await tester.pump();
        await tester.tap(find.text('تغيير القارئ لهذه الآية'));
        await waitFor(tester, find.text('اختر القارئ لهذه الآية فقط'));
      }

      // Luqman 4: past the first juz, before the end of al-Anbiya's reader.
      await openAyah(tester, '031', '004', ershadat: 'true');
      await choose();
      expect(find.textContaining('أحمد طلبة - رواية حفص'), findsOneWidget);
      expect(find.textContaining('الجزء الأول'), findsNothing);
      expect(find.textContaining('أحمد سمير'), findsNothing); // stops at 21:112
      expect(find.textContaining('إبراهيم المغربي'), findsNothing); // stops at 23:118
    });

    testWidgets('is hidden when the switch is off', (tester) async {
      await openAyah(tester, '031', '004', ershadat: 'false');
      expect(find.textContaining('المتشابهات'), findsNothing);
    });

    testWidgets('is absent for an ayah that is in no group', (tester) async {
      await openAyah(tester, '001', '001', ershadat: 'true');
      expect(find.textContaining('المتشابهات'), findsNothing);
    });
  });
}

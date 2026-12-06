import 'package:flutter/material.dart';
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

import 'fakes/fake_audio_engine.dart';
import 'support/harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TashabohStore.resetForTest();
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
    expect(find.textContaining('الآية الحالية: المؤمنون 32'), findsOneWidget);
    expect(find.text('الأعراف 59'), findsOneWidget);
    expect(find.text('هود 50'), findsOneWidget);
    // The ayah text is shown under its title.
    expect(find.textContaining('لقد أرسلنا نوحا'), findsWidgets);

    await tester.tap(find.text('هود 50'));
    await tester.pumpAndSettle();
    final args = pushed['subPage'] as AyaSoraNumber;
    expect([args.sora, args.aya], ['011', '050']);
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

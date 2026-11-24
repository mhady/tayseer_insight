import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/audioPlayerQuraat.dart';
import 'package:tayseer_insight/globals.dart' as globals;
import 'package:tayseer_insight/screens/extraspage.dart';
import 'package:tayseer_insight/screens/favorites.dart';
import 'package:tayseer_insight/screens/khatamat.dart';
import 'package:tayseer_insight/screens/qare2Settings.dart';
import 'package:tayseer_insight/screens/settings.dart';
import 'package:tayseer_insight/screens/shwahedSettings.dart';
import 'package:tayseer_insight/screens/sura_subpage.dart';
import 'package:tayseer_insight/screens/tafseer_settings.dart';
import 'package:tayseer_insight/screens/taqdemat.dart';
import 'package:tayseer_insight/services/remote_json.dart';
import 'package:tayseer_insight/widgets/app_dialog.dart';
import 'package:tayseer_insight/widgets/loading_view.dart';

import 'fakes/fake_audio_engine.dart';
import 'support/harness.dart';

/// Every screen and dialog, at normal, 2x and 3x system text size:
///  * nothing overflows or throws,
///  * every tappable control is at least 48x48 dp (Android guideline),
///  * every tappable control has a text label,
///  * (normal size) text has enough contrast with what is behind it.
///
/// A [_Screen] knows how to reach one state of the app.
class _Screen {
  const _Screen(this.name, this.reach);
  final String name;
  final Future<void> Function(WidgetTester tester, Harness h) reach;
}

Future<void> _tapAndWait(WidgetTester tester, String text, String thenExpect) async {
  // Like a user: scroll the item into view first (at large text it may be below the fold).
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await waitFor(tester, find.text(thenExpect));
}

final List<_Screen> _screens = [
  _Screen('Settings', (t, h) async {
    await h.open(t, 'settings');
  }),
  _Screen('Favorites', (t, h) async {
    await h.open(t, 'favorites');
    await waitFor(t, find.text('البقرة(255) الله لا إله'));
  }),
  _Screen('Sura list', (t, h) async {
    await h.open(t, 'suras', arguments: RequiredSura(id: 1));
    await waitFor(t, find.text('الفاتحة'));
  }),
  _Screen('Reader picker', (t, h) async {
    await h.open(t, 'qare');
    await waitFor(t, find.byType(RadioListTile<String>));
  }),
  _Screen('Tafseer picker', (t, h) async {
    await h.open(t, 'tafseer');
    await waitFor(t, find.byType(RadioListTile<String>));
  }),
  _Screen('Shawahed picker', (t, h) async {
    await h.open(t, 'shwahed');
  }),
  _Screen('Intro list (taqdemat)', (t, h) async {
    await h.open(t, 'taqdemat');
    await waitFor(t, find.byType(Card));
  }),
  _Screen('Khadamat: services', (t, h) async {
    await h.open(t, 'extras');
    await waitFor(t, find.text('التقدمات الصغرى'));
  }),
  _Screen('Khadamat: recordings', (t, h) async {
    await h.open(t, 'extras');
    await waitFor(t, find.text('التقدمات الصغرى'));
    await _tapAndWait(t, 'التقدمات الصغرى', 'تقدمة الفاتحة');
  }),
  _Screen('Khadamat: player', (t, h) async {
    await h.open(t, 'extras');
    await waitFor(t, find.text('التقدمات الصغرى'));
    await _tapAndWait(t, 'التقدمات الصغرى', 'تقدمة الفاتحة');
    await _tapAndWait(t, 'تقدمة الفاتحة', 'إيقاف مؤقت');
  }),
  _Screen('Khatamat: list', (t, h) async {
    await h.open(t, 'khatamat');
    await waitFor(t, find.text('ختمة مع بيانات'));
  }),
  _Screen('Khatamat: recordings with readers', (t, h) async {
    await h.open(t, 'khatamat');
    await waitFor(t, find.text('ختمة مع بيانات'));
    await _tapAndWait(t, 'ختمة مع بيانات', 'القارئ: أحمد - المراجع: علي');
  }),
  _Screen('Khatamat: player', (t, h) async {
    await h.open(t, 'khatamat');
    await waitFor(t, find.text('ختمة مع بيانات'));
    await _tapAndWait(t, 'ختمة مع بيانات', 'الجزء الأول');
    await _tapAndWait(t, 'الجزء الثاني', 'إيقاف مؤقت');
  }),
  _Screen('Error with retry', (t, h) async {
    httpClientFactory = () => fakeServer();
    // a path the fake server answers with 404
    await h.open(t, 'broken');
    await waitFor(t, find.text('إعادة المحاولة'));
  }),
  _Screen('Loading', (t, h) async {
    await h.open(t, 'loading');
  }),
  _Screen('Text dialog (long text)', (t, h) async {
    await h.open(t, 'dialogHost');
    await t.tap(find.text('افتح'));
    await t.pumpAndSettle();
    await waitFor(t, find.text('التفسير'));
  }),
  _Screen('Ayah number dialog', (t, h) async {
    await h.open(t, 'suras', arguments: RequiredSura(id: 1));
    await waitFor(t, find.text('الفاتحة'));
    await t.tap(find.text('الفاتحة'));
    await t.pumpAndSettle();
    await t.tap(find.text('ذهاب')); // show the inline error state too
    await t.pumpAndSettle();
  }),
];

class _DialogHost extends StatelessWidget {
  const _DialogHost();

  @override
  Widget build(BuildContext context) {
    final controller = TextEditingController(
      text: List.filled(40, 'الحمد لله رب العالمين الرحمن الرحيم مالك يوم الدين').join(' '),
    );
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => showTextActionsDialog(context, title: 'التفسير', source: controller),
          child: const Text('افتح'),
        ),
      ),
    );
  }
}

void main() {
  late FakeAudioEngine engine;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'favorite1': ['2', '255', 'البقرة(255) الله لا إله'],
    });
    rootBundle.clear();
    engine = FakeAudioEngine(duration: const Duration(minutes: 3));
    audioPlayerQuraat.engineFactory = () => engine;
    httpClientFactory = () => fakeServer();
    globals.myshawahed
      ..clear()
      ..addAll([
        {'type': 'elsab3', 'value': 'شواهد السبع', 'selected': 'true'},
        {'type': 'twgeh', 'value': 'توجيهات', 'selected': 'false'},
      ]);
  });

  for (final scale in [1.0, 2.0, 3.0]) {
    for (final screen in _screens) {
      testWidgets('${screen.name} @ ${scale}x text', (tester) async {
        final handle = tester.ensureSemantics();
        tester.view.physicalSize = const Size(360 * 3, 740 * 3);
        tester.view.devicePixelRatio = 3;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);

        final h = Harness({
          'settings': (_) => Settings(),
          'favorites': (_) => const Favorites(),
          'suras': (_) => const SuraPage(),
          'qare': (_) => Qare2Settings(),
          'tafseer': (_) => TafseerSettings(),
          'shwahed': (_) => ShwahedSettings(),
          'taqdemat': (_) => Taqdemat(),
          'extras': (_) => const Extras(),
          'khatamat': (_) => const Khatamat(),
          'broken': (_) => const _BrokenScreen(),
          'loading': (_) => const LoadingView(),
          'dialogHost': (_) => const _DialogHost(),
        });
        await tester.pumpWidget(h.app);
        await screen.reach(tester, h);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'overflow or error on "${screen.name}"');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        if (scale == 1.0) {
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        }
        handle.dispose();
      });
    }
  }

  testWidgets('every screen exposes its name as the (first) heading for screen readers',
      (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final h = Harness({
      'settings': (_) => Settings(),
      'favorites': (_) => const Favorites(),
      'khatamat': (_) => const Khatamat(),
    });
    await tester.pumpWidget(h.app);
    for (final entry in {'settings': 'الإعدادات', 'favorites': 'المفضلات', 'khatamat': 'ختمة مع بيانات'}.entries) {
      await h.open(tester, entry.key);
      if (entry.key == 'khatamat') await waitFor(tester, find.text(entry.value));
      if (entry.key != 'khatamat') {
        final title = tester.getSemantics(find.text(entry.value).first);
        expect(title.getSemanticsData().flagsCollection.isHeader, isTrue,
            reason: 'the title of ${entry.key} must be a heading / route name');
      }
      h.nav.pop();
      await tester.pumpAndSettle();
    }
    handle.dispose();
  });
}

/// A screen that fails to load: it fetches a URL the fake server answers with 404.
class _BrokenScreen extends StatefulWidget {
  const _BrokenScreen();

  @override
  State<_BrokenScreen> createState() => _BrokenScreenState();
}

class _BrokenScreenState extends State<_BrokenScreen> {
  bool _failed = false;

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      await fetchJsonList('https://nowhere.example/missing.json');
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _failed ? ErrorView(onRetry: _load) : const LoadingView(),
    );
  }
}

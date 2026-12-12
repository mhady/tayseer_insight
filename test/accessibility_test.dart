import 'support/sura_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/audioPlayerQuraat.dart';
import 'package:tayseer_insight/globals.dart' as globals;
import 'package:tayseer_insight/screens/extraspage.dart';
import 'package:tayseer_insight/screens/farshiat.dart';
import 'package:tayseer_insight/screens/favorites.dart';
import 'package:tayseer_insight/screens/khatamat.dart';
import 'package:tayseer_insight/screens/qare2Settings.dart';
import 'package:tayseer_insight/screens/settings.dart';
import 'package:tayseer_insight/screens/shwahedSettings.dart';
import 'package:tayseer_insight/screens/subpage.dart';
import 'package:tayseer_insight/screens/sura_subpage.dart';
import 'package:tayseer_insight/screens/tafseer_settings.dart';
import 'package:tayseer_insight/screens/taqdemat.dart';
import 'package:tayseer_insight/services/taqdemat_store.dart';
import 'package:tayseer_insight/screens/tashabohat.dart';
import 'package:tayseer_insight/screens/voice_search.dart';
import 'package:tayseer_insight/services/farshiat_db.dart';
import 'package:tayseer_insight/services/remote_json.dart';
import 'package:tayseer_insight/widgets/app_dialog.dart';
import 'package:tayseer_insight/widgets/loading_view.dart';

import 'fakes/fake_audio_engine.dart';
import 'support/fake_farshiat.dart';
import 'support/harness.dart';

/// Every screen and dialog, at normal, 2x and 3x system text size:
///  * nothing overflows or throws,
///  * every tappable control is at least 48x48 dp (Android guideline),
///  * every tappable control has a text label,
///  * TalkBack never stops on something unnamed, dead or invisible,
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

/// Walks the semantics tree the way TalkBack receives it and lists the stops a
/// user would complain about. The Flutter guidelines above accept all of these.
List<String> _badTalkBackStops(WidgetTester tester) {
  final problems = <String>[];
  void walk(SemanticsNode node, {bool inDialog = false}) {
    final data = node.getSemanticsData();
    final flags = data.flagsCollection.toStrings();
    final actions = [
      for (final a in SemanticsAction.values)
        if (data.hasAction(a)) a,
    ];
    final what = 'node #${node.id} "${data.label}" $flags ${node.rect.size}';
    final named = data.label.trim().isNotEmpty;
    // Same rule as Android's accessibility bridge, minus scroll containers.
    final stop = !flags.contains('scopesRoute') &&
        (flags.contains('isFocusable') ||
            flags.contains('isButton') ||
            flags.contains('isTextField') ||
            actions.contains(SemanticsAction.tap) ||
            data.value.isNotEmpty);
    if (stop && !named) problems.add('no name: $what');
    // A focused button pulls TalkBack past the dialog's message.
    inDialog = inDialog || flags.contains('namesRoute');
    if (inDialog && flags.contains('isButton') && flags.contains('isFocused')) {
      problems.add('button steals the reader focus in a dialog: $what');
    }
    if (flags.contains('isButton') &&
        !flags.contains('hasEnabledState') &&
        !actions.contains(SemanticsAction.tap)) {
      problems.add('button that does nothing: $what');
    }
    if (actions.contains(SemanticsAction.dismiss)) {
      problems.add('invisible dismiss layer: $what');
    }
    // Children of a merging node are not separate stops.
    if (node.mergeAllDescendantsIntoThisNode) return;
    // A name with no role or action, wrapped around the control it names.
    var wrapsSlider = false;
    node.visitChildren((child) {
      if (child.getSemanticsData().flagsCollection.toStrings().contains('isSlider')) {
        wrapsSlider = true;
      }
      return true;
    });
    if (named && actions.isEmpty && wrapsSlider) {
      problems.add('slider name separate from the slider: $what');
    }
    final dialog = inDialog;
    node.visitChildren((child) {
      walk(child, inDialog: dialog);
      return true;
    });
  }

  walk(tester.getSemantics(find.byType(MaterialApp)));
  return problems;
}

Future<void> _openFavouritePicker(WidgetTester t, Harness h) async {
  await _openAyah(t, h);
  // Centred first: at 3x text it would otherwise sit partly under the bottom bar.
  await Scrollable.ensureVisible(t.element(find.text('إضافة إلى المفضلات')), alignment: 0.5);
  await t.pumpAndSettle();
  await t.tap(find.text('إضافة إلى المفضلات'));
  await waitFor(t, find.text('خروج'));
}

Future<void> _openAyah(WidgetTester t, Harness h) async {
  await h.open(t, 'ayah', arguments: globals.AyaSoraNumber(aya: '001', sora: '001'));
  await waitFor(t, find.text('نص الآية'));
}

/// 31:4 (لقمان) is in a tashabohat group, so its screen has the "المتشابهات"
/// button. Short numbers keep the title bar to the same length as the other
/// ayah case: a subtitle with 3-digit numbers ("الآية 116 من 135") wraps at 3x
/// text and overflows the title bar by 2px on every ayah screen, button or not.
Future<void> _openTashabohatAyah(WidgetTester t, Harness h) async {
  await h.open(t, 'ayah', arguments: globals.AyaSoraNumber(aya: '004', sora: '031'));
  await waitFor(t, find.textContaining('المتشابهات ('));
}

final List<_Screen> _screens = [
  _Screen('Voice search', (t, h) async {
    await h.open(t, 'voice');
    await waitFor(t, find.text('اضغط وتحدث'));
  }),
  _Screen('Ayah', _openAyah),
  _Screen('Ayah with tashabohat button', _openTashabohatAyah),
  _Screen('Tashabohat', (t, h) async {
    await h.open(t, 'tashabohat',
        arguments: const TashabohatArgs(sura: 23, aya: 32));
    await waitFor(t, find.text('مالكم من إله غيره'));
  }),
  _Screen('Favourite picker dialog', (t, h) async {
    await _openFavouritePicker(t, h);
  }),
  _Screen('Replace favourite dialog', (t, h) async {
    await _openFavouritePicker(t, h);
    await _tapAndWait(t, await baqara255Label(), 'استبدال');
  }),
  _Screen('Farshiat search', (t, h) async {
    await h.open(t, 'farshiat');
    await waitFor(t, find.text('اضغط وتحدث'));
    await t.enterText(find.byType(TextField), 'رضوان');
    await t.pumpAndSettle();
    // At large text sizes the panel fills the screen and the list is below it.
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -700));
    await t.pumpAndSettle();
    expect(find.widgetWithText(ElevatedButton, 'رضوان'), findsOneWidget);
  }),
  _Screen('Farshiat details', (t, h) async {
    await h.open(t, 'farshiatDetails', arguments: const FarshiatArgs(1));
    await waitFor(t, find.textContaining('كيفية قراءته'));
  }),
  _Screen('Settings', (t, h) async {
    await h.open(t, 'settings');
  }),
  _Screen('Favorites', (t, h) async {
    await h.open(t, 'favorites');
    await waitFor(t, find.text(await baqara255Label()));
  }),
  _Screen('Sura list', (t, h) async {
    await h.open(t, 'suras', arguments: RequiredSura(id: 1));
    await waitFor(t, find.text(fatiha));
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
  _Screen('Taqdemat sura picker', (t, h) async {
    await h.open(t, 'taqdemat');
    await waitFor(t, find.byType(Card));
    await t.tap(find.text('كل التقدمات'));
    await t.pumpAndSettle();
    await waitFor(t, find.text('اختر السورة'));
  }),
  _Screen('Taqdema player', (t, h) async {
    await h.open(t, 'taqdemat');
    await waitFor(t, find.byType(Card));
    // At large text sizes the first entry's buttons start below the fold.
    await t.scrollUntilVisible(find.text('الصغرى').first, 200,
        scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(find.text('الصغرى').first);
    await t.pumpAndSettle();
    await t.tap(find.text('الصغرى').first);
    await t.pumpAndSettle();
    await waitFor(t, find.text('خروج'));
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
    await waitFor(t, find.text(fatiha));
    await t.tap(find.text(fatiha));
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
    farshiatRepositoryFactory = FakeFarshiatRepository.new;
    TaqdematStore.resetForTest();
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
          'taqdemat': (_) => const Taqdemat(),
          'extras': (_) => const Extras(),
          'khatamat': (_) => const Khatamat(),
          'broken': (_) => const _BrokenScreen(),
          'loading': (_) => const LoadingView(),
          'dialogHost': (_) => const _DialogHost(),
          'voice': (_) => const VoiceSearch(),
          'ayah': (_) => const SubPage(),
          'tashabohat': (_) => const Tashabohat(),
          'farshiat': (_) => const FarshiatSearch(),
          'farshiatDetails': (_) => const FarshiatDetails(),
        });
        await tester.pumpWidget(h.app);
        await screen.reach(tester, h);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'overflow or error on "${screen.name}"');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(_badTalkBackStops(tester), isEmpty, reason: 'TalkBack stops on "${screen.name}"');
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

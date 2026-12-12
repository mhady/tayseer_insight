import 'package:flutter/material.dart';
import 'package:tayseer_insight/app/theme.dart';
import 'package:tayseer_insight/audioPlayerQuraat.dart';
import 'package:tayseer_insight/services/farshiat_db.dart';
import 'package:tayseer_insight/utils/announcer.dart';
import 'package:tayseer_insight/utils/log.dart';
import 'package:tayseer_insight/utils/nav.dart';
import 'package:tayseer_insight/widgets/TyseerButton.dart';
import 'package:tayseer_insight/widgets/app_button.dart';
import 'package:tayseer_insight/widgets/app_dialog.dart' show ReadableText;
import 'package:tayseer_insight/widgets/app_scaffold.dart';
import 'package:tayseer_insight/widgets/loading_view.dart';
import 'package:tayseer_insight/widgets/voice_query_panel.dart';

/// Which farsh to open on the details screen.
class FarshiatArgs {
  const FarshiatArgs(this.id);
  final int id;
}

/// A service of its own: find one of the farshiat by speaking or by typing its
/// letters (the list narrows as the letters come), then open it.
class FarshiatSearch extends StatefulWidget {
  const FarshiatSearch({super.key});

  @override
  State<FarshiatSearch> createState() => _FarshiatSearchState();
}

class _FarshiatSearchState extends State<FarshiatSearch> {
  static const _maxResults = 60;

  final _panel = GlobalKey<VoiceQueryPanelState>();
  final FarshiatRepository _repo = farshiatRepositoryFactory();

  List<FarshiatItem>? _all;
  bool _failed = false;
  List<FarshiatItem> _shown = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final all = await _repo.items();
      if (all.isEmpty) throw StateError('no farshiat');
      if (mounted) setState(() => _all = all);
    } catch (e, st) {
      log('farshiat: load failed: $e\n$st');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Searches [query] (trimmed; empty clears the list) and returns the status.
  String _search(String query) {
    final found = searchFarshiat(_all!, query, max: _maxResults);
    setState(() => _shown = found);
    if (query.isEmpty) return _idle;
    if (found.isEmpty) return 'لا توجد فرشية تطابق «$query». جرّب حروفًا أخرى';
    final more = found.length == _maxResults ? 'أول ' : '';
    return found.length == 1
        ? 'فرشية واحدة. اخترها'
        : 'عدد النتائج: $more${found.length}. اختر الفرشية';
  }

  static const _idle = 'اضغط على زر التحدث ثم قل الكلمة الفرشية، أو اكتب حروفها';

  void _open(FarshiatItem item) {
    _panel.currentState?.cancelListening();
    Navigator.pushNamed(context, 'farshiatDetails', arguments: FarshiatArgs(item.id));
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_failed) {
      body = ErrorView(
        message: 'تعذر تحميل بيانات الفرشيات.',
        onRetry: _load,
      );
    } else if (_all == null) {
      body = const LoadingView();
    } else {
      body = CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            sliver: SliverToBoxAdapter(
              child: VoiceQueryPanel(
                key: _panel,
                liveSearch: true,
                onQuery: _search,
                onNothingHeard: () => setState(() => _shown = const []),
                idleStatus: _idle,
                emptyQueryStatus: _idle,
                fieldLabel: 'حروف الفرشية',
                speakHint: 'اضغط ثم قل الكلمة الفرشية',
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            sliver: SliverList.separated(
              itemCount: _shown.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, i) => AppButton(
                label: _shown[i].word,
                expand: true,
                minHeight: 64,
                fontSize: 24,
                bold: true,
                onPressed: () => _open(_shown[i]),
              ),
            ),
          ),
        ],
      );
    }
    return AppScaffold(
      title: 'الفرشيات',
      body: body,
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

/// One farsh, as paragraphs a screen reader moves through one by one (no
/// tables): its proof in ash-Shatibiyya and ad-Durra, where it does not follow
/// the rule, then each reading: who recites it, how it is said, and a button to
/// hear it.
class FarshiatDetails extends StatefulWidget {
  const FarshiatDetails({super.key});

  @override
  State<FarshiatDetails> createState() => _FarshiatDetailsState();
}

class _FarshiatDetailsState extends State<FarshiatDetails> {
  final FarshiatRepository _repo = farshiatRepositoryFactory();
  late final audioPlayerQuraat _player;

  int? _id;
  FarshiatDetail? _detail;
  bool _failed = false;

  /// The reading being played (or loading), if any. The same recording can be
  /// listed in two cases, so this is the entry, not its number.
  FarshWajh? _playing;

  @override
  void initState() {
    super.initState();
    _player = audioPlayerQuraat(
      onStateChanged: () {
        if (mounted) setState(() {});
      },
      oncompeleted: () {
        if (mounted) setState(() => _playing = null);
      },
      onError: (message) {
        if (!mounted) return;
        setState(() => _playing = null);
        Announcer.say(context, message);
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    if (_id == null && args is FarshiatArgs) {
      _id = args.id;
      _load();
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    final detail = await _repo.detail(_id!);
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _failed = detail == null;
    });
  }

  Future<void> _togglePlay(FarshWajh wajh) async {
    if (identical(_playing, wajh)) {
      setState(() => _playing = null);
      await _player.stop();
      return;
    }
    setState(() => _playing = wajh);
    await _player.stop();
    _player.setPlayUrl(farshiatWajhUrl(wajh.id));
    await _player.play();
  }

  static const _ordinals = [
    'الأول', 'الثاني', 'الثالث', 'الرابع', 'الخامس', 'السادس', 'السابع',
    'الثامن', 'التاسع', 'العاشر', 'الحادي عشر', 'الثاني عشر',
  ];

  static const _ordinalsFeminine = [
    'الأولى', 'الثانية', 'الثالثة', 'الرابعة', 'الخامسة', 'السادسة', 'السابعة',
    'الثامنة', 'التاسعة', 'العاشرة', 'الحادية عشرة', 'الثانية عشرة',
  ];

  String _ordinalFeminine(int i) =>
      i < _ordinalsFeminine.length ? _ordinalsFeminine[i] : 'رقم ${i + 1}';

  String _ordinal(int i) => i < _ordinals.length ? _ordinals[i] : 'رقم ${i + 1}';

  @override
  Widget build(BuildContext context) {
    final Widget body;
    final detail = _detail;
    if (_failed) {
      body = ErrorView(message: 'تعذر تحميل الفرشية.', onRetry: _load);
    } else if (detail == null) {
      body = const LoadingView();
    } else {
      body = _content(detail);
    }
    return AppScaffold(
      title: detail?.word ?? 'الفرشيات',
      onBack: () {
        _player.stop();
        Navigator.of(context).maybePop();
      },
      body: body,
      bottomBar: AppBottomBar(
        children: [
          TyseerButton(
            buttonHeight: 70,
            text: 'الرئيسية',
            onPressed: () {
              _player.stop();
              goHome(context);
            },
          ),
        ],
      ),
    );
  }

  Widget _paragraph(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: ReadableText(text, autofocus: false, fontSize: 22),
      );

  Widget _content(FarshiatDetail d) {
    final children = <Widget>[
      if (d.shatbia.isNotEmpty) _paragraph('دليل الشاطبية: ${d.shatbia}'),
      if (d.dora.isNotEmpty) _paragraph('دليل الدرة: ${d.dora}'),
      for (final e in d.exceptions) _paragraph(e),
      // Several words with a rule each: a heading before the readings of each.
      if (d.moreRules.isNotEmpty) _paragraph('القسم ${_ordinal(0)}.'),
      for (var i = 0; i < d.wujuh.length; i++) ..._wajh(d.wujuh[i], i),
      for (var r = 0; r < d.moreRules.length; r++) ...[
        _paragraph('القسم ${_ordinal(r + 1)}.'),
        for (var i = 0; i < d.moreRules[r].length; i++) ..._wajh(d.moreRules[r][i], i),
      ],
      // No rule for the whole Quran: each group of places, then its readings.
      for (var c = 0; c < d.cases.length; c++) ...[
        _paragraph(_caseTitle(d.cases[c], c, d.cases.length)),
        for (var i = 0; i < d.cases[c].wujuh.length; i++)
          ..._wajh(d.cases[c].wujuh[i], i),
      ],
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(8),
      child: Container(
        color: AppColors.parchment,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  String _caseTitle(FarshCase c, int i, int count) {
    final places = '${c.places.length == 1 ? 'الموضع' : 'المواضع'}: ${c.places.join('؛ ')}.';
    return count == 1 ? places : 'الحالة ${_ordinalFeminine(i)}. $places';
  }

  List<Widget> _wajh(FarshWajh w, int i) {
    final name = 'الوجه ${_ordinal(i)}';
    final how = w.comment.isEmpty ? '«${w.text}»' : '«${w.text}»، ${w.comment}';
    final playing = identical(_playing, w);
    return [
      _paragraph(w.readers.isEmpty ? '$name.' : '$name. ${w.readers}'),
      _paragraph('كيفية قراءته: $how'),
      if (w.hasSound)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppButton(
            label: playing ? 'إيقاف الاستماع' : 'استماع إلى $name',
            expand: true,
            minHeight: 64,
            fontSize: 22,
            onPressed: () => _togglePlay(w),
          ),
        ),
    ];
  }
}

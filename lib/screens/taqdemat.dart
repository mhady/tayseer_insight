import 'package:flutter/material.dart';
import 'package:tayseer_insight/app/theme.dart';
import 'package:tayseer_insight/audioPlayerQuraat.dart';
import 'package:tayseer_insight/services/taqdemat_store.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';
import 'package:tayseer_insight/utils/announcer.dart';
import 'package:tayseer_insight/utils/log.dart';
import 'package:tayseer_insight/utils/nav.dart';
import 'package:tayseer_insight/widgets/TyseerButton.dart';
import 'package:tayseer_insight/widgets/app_button.dart';
import 'package:tayseer_insight/widgets/app_scaffold.dart';
import 'package:tayseer_insight/widgets/choice_list.dart';
import 'package:tayseer_insight/widgets/loading_view.dart';

/// The taqdemat: one entry per ayah with its first words and a button for the
/// short and the long recording. A recording that does not exist has no button,
/// only a note that says so. All of them are listed at first; the button on top narrows the
/// list to one sura, so a screen-reader user need not swipe through hundreds.
class Taqdemat extends StatefulWidget {
  const Taqdemat({super.key});

  @override
  State<Taqdemat> createState() => _TaqdematState();
}

class _TaqdematState extends State<Taqdemat> {
  List<Taqdema>? _items;
  bool _failed = false;
  VoweledQuran _quran = VoweledQuran.empty;

  /// The chosen sura; `null` shows all the taqdemat.
  int? _sura;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final quran = await VoweledQuran.load();
      final items = await TaqdematStore.items();
      if (!mounted) return;
      setState(() {
        _quran = quran;
        _items = items;
      });
    } catch (e, st) {
      log('taqdemat: load failed: $e\n$st');
      if (mounted) setState(() => _failed = true);
    }
  }

  String _suraName(Taqdema t) => _quran.suraName(t.sura) ?? t.suraName;

  /// "البقرة 4".
  String _place(Taqdema t) => '${_suraName(t)} ${t.aya}';

  /// The first words of the ayah, with vowels.
  String _start(Taqdema t) =>
      _quran.ayaStart(t.sura, t.aya, words: 6) ?? t.text.split(' ').take(6).join(' ');

  /// "كل التقدمات" and then the suras that have at least one taqdema.
  Future<void> _chooseSura() async {
    final suras = <int, String>{};
    for (final t in _items!) {
      suras.putIfAbsent(t.sura, () => _suraName(t));
    }
    final numbers = suras.keys.toList()..sort();
    final chosen = await Navigator.of(context).push(MaterialPageRoute<int>(
      builder: (context) => AppScaffold(
        title: 'اختر السورة',
        body: ChoiceList(
          labels: ['كل التقدمات', for (final n in numbers) suras[n]!],
          onSelected: (i) => Navigator.of(context).pop(i == 0 ? 0 : numbers[i - 1]),
        ),
      ),
    ));
    // Backing out of the picker changes nothing.
    if (chosen == null || !mounted) return;
    setState(() => _sura = chosen == 0 ? null : chosen);
    Announcer.say(context, 'عدد التقدمات: ${_shown.length}');
  }

  List<Taqdema> get _shown => _sura == null
      ? _items!
      : [for (final t in _items!) if (t.sura == _sura) t];

  void _open(Taqdema t, {required bool kobra}) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => TaqdemaPlayer(
        title: kobra ? 'التقدمة الكبرى' : 'التقدمة الصغرى',
        place: _place(t),
        text: _start(t),
        url: kobra ? t.kobraUrl : t.soghraUrl,
      ),
    ));
  }

  Widget _recording(Taqdema t, {required bool kobra}) {
    final label = kobra ? 'الكبرى' : 'الصغرى';
    final spoken = '${kobra ? 'التقدمة الكبرى' : 'التقدمة الصغرى'}، ${_place(t)}';
    if (kobra ? t.hasKobra : t.hasSoghra) {
      return AppButton(
        label: label,
        semanticLabel: spoken,
        minHeight: 56,
        fontSize: 20,
        onPressed: () => _open(t, kobra: kobra),
      );
    }
    // Not a disabled button: a screen reader would still call it a button.
    return Semantics(
      container: true,
      label: '$spoken، غير متوفرة',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        alignment: Alignment.center,
        decoration: BoxDecoration(border: Border.all(color: AppColors.ink)),
        child: Text(
          '$label غير متوفرة',
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.ink, fontSize: 18),
        ),
      ),
    );
  }

  Widget _entry(Taqdema t) {
    final place = _place(t);
    return Card(
      color: AppColors.parchment,
      shape: const RoundedRectangleBorder(),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${_start(t)}\n$place',
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: 23,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            AppButtonWrap(
              children: [
                _recording(t, kobra: false),
                _recording(t, kobra: true),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final Widget body;
    if (_failed) {
      body = ErrorView(message: 'تعذر تحميل بيانات التقدمات.', onRetry: _load);
    } else if (items == null) {
      body = const LoadingView();
    } else {
      final shown = _shown;
      // The button is the first item, not a fixed header: at large text sizes
      // a header would leave the list almost no room.
      body = ListView.builder(
        // A new list for each choice, so it starts at its top.
        key: ValueKey(_sura),
        padding: const EdgeInsets.all(4),
        itemCount: shown.length + 1,
        itemBuilder: (context, i) => i > 0
            ? _entry(shown[i - 1])
            : Padding(
                padding: const EdgeInsets.all(4),
                child: AppButton(
                  label: _sura == null ? 'كل التقدمات' : 'سورة ${_suraName(shown.first)}',
                  subtitle: 'اختيار السورة',
                  expand: true,
                  minHeight: 64,
                  fontSize: 21,
                  bold: true,
                  onPressed: _chooseSura,
                ),
              ),
      );
    }
    return AppScaffold(
      title: 'التقدمات',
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

/// Plays one taqdema. The recordings are long, so it can be paused and moved
/// through; leaving the screen by any way stops the sound.
class TaqdemaPlayer extends StatefulWidget {
  const TaqdemaPlayer({
    super.key,
    required this.title,
    required this.place,
    required this.text,
    required this.url,
  });

  final String title;
  final String place;
  final String text;
  final String url;

  @override
  State<TaqdemaPlayer> createState() => _TaqdemaPlayerState();
}

class _TaqdemaPlayerState extends State<TaqdemaPlayer> {
  late final audioPlayerQuraat _player;

  @override
  void initState() {
    super.initState();
    _player = audioPlayerQuraat(
      onStateChanged: () {
        if (mounted) setState(() {});
      },
      oncompeleted: () {},
      onError: (message) {
        if (mounted) Announcer.say(context, message);
      },
    );
    _player.setMetadata(title: '${widget.title}، ${widget.place}', subtitle: widget.text);
    _player.setPlayUrl(widget.url);
    _player.play();
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  void _exit() {
    _player.stop();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // The system back button and gesture: silence at once, not only when the
      // closing animation ends.
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) _player.stop();
      },
      child: AppScaffold(
        title: widget.title,
        onBack: _exit,
        body: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 5),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                color: AppColors.ink,
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
                child: Text(
                  '${widget.text}\n${widget.place}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.parchment, fontSize: 25),
                ),
              ),
              _player.player_buttons(MediaQuery.of(context)),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: AppButton(
                  label: 'خروج',
                  semanticLabel: 'خروج وإيقاف الصوت',
                  expand: true,
                  minHeight: 72,
                  fontSize: 22,
                  bold: true,
                  onPressed: _exit,
                ),
              ),
            ],
          ),
        ),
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
      ),
    );
  }
}

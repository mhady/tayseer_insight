import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:tayseer_insight/app/theme.dart';
import 'package:tayseer_insight/globals.dart' as globals;
import 'package:tayseer_insight/services/tashaboh_store.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';
import 'package:tayseer_insight/utils/aya_utils.dart';
import 'package:tayseer_insight/utils/log.dart';
import 'package:tayseer_insight/widgets/app_scaffold.dart';
import 'package:tayseer_insight/widgets/loading_view.dart';

/// Route arguments of the tashabohat screen: the ayah being read.
class TashabohatArgs {
  const TashabohatArgs({required this.sura, required this.aya});
  final int sura;
  final int aya;
}

/// "المتشابهات": the ayat that share wording with the current one.
///
/// One section per group the ayah belongs to (usually one): the shared wording
/// and how the ayat differ, then every ayah of the group with its sura, number
/// and text. Choosing one opens that ayah; the current ayah is listed too but
/// marked, as it is part of the count.
class Tashabohat extends StatefulWidget {
  const Tashabohat({super.key});

  @override
  State<Tashabohat> createState() => _TashabohatState();
}

class _Loaded {
  _Loaded(this.groups, this.suraNames, this.texts);
  final List<TashabohGroup> groups;
  final Map<int, String> suraNames;
  final Map<AyaRef, String> texts;
}

class _TashabohatState extends State<Tashabohat> {
  TashabohatArgs? _args;
  _Loaded? _loaded;
  bool _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_args != null) return;
    _args = ModalRoute.of(context)?.settings.arguments as TashabohatArgs?;
    if (_args != null) _load();
  }

  Future<void> _load() async {
    final args = _args!;
    setState(() => _failed = false);
    try {
      final index = await TashabohStore.index();
      final groups = index.groupsFor(args.sura, args.aya);
      if (groups.isEmpty) throw StateError('no tashabohat for this ayah');

      final suras = List<Map>.from(
          jsonDecode(await rootBundle.loadString('assets/data/sura_data.json')) as List);
      if (globals.AyaTextList.isEmpty) await globals.LoadData().getAyaTextList();

      // Voweled text and names are what the screen shows and the screen reader
      // reads (plain Arabic is pronounced by guesswork). The plain copies are
      // the fallback if the voweled file is unavailable.
      final voweled = await VoweledQuran.load();

      final wanted = {for (final g in groups) ...g.members};
      final texts = <AyaRef, String>{};
      for (final item in globals.AyaTextList) {
        final sura = int.tryParse('${item['sura']}');
        final aya = int.tryParse('${item['ayah']}');
        if (sura == null || aya == null) continue;
        final ref = AyaRef(sura, aya);
        if (wanted.contains(ref)) {
          texts[ref] = voweled.ayaText(sura, aya) ?? '${item['ayahtext'] ?? ''}'.trim();
        }
      }
      if (!mounted) return;
      setState(() => _loaded = _Loaded(
            groups,
            {
              for (final s in suras)
                s['sura_order'] as int:
                    voweled.suraName(s['sura_order'] as int) ?? '${s['sura_name']}',
            },
            texts,
          ));
    } catch (e, st) {
      log('tashabohat: load failed: $e\n$st');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final args = _args;
    final loaded = _loaded;
    final suraName = loaded?.suraNames[args?.sura];

    Widget body;
    if (args == null || _failed) {
      body = ErrorView(
        message: args == null ? 'تعذر فتح المتشابهات.' : 'تعذر تحميل المتشابهات.',
        onRetry: args == null ? () => Navigator.of(context).maybePop() : _load,
      );
    } else if (loaded == null) {
      body = const LoadingView();
    } else {
      body = ListView(
        padding: const EdgeInsets.all(8),
        children: [
          for (final group in loaded.groups)
            _GroupSection(group: group, loaded: loaded, current: AyaRef(args.sura, args.aya)),
        ],
      );
    }

    return AppScaffold(
      title: 'المتشابهات',
      subtitle: args == null || suraName == null
          ? null
          : 'سورة $suraName، الآية ${args.aya}',
      body: body,
    );
  }
}

class _GroupSection extends StatelessWidget {
  const _GroupSection({
    required this.group,
    required this.loaded,
    required this.current,
  });

  final TashabohGroup group;
  final _Loaded loaded;
  final AyaRef current;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Read as one item: wording, how the ayat differ, how many there are.
          MergeSemantics(
            child: Semantics(
              header: true,
              child: Container(
                padding: const EdgeInsets.all(12),
                color: AppColors.parchment,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.text,
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (group.hint.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          group.hint,
                          style: const TextStyle(color: AppColors.ink, fontSize: 19),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'المتشابهات (${group.members.length})',
                        semanticsLabel: 'عدد المواضع ${group.members.length}',
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          for (final member in group.members)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _AyaTile(
                suraName: loaded.suraNames[member.sura] ?? 'سورة ${member.sura}',
                aya: member.aya,
                text: loaded.texts[member] ?? '',
                isCurrent: member == current,
                onOpen: () => Navigator.pushNamed(
                  context,
                  'subPage',
                  arguments: globals.AyaSoraNumber(
                    sora: pad3(member.sura),
                    aya: pad3(member.aya),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One ayah of a group: a button that opens it, or (for the ayah being read)
/// a plain marked tile.
class _AyaTile extends StatelessWidget {
  const _AyaTile({
    required this.suraName,
    required this.aya,
    required this.text,
    required this.isCurrent,
    required this.onOpen,
  });

  final String suraName;
  final int aya;
  final String text;
  final bool isCurrent;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final title = isCurrent ? 'الآية الحالية: $suraName $aya' : '$suraName $aya';
    final content = SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            semanticsLabel: isCurrent
                ? 'الآية الحالية، سورة $suraName، الآية $aya'
                : 'سورة $suraName، الآية $aya',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(text, style: const TextStyle(fontSize: 20)),
            ),
        ],
      ),
    );

    if (isCurrent) {
      return Semantics(
        container: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.parchment,
            border: Border.all(color: AppColors.ink, width: 3),
          ),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: AppColors.ink),
            child: content,
          ),
        ),
      );
    }

    // No extra Semantics wrapper here: a non-container wrapper around a button
    // merges its hint into the enclosing screen node, and TalkBack then read
    // "يفتح الآية" once per tile on one giant item. The button role is already
    // announced by TalkBack.
    return ElevatedButton(
      style: AppTheme.buttonStyle(minHeight: 64)
          .copyWith(alignment: AlignmentDirectional.centerStart),
      onPressed: onOpen,
      child: content,
    );
  }
}

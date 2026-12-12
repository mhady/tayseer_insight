import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tayseer_insight/app/theme.dart';
import 'package:tayseer_insight/globals.dart' as globals;
import 'package:tayseer_insight/services/quran_search.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';
import 'package:tayseer_insight/utils/aya_utils.dart';
import 'package:tayseer_insight/utils/log.dart';
import 'package:tayseer_insight/utils/nav.dart';
import 'package:tayseer_insight/widgets/TyseerButton.dart';
import 'package:tayseer_insight/widgets/app_scaffold.dart';
import 'package:tayseer_insight/widgets/loading_view.dart';
import 'package:tayseer_insight/widgets/voice_query_panel.dart';

/// Find a sura or an ayah by speaking: the user says a sura name or a piece of
/// an ayah and gets a list of (sura, ayah number, text snippet) to open.
/// Typing in the box works too, and is the fallback when the device has no
/// Arabic speech recogniser.
class VoiceSearch extends StatelessWidget {
  const VoiceSearch({super.key});

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'البحث الصوتي',
      body: const VoiceSearchBody(),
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

/// The voice-search content without a scaffold, so the home screen can show it
/// directly when the phone is online. [header] widgets go above the mic button.
class VoiceSearchBody extends StatefulWidget {
  const VoiceSearchBody({super.key, this.header = const []});

  final List<Widget> header;

  @override
  State<VoiceSearchBody> createState() => VoiceSearchBodyState();
}

class VoiceSearchBodyState extends State<VoiceSearchBody> {
  final _panel = GlobalKey<VoiceQueryPanelState>();

  QuranSearch? _search;
  bool _failed = false;

  SearchResult _result = SearchResult.empty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (globals.AyaTextList.isEmpty) await globals.LoadData().getAyaTextList();
      final suras = List<Map>.from(
          jsonDecode(await rootBundle.loadString('assets/data/sura_data.json'))
              as List);
      final voweled = await VoweledQuran.load();
      if (!mounted) return;
      setState(() {
        // Sura names with vowels: the list shows them and the screen reader
        // reads them (matching ignores vowels).
        _search = QuranSearch(
          ayat: globals.AyaTextList,
          suras: [
            for (final s in suras)
              {
                ...s,
                'sura_name':
                    voweled.suraName(s['sura_order'] as int) ?? s['sura_name'],
              },
          ],
          displayText: voweled.ayaText,
        );
        _failed = false;
      });
    } catch (e, st) {
      log('voice search load failed: $e\n$st');
      if (mounted) setState(() => _failed = true);
    }
  }

  // ---------------------------------------------------------------- search

  /// Searches [query] (already trimmed, never empty) and returns the status.
  String _runSearch(String query) {
    final result = _search!.search(query);
    setState(() => _result = result);
    return _summary(result);
  }

  String _summary(SearchResult r) {
    if (r.isEmpty) {
      return r.suraName != null
          ? 'لم أجد هذه الآية في سورة ${r.suraName}'
          : 'لا توجد نتائج لـ «${r.query}». جرّب كلمات أخرى';
    }
    if (r.suraName != null) {
      return r.hits.length == 1
          ? 'سورة ${r.suraName}، آية واحدة'
          : 'سورة ${r.suraName}، ${r.hits.length} آية. اختر الآية';
    }
    final count = r.truncated ? 'أول ${r.hits.length}' : '${r.hits.length}';
    return 'عدد النتائج: $count. اختر الآية';
  }

  void _open(AyaHit hit) {
    _panel.currentState?.cancelListening();
    Navigator.pushNamed(
      context,
      'subPage',
      arguments: globals.AyaSoraNumber(aya: pad3(hit.aya), sora: pad3(hit.sura)),
    );
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return ErrorView(
        message: 'تعذر تحميل بيانات البحث.',
        onRetry: () {
          setState(() => _failed = false);
          _load();
        },
      );
    }
    if (_search == null) return const LoadingView();

    final hits = _result.hits;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final w in widget.header) ...[w, const SizedBox(height: 8)],
                VoiceQueryPanel(
                  key: _panel,
                  onQuery: _runSearch,
                  onNothingHeard: () =>
                      setState(() => _result = SearchResult.empty),
                  idleStatus:
                      'اضغط على زر التحدث ثم قل اسم سورة أو جزءًا من آية',
                  emptyQueryStatus: 'اكتب أو قل اسم سورة أو جزءًا من آية',
                  fieldLabel: 'اسم السورة أو جزء من الآية',
                  speakHint: 'اضغط ثم قل اسم السورة أو جزءًا من الآية',
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          sliver: SliverList.separated(
            itemCount: hits.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, i) => _ResultRow(
              hit: hits[i],
              onTap: () => _open(hits[i]),
            ),
          ),
        ),
      ],
    );
  }
}

/// One result: "sura name — ayah number" over a snippet of the ayah.
class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.hit, required this.onTap});

  final AyaHit hit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: 'سورة ${hit.suraName}، الآية ${hit.aya}. ${hit.snippet}',
      onTap: onTap,
      child: ElevatedButton(
        onPressed: onTap,
        style: AppTheme.buttonStyle(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${hit.suraName} — آية ${hit.aya}',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 2),
              Text(
                hit.snippet,
                style: const TextStyle(fontSize: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

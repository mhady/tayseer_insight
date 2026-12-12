import 'dart:io';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:tayseer_insight/services/quran_search.dart' show normalizeArabic;
import 'package:tayseer_insight/services/voweled_quran.dart';
import 'package:tayseer_insight/utils/log.dart';

/// Where the recording of one reading (wajh) of a farsh is.
String farshiatWajhUrl(int wajhId) => 'https://Awgoh.quraat.info/$wajhId.mp3';

/// One farsh word in the list the user searches.
class FarshiatItem {
  FarshiatItem(this.id, this.word) : norm = normalizeArabic(word);

  final int id;
  final String word;

  /// [word] without vowels and with unified letters, for matching.
  final String norm;
}

/// One reading of a farsh: how it is recited, by whom, and whether there is a
/// recording of it.
class FarshWajh {
  const FarshWajh({
    required this.id,
    required this.text,
    required this.comment,
    required this.hasSound,
    required this.readers,
  });

  final int id;
  final String text;
  final String comment;
  final bool hasSound;

  /// "الرواة: نافع، قالون عن …" — never empty for a reading that has readers.
  final String readers;
}

/// A farsh that has no rule for the whole Quran: the readings differ from
/// place to place, so each group of places that read alike is a case of its own.
class FarshCase {
  const FarshCase({required this.places, required this.wujuh});

  /// "سورة X، الآية N («…»)", one per place.
  final List<String> places;
  final List<FarshWajh> wujuh;
}

/// Everything shown about one farsh, already in the order it is read.
class FarshiatDetail {
  const FarshiatDetail({
    required this.id,
    required this.word,
    required this.shatbia,
    required this.dora,
    required this.wujuh,
    required this.exceptions,
    this.cases = const [],
    this.moreRules = const [],
  });

  final int id;
  final String word;

  /// The line of ash-Shatibiyya that proves it, or empty.
  final String shatbia;

  /// The line of ad-Durra, or empty.
  final String dora;

  /// The readings of the rule that holds for the whole Quran: the first, the
  /// second... Empty when the farsh has no such rule (see [cases]).
  final List<FarshWajh> wujuh;

  /// A few farshiat gather several words, each with its own rule for the whole
  /// Quran: [wujuh] holds the readings of the first, this one those of the rest.
  final List<List<FarshWajh>> moreRules;

  /// Where that rule does not hold, one sentence each. Only a farsh with a rule
  /// for the whole Quran has exceptions.
  final List<String> exceptions;

  /// A farsh without a rule for the whole Quran: its places, grouped by how
  /// they are recited.
  final List<FarshCase> cases;
}

/// What the farshiat screens need from the data, so tests need no database.
abstract class FarshiatRepository {
  /// Every farsh, in alphabetical order.
  Future<List<FarshiatItem>> items();

  Future<FarshiatDetail?> detail(int id);
}

/// Creates the repository used by the screens. Tests replace this.
FarshiatRepository Function() farshiatRepositoryFactory = SqliteFarshiatRepository.new;

/// The farshiat in the bundled SQLite file `assets/data/farshiat.db`, made by
/// `tool/build_farshiat_db.py`.
class SqliteFarshiatRepository implements FarshiatRepository {
  SqliteFarshiatRepository({Future<Database> Function()? opener})
      : _opener = opener ?? _openBundled;

  static const String assetPath = 'assets/data/farshiat.db';
  static const String _fileName = 'farshiat.db';

  final Future<Database> Function() _opener;
  Database? _db;
  List<FarshiatItem>? _items;
  _Readers? _readers;

  /// Sura names and ayat with vowels, for the places a farsh occurs in.
  VoweledQuran _quran = VoweledQuran.empty;

  /// Copies the bundled database to the phone (when it is missing or a newer
  /// app brings a different one) and opens it for reading.
  static Future<Database> _openBundled() async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, _fileName);
    final data = await rootBundle.load(assetPath);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    final file = File(path);
    if (!await file.exists() || await file.length() != bytes.length) {
      await Directory(dir).create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    }
    return openDatabase(path, readOnly: true);
  }

  Future<Database> _open() async => _db ??= await _opener();

  @override
  Future<List<FarshiatItem>> items() async {
    final cached = _items;
    if (cached != null) return cached;
    final db = await _open();
    final rows = await db.query('farshiat', columns: ['f_id', 'f_text'], orderBy: 'f_text');
    return _items = [
      for (final r in rows)
        if ('${r['f_text']}'.trim().isNotEmpty)
          FarshiatItem(r['f_id'] as int, '${r['f_text']}'.trim()),
    ];
  }

  Future<_Readers> _readerNames(Database db) async {
    final cached = _readers;
    if (cached != null) return cached;
    final readers = await db.query('readers', orderBy: 'ord');
    final parents = await db.query('parents');
    return _readers = _Readers(
      [
        for (final r in readers)
          (r['r_id'] as int, '${r['name']}', r['parent_id'] as int),
      ],
      {for (final r in parents) r['parent_id'] as int: '${r['name']}'},
    );
  }

  @override
  Future<FarshiatDetail?> detail(int id) async {
    try {
      final db = await _open();
      _quran = await VoweledQuran.load();
      final head = await db.query('farshiat', where: 'f_id = ?', whereArgs: [id]);
      if (head.isEmpty) return null;
      final names = await _readerNames(db);

      final waghRows = await db.query('wagh', where: 'f_id = ?', whereArgs: [id], orderBy: 'w_id');
      final waghs = {for (final w in waghRows) w['w_id'] as int: w};

      final positions =
          await db.query('positions', where: 'f_id = ?', whereArgs: [id], orderBy: 'p_id');
      // position -> (reader -> readings): a narrator may recite a place both ways.
      final byPosition = <int, Map<int, Set<int>>>{};
      final rwah = await db.rawQuery(
        'select r.p_id, r.w_id, r.r_id from positions_rwah r '
        'join positions p on p.p_id = r.p_id where p.f_id = ? order by r.rowid',
        [id],
      );
      for (final r in rwah) {
        byPosition
            .putIfAbsent(r['p_id'] as int, () => {})
            .putIfAbsent(r['r_id'] as int, () => {})
            .add(r['w_id'] as int);
      }

      // The rule: the place that covers the whole Quran (marked * in the
      // data). Without one there is no rule and nothing is an exception: the
      // places are listed with how each is recited.
      final places = _places(positions, byPosition, names.ids.length);
      final rules = [
        for (final p in places)
          if (p.row['sura_name'] == '*' && p.row['parent_id'] == 0) p,
      ];

      List<FarshWajh> wujuhOf(Map<int, Set<int>> map) {
        // The readings, each with the readers that recite it.
        final readersOf = <int, List<int>>{};
        for (final r in names.ids) {
          for (final w in map[r] ?? const <int>{}) {
            readersOf.putIfAbsent(w, () => []).add(r);
          }
        }
        final ids = readersOf.isNotEmpty
            ? (readersOf.keys.toList()..sort())
            : waghs.keys.toList();
        return [
          for (final w in ids)
            if (waghs[w] != null)
              FarshWajh(
                id: w,
                text: '${waghs[w]!['w_text']}',
                comment: '${waghs[w]!['w_comment']}',
                hasSound: waghs[w]!['has_sound'] == 1,
                readers: names.label(readersOf[w] ?? const []),
              ),
        ];
      }

      var wujuh = <FarshWajh>[];
      var exceptions = <String>[];
      var cases = <FarshCase>[];
      var moreRules = <List<FarshWajh>>[];
      if (rules.isNotEmpty) {
        wujuh = wujuhOf(rules.first.readings);
        moreRules = [for (final r in rules.skip(1)) wujuhOf(r.readings)];
        exceptions = _exceptions(
          places: [for (final p in places) if (!rules.contains(p)) p],
          rules: rules,
          waghs: waghs,
          names: names,
        );
      } else {
        // Places that are recited alike make one case.
        final groups = <String, List<_Place>>{};
        for (final p in places) {
          groups.putIfAbsent(_signature(p.readings), () => []).add(p);
        }
        cases = [
          for (final g in groups.values)
            FarshCase(
              places: {for (final p in g) _where(p.row)}.toList(),
              wujuh: wujuhOf(g.first.readings),
            ),
        ];
        if (cases.isEmpty) wujuh = wujuhOf(const {}); // no data on readers: just the readings
      }

      return FarshiatDetail(
        id: id,
        word: '${head.first['f_text']}'.trim(),
        shatbia: '${head.first['shatbia']}'.trim(),
        dora: '${head.first['dora']}'.trim(),
        wujuh: wujuh,
        exceptions: exceptions,
        cases: cases,
        moreRules: moreRules,
      );
    } catch (e, st) {
      log('farshiat: detail $id failed: $e\n$st');
      return null;
    }
  }

  /// The source often splits one place over several rows, each with the
  /// narrators of some of its readings. Rows of the same place are put together
  /// until every narrator is accounted for. In the rule for the whole Quran
  /// (*), a row after that is about another word of the same farsh; at a given
  /// ayah it corrects the narrators it names (مريم 8: حفص).
  static List<_Place> _places(
    List<Map<String, Object?>> rows,
    Map<int, Map<int, Set<int>>> byPosition,
    int narrators,
  ) {
    final places = <_Place>[];
    final open = <String, _Place>{}; // places still missing narrators
    final full = <String, _Place>{}; // places that have them all
    for (final row in rows) {
      final map = byPosition[row['p_id']];
      if (map == null || map.isEmpty) continue;
      final key = '${row['sura_name']}|${row['aya']}|${row['aya_text']}|${row['parent_id']}';
      final partial = map.length < narrators;
      if (partial && row['sura_name'] != '*' && full.containsKey(key)) {
        full[key]!.correct(map);
        continue;
      }
      var place = partial ? open[key] : null;
      if (place == null) {
        place = _Place(row);
        places.add(place);
        if (partial) open[key] = place;
      }
      place.add(row['p_id'] as int, map);
      if (place.readings.length >= narrators) {
        full[key] = place;
        if (open[key] == place) open.remove(key);
      }
    }
    return places;
  }

  static String _signature(Map<int, Set<int>> m) => [
        for (final r in m.keys.toList()..sort()) '$r:${(m[r]!.toList()..sort()).join('+')}',
      ].join(',');

  /// One sentence for each place where the readers differ from the rule, with
  /// places that differ in the same way put together.
  List<String> _exceptions({
    required List<_Place> places,
    required List<_Place> rules,
    required Map<int, Map<String, Object?>> waghs,
    required _Readers names,
  }) {
    final groups = <String, List<String>>{}; // what changes -> where
    for (final place in places) {
      // The rule it departs from: the one it names, else the one that shares
      // its readings.
      final rule = rules.firstWhere(
        (r) => r.ids.contains(place.row['parent_id']),
        orElse: () => rules.firstWhere(
          (r) => r.wujuh.any(place.wujuh.contains),
          orElse: () => rules.first,
        ),
      );
      final changed = <int, List<int>>{}; // reading -> readers whose reading changed
      for (final r in names.ids) {
        final here = place.readings[r];
        if (here == null || setEquals(here, rule.readings[r])) continue;
        for (final w in here) {
          changed.putIfAbsent(w, () => []).add(r);
        }
      }
      if (changed.isEmpty) continue;
      final everyone = place.readings.length == names.ids.length && place.wujuh.length == 1;
      final what = [
        for (final w in changed.keys.toList()..sort())
          '${names.label(changed[w]!, prefix: false)}: «${waghs[w]?['w_text'] ?? ''}»'
              '${'${waghs[w]?['w_comment'] ?? ''}'.isEmpty ? '' : ' (${waghs[w]!['w_comment']})'}',
      ].join('، و');
      final where = groups.putIfAbsent('$what${everyone ? ' كباقي القراء' : ''}', () => []);
      final text = _where(place.row);
      if (!where.contains(text)) where.add(text);
    }
    return [
      for (final e in groups.entries) 'الاستثناء: في ${e.value.join('، وفي ')}: ${e.key}.',
    ];
  }

  /// Where a farsh occurs, as read aloud: the sura name and the quoted words
  /// with vowels (a screen reader guesses the vowels of plain Arabic).
  String _where(Map<String, Object?> pos) {
    final plainSura = '${pos['sura_name']}';
    final order = _quran.suraOrderForPlain(plainSura);
    final sura = _quran.suraNameForPlain(plainSura) ?? plainSura;
    final aya = pos['aya'] as int;
    final plainText = '${pos['aya_text']}';
    final text = plainText.isEmpty
        ? plainText
        : _quran.voweledLabel(plainText, sura: order, aya: aya > 0 ? aya : null) ?? plainText;
    final place = plainSura == '*'
        ? 'كل القرآن'
        : aya > 0
            ? 'سورة $sura، الآية $aya'
            : 'سورة $sura كلها';
    return text.isEmpty ? place : '$place («$text»)';
  }
}

/// One place a farsh occurs in, with all its rows put together.
class _Place {
  _Place(this.row);

  /// The first of its rows: sura, ayah and words.
  final Map<String, Object?> row;
  final Set<int> ids = {};

  /// reader -> the readings they recite here.
  final Map<int, Set<int>> readings = {};

  /// Every reading recited here.
  Set<int> get wujuh => {for (final s in readings.values) ...s};

  void add(int id, Map<int, Set<int>> map) {
    ids.add(id);
    for (final e in map.entries) {
      readings.putIfAbsent(e.key, () => {}).addAll(e.value);
    }
  }

  void correct(Map<int, Set<int>> map) {
    for (final e in map.entries) {
      readings[e.key] = {...e.value};
    }
  }
}

/// Reader names, and the sentence that says who recites something.
class _Readers {
  _Readers(this._readers, this._parents);

  /// (id, name, imam id) in recitation order.
  final List<(int, String, int)> _readers;
  final Map<int, String> _parents;

  List<int> get ids => [for (final r in _readers) r.$1];

  /// "نافع" when both his narrators recite it, "قالون عن نافع" for one of
  /// them; [prefix] adds "الرواة: " in front and a full stop after.
  String label(List<int> ids, {bool prefix = true}) {
    final wanted = ids.toSet();
    if (wanted.isEmpty) return '';
    if (wanted.length == _readers.length) {
      return prefix ? 'الرواة: جميع القراء.' : 'جميع القراء';
    }
    final parts = <String>[];
    final done = <int>{};
    for (final r in _readers) {
      if (!wanted.contains(r.$1) || !done.add(r.$3)) continue;
      final family = [for (final x in _readers) if (x.$3 == r.$3) x];
      final imam = _parents[r.$3] ?? '';
      if (family.every((x) => wanted.contains(x.$1))) {
        parts.add(imam);
      } else {
        for (final x in family.where((x) => wanted.contains(x.$1))) {
          parts.add(imam.isEmpty ? x.$2 : '${x.$2} عن $imam');
        }
      }
    }
    final joined = parts.join('، ');
    return prefix ? 'الرواة: $joined.' : joined;
  }
}

/// The farshiat that match what was typed or said, best first. Matching is on
/// the plain letters (no vowels, unified hamza / ya / ta marbuta), so what the
/// speech recogniser writes finds the word. A farsh matches when it contains
/// the words of the query; one that starts with them comes first.
List<FarshiatItem> searchFarshiat(List<FarshiatItem> all, String raw, {int max = 60}) {
  final q = normalizeArabic(raw);
  if (q.isEmpty) return const [];
  final words = q.split(' ');
  final scored = <(int, FarshiatItem)>[];
  for (final item in all) {
    final n = item.norm;
    final int score;
    if (n == q) {
      score = 0;
    } else if (n.startsWith(q)) {
      score = 1;
    } else if (n.split(' ').any((w) => w.startsWith(q))) {
      score = 2;
    } else if (n.contains(q)) {
      score = 3;
    } else if (words.every(n.contains)) {
      score = 4;
    } else {
      continue;
    }
    scored.add((score, item));
  }
  scored.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.word.compareTo(b.$2.word));
  return [for (final s in scored.take(max)) s.$2];
}

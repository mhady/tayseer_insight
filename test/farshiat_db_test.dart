import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tayseer_insight/services/farshiat_db.dart';

/// The real bundled database, opened with the desktop SQLite.
SqliteFarshiatRepository _repo() => SqliteFarshiatRepository(
      opener: () => databaseFactoryFfi.openDatabase(
        File('assets/data/farshiat.db').absolute.path,
        options: OpenDatabaseOptions(readOnly: true),
      ),
    );

void main() {
  sqfliteFfiInit();

  late SqliteFarshiatRepository repo;
  late List<FarshiatItem> all;

  setUpAll(() async {
    repo = _repo();
    all = await repo.items();
  });

  group('search', () {
    test('lists every active farsh', () {
      expect(all.length, greaterThan(800));
      expect(all.map((i) => i.word).toSet().length, greaterThan(500));
    });

    test('the list narrows as letters are typed', () {
      final one = searchFarshiat(all, 'ر');
      final two = searchFarshiat(all, 'رض');
      final three = searchFarshiat(all, 'رضوان');
      expect(one.length, greaterThanOrEqualTo(two.length));
      expect(two.length, greaterThanOrEqualTo(three.length));
      expect(three.first.word, 'رضوان');
      expect(two.map((i) => i.word), contains('رضوان'));
    });

    test('an exact word comes before words that merely start or contain it', () {
      final r = searchFarshiat(all, 'رضوان');
      expect(r.first.norm, 'رضوان');
    });

    test('how the speech recogniser spells it still finds it', () {
      // hamza forms, ya / alif maqsura and ta marbuta are unified
      expect(searchFarshiat(all, 'المحصنات').map((i) => i.word).join(' '), contains('محصنات'));
      expect(searchFarshiat(all, 'الصراط'), isNotEmpty);
    });

    test('nothing typed, nothing listed; nonsense matches nothing', () {
      expect(searchFarshiat(all, ''), isEmpty);
      expect(searchFarshiat(all, '   '), isEmpty);
      expect(searchFarshiat(all, 'zzzz'), isEmpty);
      expect(searchFarshiat(all, 'ءءء'), isEmpty);
    });

    test('is capped', () {
      expect(searchFarshiat(all, 'ا', max: 10).length, 10);
    });
  });

  group('details', () {
    test('a rule with one exception: رضوان', () async {
      final d = (await repo.detail(all.firstWhere((i) => i.word == 'رضوان').id))!;
      expect(d.word, 'رضوان');
      expect(d.shatbia, startsWith('البيت 548:'));
      expect(d.dora, isEmpty);

      // two readings: the many readers' first, Shu'ba's second
      expect(d.wujuh, hasLength(2));
      expect(d.wujuh[0].text, contains('رِضوان'));
      expect(d.wujuh[0].comment, 'بكسر الراء');
      expect(d.wujuh[0].readers, startsWith('الرواة:'));
      expect(d.wujuh[0].readers, contains('نافع'));
      expect(d.wujuh[0].readers, isNot(contains('شعبة')));
      expect(d.wujuh[1].comment, 'بضم الراء');
      expect(d.wujuh[1].readers, 'الرواة: شعبة عن عاصم.');
      expect(d.wujuh.every((w) => w.hasSound), isTrue);

      // the exception: where Shu'ba reads it like the others
      expect(d.exceptions, hasLength(1));
      expect(d.exceptions.single, contains('المائدة'));
      expect(d.exceptions.single, contains('الآية 16'));
      expect(d.exceptions.single, contains('شعبة'));
      expect(d.exceptions.single, contains('كباقي القراء'));
    });

    test('an exception for one reader only: المحصنات', () async {
      final item = all.firstWhere((i) => i.word.contains('محصنات'));
      final d = (await repo.detail(item.id))!;
      expect(d.exceptions.join(' '), contains('النساء'));
      expect(d.exceptions.join(' '), contains('الآية 24'));
    });

    test('no rule for the whole Quran: places with their readings, no exception',
        () async {
      final d = (await repo.detail(all.firstWhere((i) => i.word == 'كسفا').id))!;
      expect(d.exceptions, isEmpty);
      expect(d.wujuh, isEmpty);
      expect(d.cases, isNotEmpty);
      final places = d.cases.expand((c) => c.places).join(' ');
      expect(places, contains('الإسراء'));
      expect(places, contains('الروم'));
      expect(places, contains('الشعراء'));
      // every place is in exactly one case, and each case says how it is read
      expect(d.cases.expand((c) => c.places), hasLength(3));
      expect(d.cases.every((c) => c.wujuh.isNotEmpty), isTrue);
    });

    Future<FarshiatDetail> detailOf(String word) async =>
        (await repo.detail(all.firstWhere((i) => i.word == word).id))!;

    test('one place stored in two rows is one case with two readings: الأوليان', () async {
      final d = await detailOf('الأوليان');
      expect(d.cases, hasLength(1));
      expect(d.cases.single.places, hasLength(1));
      expect(d.cases.single.wujuh.map((w) => w.id), [215, 216]);
    });

    test('a narrator who recites both ways is listed under both', () async {
      // أفئدة، إبراهيم 37: هشام has the ya, and without it as everyone else
      final d = await detailOf('أفئدة');
      final readings = d.cases.single.wujuh;
      expect(readings[0].readers, 'الرواة: هشام عن ابن عامر.');
      expect(readings[1].readers, 'الرواة: جميع القراء.');
    });

    test('a later row for one narrator corrects the first: مريم 8, حفص', () async {
      final d = (await repo.detail(691))!;
      final readings = d.cases.single.wujuh;
      expect(readings.map((w) => w.id), [2122, 2123, 2129]);
      expect(readings[0].readers, 'الرواة: حفص عن عاصم.');
      expect(readings[2].readers, isNot(contains('حفص')));
    });

    test('two words with a rule each are not exceptions of one another', () async {
      final d = await detailOf('مبينة / مبينات');
      expect(d.wujuh, hasLength(2));
      expect(d.moreRules.single, hasLength(2));
      expect(d.exceptions.join(' '), isNot(contains('كل القرآن')));
    });

    test('no place is listed in two cases', () async {
      for (final item in all) {
        final d = (await repo.detail(item.id))!;
        final places = [for (final c in d.cases) ...c.places];
        expect(places.toSet().length, places.length, reason: '${item.id} ${item.word}');
      }
    });

    test('an unknown id has no details', () async {
      expect(await repo.detail(-5), isNull);
    });

    test('every farsh has readable details: no codes, blanks or "null"', () async {
      for (final item in all) {
        final d = await repo.detail(item.id);
        expect(d, isNotNull, reason: item.word);
        final readings = [
          ...d!.wujuh,
          for (final r in d.moreRules) ...r,
          for (final c in d.cases) ...c.wujuh,
        ];
        expect(readings, isNotEmpty, reason: item.word);
        // "استثناء" is only for a farsh with a rule for the whole Quran
        if (d.cases.isNotEmpty) {
          expect(d.exceptions, isEmpty, reason: item.word);
          expect(d.wujuh, isEmpty, reason: item.word);
          expect(d.cases.every((c) => c.places.isNotEmpty), isTrue, reason: item.word);
        }
        final text = [
          d.word, d.shatbia, d.dora, ...d.exceptions,
          for (final c in d.cases) ...c.places,
          for (final w in readings) ...[w.text, w.comment, w.readers],
        ].join(' ');
        expect(text, isNot(contains('null')), reason: item.word);
        expect(text, isNot(contains('الرواة: .')), reason: item.word);
        expect(text, isNot(contains('..')), reason: item.word);
        expect(text, isNot(contains('ـ')), reason: item.word);
        // the letter codes of the source ("ب -قالون") are gone
        expect(RegExp(r'\S\s*-\s*[^\s\d]').hasMatch(readings.map((w) => w.readers).join(' ')),
            isFalse, reason: item.word);
      }
    });
  });
}

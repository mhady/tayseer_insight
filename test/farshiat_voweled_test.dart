import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tayseer_insight/services/farshiat_db.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';

/// With the Quran available (the app, unlike farshiat_db_test, loads it), the
/// places a farsh occurs in are read with the sura names and the quoted words
/// voweled.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('places name the sura with vowels and quote its words with vowels', () async {
    final quran = await VoweledQuran.load();
    final repo = SqliteFarshiatRepository(
      opener: () => databaseFactoryFfi.openDatabase(
        File('assets/data/farshiat.db').absolute.path,
        options: OpenDatabaseOptions(readOnly: true),
      ),
    );
    final all = await repo.items();
    final d = (await repo.detail(all.firstWhere((i) => i.word == 'كسفا').id))!;
    final places = d.cases.expand((c) => c.places).join(' | ');

    for (final plain in ['الإسراء', 'الروم', 'الشعراء']) {
      final voweled = quran.suraNameForPlain(plain)!;
      expect(voweled, isNot(plain));
      expect(places, contains('سورة $voweled'));
    }
    // The plain sura name is gone from the sentence (it is a substring of the
    // voweled one only without the vowels).
    expect(places, isNot(contains('سورة الروم،')));
    // The two places that quote their ayah are voweled; the third is a note
    // the data's authors wrote (no ayah number), which stays as it is.
    final quoted = RegExp('«([^»]*)»').allMatches(places).map((m) => m.group(1)!).toList();
    expect(quoted, hasLength(3));
    for (final q in quoted.take(2)) {
      expect(RegExp('[ً-ْ]').hasMatch(q), isTrue, reason: q);
    }
    expect(RegExp('[ً-ْ]').hasMatch(quoted.last), isFalse);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(VoweledQuran.resetForTest);

  test('has every sura name and ayah, with vowels', () async {
    final quran = await VoweledQuran.load();
    expect(quran.suraName(1), 'الفَاتِحَة');
    expect(quran.suraName(114), 'النَّاس');
    expect(quran.suraName(0), isNull);
    expect(quran.suraName(115), isNull);
    expect(quran.ayaText(1, 7), startsWith('صِرَٰطَ'));
    expect(quran.ayaText(1, 8), isNull);
    expect(quran.ayaText(1, 0), isNull);
  });

  final plain = (jsonDecode(File('assets/data/tafseer_json/1.json').readAsStringSync())
      as List).cast<Map>();

  test('has exactly the ayat of every sura that the app has', () async {
    final quran = await VoweledQuran.load();
    final last = <int, int>{};
    for (final item in plain) {
      final sura = int.parse(item['sura']);
      final aya = int.parse(item['ayah']);
      if (aya > (last[sura] ?? 0)) last[sura] = aya;
    }
    expect(last, hasLength(114));
    last.forEach((sura, count) {
      expect(quran.ayaText(sura, count), isNotNull, reason: 'last ayah of $sura');
      expect(quran.ayaText(sura, count + 1), isNull, reason: 'past the end of $sura');
    });
  });

  test('is the same wording as the plain text, only with vowels', () async {
    final quran = await VoweledQuran.load();
    // Compare the consonant skeleton: vowels, and the letters that the two
    // spellings write differently (hamza forms, alef, waw, yeh, ta marbuta), go.
    String skeleton(String s) => s
        .replaceAll(RegExp('[ً-ٰٟـ]'), '')
        .replaceAll(RegExp(r'[ءأإآٱاوىيئؤةه\s]'), '');
    var same = 0;
    for (final item in plain) {
      final voweled = quran.ayaText(int.parse(item['sura']), int.parse(item['ayah']));
      if (voweled != null && skeleton(voweled) == skeleton('${item['ayahtext']}')) same++;
    }
    // The few that differ are the opening letters of suras (الم ...), which the
    // two sources spell out differently.
    expect(same, greaterThan(plain.length * 0.95));
  });

  test('no Quranic annotation marks are left that the app font / TTS may not know', () {
    final raw = File('assets/data/quran_voweled.json').readAsStringSync();
    expect(RegExp('[\u06D6-\u06ED\u0657\u065E\u0656\u0671]').hasMatch(raw), isFalse);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:tayseer_insight/services/favorites_store.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late VoweledQuran quran;

  /// The first [n] words of an ayah exactly as the Quran file has them.
  String first(int sura, int aya, int n) =>
      quran.ayaText(sura, aya)!.split(' ').take(n).join(' ');

  setUp(() async {
    VoweledQuran.resetForTest();
    quran = await VoweledQuran.load();
  });

  group('voweledLabel', () {
    test('first words of an ayah, with the "..." kept', () {
      expect(
        quran.voweledLabel('ختم الله على قلوبهم وعلى سمعهم...', sura: 2, aya: 7),
        '${first(2, 7, 6)}...',
      );
    });

    test('the "(1)" ayah mark is kept and the words after it come from the next ayah', () {
      final v = quran.voweledLabel('الم(1)ذلك الكتاب لا ريب فيه هدى...', sura: 2, aya: 1)!;
      expect(v, startsWith('${quran.ayaText(2, 1)}(1)${first(2, 2, 2)}'));
      expect(v, endsWith('...'));
    });

    test('the number in front ("1)") is kept', () {
      expect(
        quran.voweledLabel('1)الحمد لله رب العالمين', sura: 1, aya: 1),
        '1)${quran.ayaText(1, 2)}',
      );
    });

    test('a word the Quran writes as one ("يا أيها") still matches', () {
      final v = quran.voweledLabel('يا أيها الناس اعبدوا ربكم الذي...', sura: 2, aya: 21)!;
      expect(v, startsWith(first(2, 21, 2)));
    });

    test('a doubled sun letter ("الليل" / "الَّيْلِ") still matches', () {
      final v = quran.voweledLabel('والضحى(1)والليل إذا سجى', sura: 93)!;
      expect(v, '${quran.ayaText(93, 1)}(1)${quran.ayaText(93, 2)}');
    });

    test('without an ayah in the hint, the sura is searched', () {
      expect(
        quran.voweledLabel('إن الله لا يستحيي أن يضرب مثلا ما...', sura: 2),
        '${first(2, 26, 8)}...',
      );
    });

    test('without any hint a quote of three words or more is found', () {
      final v = quran.voweledLabel('الم(1)الله لا إله إلا هو الحي...')!;
      expect(v, startsWith('${quran.ayaText(3, 1)}(1)${first(3, 2, 3)}'));
    });

    test('without any hint a short title is never taken for an ayah', () {
      expect(quran.voweledLabel('الأول'), isNull);
      // These two letters-wise match words of ayat ("ليجزي الله"), but a title
      // of two words proves nothing.
      expect(quran.voweledLabel('الجزء الأول'), isNull);
    });

    test('what is not a quote is left alone', () {
      expect(quran.voweledLabel('منهج القراءة في الختمة', sura: 2, aya: 1), isNull);
      expect(quran.voweledLabel('منهج القراءة في الختمة'), isNull);
      expect(quran.voweledLabel('الجزء الأول', sura: 2), isNull);
      expect(quran.voweledLabel('123', sura: 2, aya: 1), isNull);
      expect(quran.voweledLabel('', sura: 2, aya: 1), isNull);
    });

    test('a quote from the middle of the hinted ayah', () {
      final words = quran.ayaText(2, 7)!.split(' ');
      expect(
        quran.voweledLabel('وعلى أبصارهم غشاوة', sura: 2, aya: 7),
        words.sublist(6, 9).join(' '),
      );
    });

    test('an ayah of the hinted sura outside the hint is still found', () {
      expect(quran.voweledLabel('ختم الله على قلوبهم', sura: 2, aya: 1), first(2, 7, 4));
    });

    test('works with no Quran loaded', () {
      expect(VoweledQuran.empty.voweledLabel('ختم الله على قلوبهم', sura: 2, aya: 7), isNull);
      expect(VoweledQuran.empty.itemLabel({'text': 'نص', 'file': 'S002A007.mp3'}), 'نص');
    });
  });

  group('itemLabel', () {
    test('uses the sura and ayah in the file name as the hint', () {
      expect(
        quran.itemLabel({
          'file': 'S002A007I.mp3',
          'text': 'ختم الله على قلوبهم وعلى سمعهم...',
        }),
        '${first(2, 7, 6)}...',
      );
    });

    test('keeps a text that is not a quote', () {
      expect(quran.itemLabel({'file': 'x.mp3', 'text': 'منهج القراءة في الختمة'}),
          'منهج القراءة في الختمة');
      expect(quran.itemLabel({'file': 'S001A001.mp3', 'text': 'الجزء الأول'}), 'الجزء الأول');
    });

    test('voweles the sura names a title mentions', () {
      expect(quran.itemLabel({'file': 'S021A001_A029.mp3', 'text': 'أول سورة الأنبياء'}),
          'أول سورة ${quran.suraName(21)}');
      expect(quran.itemLabel({'file': 'x.mp3', 'text': 'سورة آل عمران كاملة'}),
          'سورة ${quran.suraName(3)} كاملة');
    });

    test('a map without text gives an empty label', () {
      expect(quran.itemLabel({'file': 'S001A001.mp3'}), '');
    });
  });

  group('locationOfFile', () {
    test('reads sura and ayah', () {
      expect(VoweledQuran.locationOfFile('S002A004I.mp3'), (sura: 2, aya: 4));
      expect(VoweledQuran.locationOfFile('S001A001-A002.mp3'), (sura: 1, aya: 1));
      expect(VoweledQuran.locationOfFile('S073 المزمل.mp3'), (sura: 73, aya: null));
      expect(VoweledQuran.locationOfFile('003- سورة آل عمران كاملة.mp3'), isNull);
      expect(VoweledQuran.locationOfFile('S999A001.mp3'), isNull);
      expect(VoweledQuran.locationOfFile(''), isNull);
    });
  });

  group('sura names', () {
    test('any spelling finds the voweled name and the number', () {
      expect(quran.suraNameForPlain('الواقعة'), quran.suraName(56));
      expect(quran.suraNameForPlain('آل عمران'), quran.suraName(3));
      expect(quran.suraNameForPlain('الإنفطار'), quran.suraName(82));
      expect(quran.suraOrderForPlain('الإنفطار'), 82);
      expect(quran.suraNameForPlain('*'), isNull);
      expect(quran.suraNameForPlain('ليست سورة'), isNull);
    });

    test('every plain name the farshiat data uses is known', () {
      for (final name in ['البقرة', 'الإنفطار', 'المؤمنون', 'ق', 'يس', 'الحجرات']) {
        expect(quran.suraNameForPlain(name), isNotNull, reason: name);
      }
    });
  });

  group('ayaStart', () {
    test('first words, with or without the ellipsis', () {
      expect(quran.ayaStart(2, 255, ellipsis: false), first(2, 255, 3));
      expect(quran.ayaStart(2, 255), '${first(2, 255, 3)}...');
      expect(quran.ayaStart(1, 3), quran.ayaText(1, 3));
      expect(quran.ayaStart(1, 99), isNull);
    });
  });

  group('favourites', () {
    test('a favourite saved with plain text is shown voweled', () {
      const entry = FavoriteEntry(sora: 2, aya: 255, label: 'البقرة(255) الله لا إله');
      expect(
        FavoritesStore.labelFor([entry, null, null, null, null], 0, quran: quran),
        '${quran.suraName(2)}(255) ${first(2, 255, 3)}',
      );
    });

    test('without the Quran, or for an unknown ayah, the saved label stays', () {
      const entry = FavoriteEntry(sora: 2, aya: 255, label: 'البقرة(255) الله لا إله');
      const unknown = FavoriteEntry(sora: 2, aya: 999, label: 'قديم');
      final entries = [entry, unknown, null, null, null];
      expect(FavoritesStore.labelFor(entries, 0), 'البقرة(255) الله لا إله');
      expect(FavoritesStore.labelFor(entries, 1, quran: quran), 'قديم');
      expect(FavoritesStore.labelFor(entries, 2, quran: quran), 'المفضلة الثالثة');
    });
  });
}

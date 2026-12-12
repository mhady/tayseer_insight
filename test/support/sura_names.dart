import 'package:tayseer_insight/services/favorites_store.dart';
import 'package:tayseer_insight/services/voweled_quran.dart';

/// Sura names as the app shows and speaks them: with vowels.
const String fatiha = 'الفَاتِحَة';
const String anfal = 'الأَنْفَال';
const String baqara = 'البَقَرَة';
const String ikhlas = 'الإِخْلَاص';
const String nas = 'النَّاس';
const String falaq = 'الفَلَق';

/// The favourite the tests seed ("البقرة(255) الله لا إله", plain text, as
/// earlier versions saved it) as the Favorites screen and the picker show it
/// now: rebuilt from the sura and ayah numbers, with vowels.
Future<String> baqara255Label() async => FavoritesStore.voweledLabelOf(
      const FavoriteEntry(sora: 2, aya: 255, label: ''),
      await VoweledQuran.load(),
    )!;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:tayseer_insight/utils/log.dart';
import 'package:tayseer_insight/app/theme.dart';
import 'package:tayseer_insight/screens/home.dart';
import 'package:tayseer_insight/screens/settings.dart';
import 'package:tayseer_insight/services/readers_store.dart';
import 'package:tayseer_insight/services/tashaboh_store.dart';
import 'package:tayseer_insight/services/taqdemat_store.dart';
import './screens/subpage.dart';
import './screens/tashabohat.dart';
import './screens/favorites.dart';
import './screens/qare2Settings.dart';
import 'screens/tafseer_settings.dart';
import './screens/extraspage.dart';
import './screens/taqdemat.dart';
import './screens/sura_subpage.dart';
import './screens/shwahedSettings.dart';
import './screens/khatamat.dart';
import './screens/voice_search.dart';
import './screens/farshiat.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Media notification, lock-screen and headset controls, background playback.
  // The app still starts (without those) if this fails.
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.isgapps.tayseer_insight.audio',
      androidNotificationChannelName: 'تشغيل الصوت',
      androidNotificationOngoing: true,
    );
  } catch (e) {
    log('background audio init failed: $e');
  }
  // Refresh the readers list from the server in the background; the screens
  // use the bundled / previously downloaded copy until it arrives.
  unawaited(ReadersStore.refresh());
  // Same for the tashabohat list: the bundled copy is used until a newer one
  // is downloaded (or for good, when offline).
  unawaited(TashabohStore.refresh());
  unawaited(TaqdematStore.refresh());
  runApp(const TayseerApp());
}

class TayseerApp extends StatelessWidget {
  const TayseerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'تيسير القراءات للمكفوفين',
      theme: AppTheme.light,
      // Arabic locale => right-to-left layout, Arabic framework strings, and
      // swipe order / grid order that match how Arabic readers navigate.
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      initialRoute: 'Home',
      routes: {
        'Home': (context) => Home(),
        'settings': (context) => Settings(),
        'subPage': (context) => SubPage(),
        'tashabohat': (context) => const Tashabohat(),
        'favorites': (context) => Favorites(),
        'qare2Settings': (context) => Qare2Settings(),
        'tafseerSettings': (context) => TafseerSettings(),
        'extraspage': (context) => Extras(),
        'taqdemat': (context) => const Taqdemat(),
        'suraSubpage': (context) => SuraPage(),
        'shwahedSettings': (context) => ShwahedSettings(),
        'Khatamat': (context) => Khatamat(),
        'voiceSearch': (context) => const VoiceSearch(),
        'farshiat': (context) => const FarshiatSearch(),
        'farshiatDetails': (context) => const FarshiatDetails(),
      },
    );
  }
}

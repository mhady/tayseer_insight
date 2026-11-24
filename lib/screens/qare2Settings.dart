import 'package:tayseer_insight/utils/log.dart';
import 'package:flutter/material.dart';
import 'package:tayseer_insight/widgets/app_scaffold.dart';
import 'package:tayseer_insight/app/theme.dart';
import 'package:tayseer_insight/services/local_audio.dart';
import 'package:tayseer_insight/utils/announcer.dart';
import 'package:tayseer_insight/services/settings_store.dart';

import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:tayseer_insight/globals.dart' as globals;
import 'package:tayseer_insight/widgets/loading_view.dart';
// import 'package:simple_permissions/simple_permissions.dart';
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';


class Qare2Settings extends StatefulWidget {
  @override
  State<StatefulWidget> createState() {
    return Qare2SettingsState();
  }
}

class Qare2SettingsState extends State<Qare2Settings> {
  List<Map>? _myQare2;
  String local = "محلي - ";
  String? savedQare2 = "";

  /// Readers whose recitations are downloaded on this phone.
  final Set<String> _downloaded = {};

  @override
  void initState() {
    super.initState();
    _loadLocalJsonData();
    getQare2();
  }

  Future<void> _loadLocalJsonData() async {
    final json = await rootBundle.loadString("assets/data/switch_n.json");
    final readers = List<Map>.from(jsonDecode(json) as List);
    if (!mounted) return;
    setState(() => _myQare2 = readers);

    // Mark the readers that are downloaded (same folders the player uses).
    final folders = {for (final r in readers) r["folder"].toString()};
    final found = await Future.wait(folders.map((f) async => (f, await LocalAudio.hasReader(f))));
    if (!mounted) return;
    setState(() => _downloaded.addAll([for (final (f, yes) in found) if (yes) f]));
  }

  String checkLocal(String folder) => _downloaded.contains(folder) ? local : " ";

/////////////////////SAVE CHOOSEN QARE2 IN SHARED PREFRENCES////////////////////
  saveQare2() => SettingsStore.saveReader(globals.qre2Folder);

/////////////////////GET CHOOSEN QARE2 IN SHARED PREFRENCES////////////////////
  getQare2() async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    savedQare2 = prefs.getString('Qare2') ;
    if (savedQare2 == null) {
      savedQare2 = "ATolbaHfs";
    } else {
      globals.qre2Folder = savedQare2!;
    }

    log(globals.qre2Folder);
    log(savedQare2);
  }

  @override
  Widget build(BuildContext context) {
    if (_myQare2 == null) return const LoadingView();
    return AppScaffold(
      title: 'اختر قارئ',
      body: SingleChildScrollView(
        child: Material(
          // Solid card behind the list so the text never sits on the ornate pattern.
          // Material (not a coloured Container) so focus / press highlights stay visible.
          color: AppColors.parchment,
          child: Column(
            children: _myQare2!
                .map((t) => RadioListTile<String>(
                      autofocus: _myQare2!.indexOf(t) == 0,
                      title: RichText(
                        textAlign: TextAlign.start,
                        text: TextSpan(
                          children: <TextSpan>[
                            TextSpan(
                                text: checkLocal(t["folder"].toString()),
                                style: TextStyle(
                                    fontSize: 23.0,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.green[900])),
                            TextSpan(
                                text: '${t["shikh"]} - ${t["khatma"]} - ${t["text"]}',
                                style: TextStyle(
                                    fontSize: 23.0,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.brown[900])),
                          ],
                        ),
                      ),
                      groupValue: globals.qre2Folder,
                      value: t["folder"].toString(),
                      controlAffinity: ListTileControlAffinity.trailing,
                      onChanged: (val) {
                        setState(() {
                          globals.qre2Folder = val as String;
                          saveQare2();
                          Announcer.sayArabic(
                              'تم اختيار القارئ ${t["shikh"]} - ${t["khatma"]}');
                          Navigator.of(context).pop();
                        });
                      },
                      activeColor: Colors.brown[900],
                    ))
                .toList(),
          ),
        ),
      ),
    );
  }
}

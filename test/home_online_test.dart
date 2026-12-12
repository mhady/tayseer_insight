import 'support/sura_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/main.dart';
import 'package:tayseer_insight/services/connectivity.dart';

/// Home is voice search when the phone is online. (One boot of the real Home in
/// this file: see the note in widget_test.dart about large asset loads.)
void main() {
  testWidgets('online: Home opens on voice search, with a way to the sura index',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    rootBundle.clear();
    Connectivity.checker = () async => true;
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const TayseerApp());
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.text('اضغط وتحدث').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    expect(find.text('اضغط وتحدث'), findsOneWidget);
    expect(find.text('فهرس السور'), findsOneWidget);
    expect(find.text('المفضلات'), findsOneWidget); // bottom bar is still there
    expect(find.textContaining('$fatiha\nالى'), findsNothing);

    await tester.tap(find.text('فهرس السور'));
    await tester.pumpAndSettle();
    expect(find.textContaining('$fatiha\nالى'), findsOneWidget);
    expect(find.text('اضغط وتحدث'), findsNothing);

    // The voice button on the index goes back to voice search.
    await tester.tap(find.text('البحث الصوتي عن سورة أو آية'));
    await tester.pumpAndSettle();
    expect(find.text('اضغط وتحدث'), findsOneWidget);
  });
}

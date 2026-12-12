import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Canned server responses for the Khadamat / Khatamat screens.
http.Client fakeServer({bool brokenReaderFile = false}) {
  String json(Object o) => jsonEncode(o);
  return MockClient((request) async {
    final url = request.url.toString();
    String body;
    if (url.endsWith('khedma.json')) {
      body = 'khedma=${json([
            {'name': 'التقدمات الصغرى', 'path': 'addons.quraat.info'},
            {'name': 'خدمة أخرى', 'path': 'other.quraat.info'},
            {'name': 'أوائل الآيات', 'path': 'quotes.quraat.info'},
          ])}';
    } else if (url == 'https://addons.quraat.info/MP3Files.json') {
      body = json([
        {'text': 'تقدمة الفاتحة', 'file_id': 'id1', 'file': 'x/S001A001I.mp3'},
        {'text': 'تقدمة البقرة', 'file_id': 'id2', 'file': 'x/S002A055I.mp3'},
        {'text': 'تقدمة آل عمران', 'file_id': 'id3', 'file': 'x/S003A001I.mp3'},
      ]);
    } else if (url == 'https://quotes.quraat.info/MP3Files.json') {
      // Recordings labelled with the first words of their ayah, plain (as the
      // server has them), and one that is not a quote.
      body = json([
        {
          'text': 'ختم الله على قلوبهم وعلى سمعهم...',
          'file_id': 'q1',
          'file': 'S002A007I.mp3',
        },
        {'text': 'الجزء الأول', 'file_id': 'q2', 'file': 'x.mp3'},
      ]);
    } else if (url.endsWith('khatma.json')) {
      body = 'khatma=${json([
            {'name': 'ختمة مع بيانات', 'path': 'k1.quraat.info', 'hasDB': '1'},
            {'name': 'ختمة بسيطة', 'path': 'k2.quraat.info', 'hasDB': '0'},
            {'name': 'ختمة بأوائل الآيات', 'path': 'quotes.quraat.info', 'hasDB': '0'},
          ])}';
    } else if (url == 'https://k1.quraat.info/MP3FilesWithReaderAuditor.json') {
      body = brokenReaderFile
          ? '<html>not json</html>'
          : json([
              {
                'text': 'الجزء الأول',
                'file_id': 'k1a',
                'reader_name': 'أحمد',
                'auditor_name': 'علي'
              },
              {
                'text': 'الجزء الثاني',
                'file_id': 'k1b',
                'reader_name': 'محمد',
                'auditor_name': 'عمر'
              },
            ]);
    } else if (url == 'https://k1.quraat.info/MP3Files.json' ||
        url == 'https://k2.quraat.info/MP3Files.json') {
      body = json([
        {'text': 'الجزء الأول', 'file_id': 'plain1'},
        {'text': 'الجزء الثاني', 'file_id': 'plain2'},
      ]);
    } else {
      return http.Response('not found', 404);
    }
    return http.Response.bytes(utf8.encode(body), 200);
  });
}

class Harness {
  Harness(this.routes);
  final Map<String, WidgetBuilder> routes;
  final navigatorKey = GlobalKey<NavigatorState>();

  Widget get app => MaterialApp(
        navigatorKey: navigatorKey,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: Text('الرئيسية-stub')),
        onGenerateRoute: (s) => MaterialPageRoute(
          settings: s,
          builder: (c) => routes[s.name]?.call(c) ?? Scaffold(body: Text('stub:${s.name}')),
        ),
      );

  NavigatorState get nav => navigatorKey.currentState!;

  Future<void> open(WidgetTester tester, String route, {Object? arguments}) async {
    nav.pushNamed(route, arguments: arguments);
    await tester.pumpAndSettle();
  }
}

Future<void> waitFor(WidgetTester tester, Finder finder, {int tries = 100}) async {
  for (var i = 0; i < tries && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
  expect(finder, findsWidgets, reason: 'timed out waiting for the expected widget');
}


import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/services/tashaboh_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map entry(String id, String text, List<String> members) => {
        'tashaboh_id': id,
        'text': text,
        'hint': 'فرق',
        'tshabohat': members,
      };

  final newList = [
    entry('S001A001', 'جديد', ['S001A001', 'S002A002']),
  ];

  http.Response ok(Object body, {Map<String, String> headers = const {}}) =>
      http.Response.bytes(utf8.encode(body is String ? body : jsonEncode(body)), 200,
          headers: headers);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TashabohStore.resetForTest();
  });

  group('AyaRef / index', () {
    test('ids parse, including the trailing underscore of second groups', () {
      expect(AyaRef.tryParse('S007A059'), const AyaRef(7, 59));
      expect(AyaRef.tryParse('S007A059_'), const AyaRef(7, 59));
      for (final bad in [null, 5, '', 'S000A001', 'S115A001', 'S001A000', 'x', 'S1A']) {
        expect(AyaRef.tryParse(bad), isNull, reason: '$bad');
      }
    });

    test('malformed entries are skipped, the rest is kept', () {
      final index = TashabohIndex.parse([
        entry('S001A001', 'ok', ['S001A001', 'S002A002', 'S002A002', 'junk']),
        entry('S003A003', 'single', ['S003A003']),
        {'tashaboh_id': 'S004A004'},
        'not a map',
      ]);
      expect(index.groups, hasLength(1));
      expect(index.groups.single.members, [const AyaRef(1, 1), const AyaRef(2, 2)]);
    });
  });

  group('bundled copy', () {
    test('is used when nothing was downloaded', () async {
      final index = await TashabohStore.index();
      expect(index.groups.length, greaterThan(100));

      // The example from the design: مالكم من إله غيره, 9 ayat, seen from 23:32.
      final groups = index.groupsFor(23, 32);
      expect(groups, hasLength(1));
      expect(groups.single.text, 'مالكم من إله غيره');
      expect(groups.single.members, hasLength(9));
      expect(index.countFor(23, 32), 9);
    });

    test('an ayah in two groups gets both; one in none gets nothing', () async {
      final index = await TashabohStore.index();
      expect(index.groupsFor(2, 62), hasLength(2));
      expect(index.countFor(2, 62), greaterThan(index.groupsFor(2, 62).first.members.length - 1));
      expect(index.groupsFor(1, 1), isEmpty);
      expect(index.countFor(1, 1), 0);
    });

    test('المائدة 40 is in both of its groups: ألم تعلم أن, and يغفر لمن يشاء', () async {
      final index = await TashabohStore.index();
      final texts = index.groupsFor(5, 40).map((g) => g.text).toList();
      expect(texts, ['ألم تعلم أن', 'يغفر لمن يشاء ويعذب من يشاء']);
      // 4 + 6 ayat, the ayah itself counted once
      expect(index.countFor(5, 40), 9);
      // the typo of the old list: النساء 40 is not part of it
      expect(index.groupsFor(4, 40), isEmpty);
    });

    test('every bundled entry is valid', () async {
      final raw = jsonDecode(File('assets/data/tashaboh.json').readAsStringSync()) as List;
      expect((await TashabohStore.index()).groups, hasLength(raw.length));
    });
  });

  group('refresh', () {
    test('a changed server file replaces the bundled one and survives a restart', () async {
      final changed = await TashabohStore.refresh(
        client: MockClient((_) async => ok(newList, headers: {'etag': '"v2"'})),
      );
      expect(changed, isTrue);
      expect((await TashabohStore.index()).groups.single.text, 'جديد');

      TashabohStore.resetForTest();
      expect((await TashabohStore.index()).groups.single.text, 'جديد');
    });

    test('the file is accepted with a BOM', () async {
      final changed = await TashabohStore.refresh(
        client: MockClient((_) async => ok('﻿${jsonEncode(newList)}')),
      );
      expect(changed, isTrue);
    });

    test('next run asks "unchanged since?" and a 304 changes nothing', () async {
      await TashabohStore.refresh(
        client: MockClient((_) async => ok(newList, headers: {
              'etag': '"v2"',
              'last-modified': 'Sat, 05 Dec 2026 14:46:43 GMT',
            })),
      );

      late http.BaseRequest seen;
      final changed = await TashabohStore.refresh(
        client: MockClient((request) async {
          seen = request;
          return http.Response('', 304);
        }),
      );
      expect(changed, isFalse);
      expect(seen.headers['If-None-Match'], '"v2"');
      expect(seen.headers['If-Modified-Since'], 'Sat, 05 Dec 2026 14:46:43 GMT');
      expect((await TashabohStore.index()).groups.single.text, 'جديد');
    });

    test('a server file equal to the bundled one is not "an update"', () async {
      final bundled = File('assets/data/tashaboh.json').readAsStringSync();
      final changed = await TashabohStore.refresh(
        client: MockClient((_) async => ok(bundled, headers: {'etag': '"same"'})),
      );
      expect(changed, isFalse);
      // ...but it is remembered, so the next run can be a cheap 304.
      late http.BaseRequest seen;
      await TashabohStore.refresh(client: MockClient((request) async {
        seen = request;
        return http.Response('', 304);
      }));
      expect(seen.headers['If-None-Match'], '"same"');
    });

    test('offline, HTTP errors and unusable files keep the current copy', () async {
      await TashabohStore.refresh(client: MockClient((_) async => ok(newList)));

      final attempts = <http.Client>[
        MockClient((_) async => throw const SocketException('offline')),
        MockClient((_) async => http.Response('', 500)),
        MockClient((_) async => http.Response('', 404)),
        MockClient((_) async => ok('<html>captive portal</html>')),
        MockClient((_) async => ok('{"not":"a list"}')),
        MockClient((_) async => ok('[]')),
        MockClient((_) async => ok([entry('S001A001', 'x', ['S001A001'])])),
      ];
      for (final client in attempts) {
        expect(await TashabohStore.refresh(client: client), isFalse);
      }
      expect((await TashabohStore.index()).groups.single.text, 'جديد');
    });

    test('a rejected file does not store validators', () async {
      await TashabohStore.refresh(
          client: MockClient((_) async => ok('<html>', headers: {'etag': '"junk"'})));
      late http.BaseRequest seen;
      await TashabohStore.refresh(client: MockClient((request) async {
        seen = request;
        return http.Response('', 500);
      }));
      expect(seen.headers.containsKey('If-None-Match'), isFalse);
    });

    test('a corrupt stored copy is dropped with its validators', () async {
      SharedPreferences.setMockInitialValues({
        'tashaboh_json': '<<< not json',
        'tashaboh_etag': '"stale"',
      });
      expect((await TashabohStore.index()).groups.length, greaterThan(100));

      late http.BaseRequest seen;
      await TashabohStore.refresh(client: MockClient((request) async {
        seen = request;
        return http.Response('', 500);
      }));
      expect(seen.headers.containsKey('If-None-Match'), isFalse);
    });
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tayseer_insight/services/readers_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  http.Client server(String body, {int status = 200}) => MockClient(
        (_) async => http.Response.bytes(utf8.encode(body), status),
      );

  const reader = '{"shikh":"جديد","khatma":"x","folder":"NewOne","tosura":"114","toaya":"006"}';

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ReadersStore.resetForTest();
  });

  test('without a download, the bundled list is used', () async {
    final readers = await ReadersStore.load();
    expect(readers.any((r) => r['folder'] == 'ATolbaHfs'), isTrue);
  });

  test('a changed server list (with the alkobra= prefix and BOM) replaces the bundled one', () async {
    final changed = await ReadersStore.refresh(client: server('﻿alkobra=[$reader]'));
    expect(changed, isTrue);
    expect((await ReadersStore.load()).single['folder'], 'NewOne');

    // Survives a restart: forget memory, read the stored copy.
    ReadersStore.resetForTest();
    expect((await ReadersStore.load()).single['folder'], 'NewOne');
  });

  test('an identical server list changes nothing', () async {
    await ReadersStore.refresh(client: server('alkobra=[$reader]'));
    expect(await ReadersStore.refresh(client: server('alkobra=[ $reader ]')), isFalse);
  });

  test('offline, an HTTP error, junk or an invalid list keep the current list', () async {
    final before = await ReadersStore.load();
    expect(await ReadersStore.refresh(client: server('', status: 500)), isFalse);
    expect(await ReadersStore.refresh(client: server('<html>')), isFalse);
    expect(await ReadersStore.refresh(client: server('alkobra=[]')), isFalse);
    expect(await ReadersStore.refresh(client: server('alkobra=[{"shikh":"x"}]')), isFalse);
    expect(await ReadersStore.load(), before);
  });
}

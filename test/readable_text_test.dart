import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tayseer_insight/widgets/app_dialog.dart';

String _squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

void main() {
  group('readingChunks', () {
    test('short text stays one piece', () {
      expect(readingChunks('هذا نص قصير.'), ['هذا نص قصير.']);
    });

    test('empty and blank text give no pieces', () {
      expect(readingChunks(''), isEmpty);
      expect(readingChunks('  \r\n  \n '), isEmpty);
    });

    test('lines are never merged', () {
      expect(readingChunks('سطر أول\r\n  سطر ثان\rسطر ثالث'),
          ['سطر أول', 'سطر ثان', 'سطر ثالث']);
    });

    test('sentences and «entries» are merged only up to the limit', () {
      const text = '«الم» حروف مقطعة. «ذلك» اسم إشارة. «الكتاب» بدل من اسم الإشارة.';
      expect(readingChunks(text, max: 1000), [text]);
      final small = readingChunks(text, max: 30);
      expect(small.length, greaterThan(1));
      expect(small.every((c) => c.length <= 30), isTrue);
      expect(_squash(small.join(' ')), _squash(text));
    });

    test('one endless sentence is wrapped at spaces', () {
      final text = List.filled(200, 'كلمة').join(' ');
      final chunks = readingChunks(text, max: 100);
      expect(chunks.every((c) => c.length <= 100), isTrue);
      expect(_squash(chunks.join(' ')), text);
    });

    test('no i\'rab in the app is lost or left as one huge block', () {
      final files = Directory('assets/data/e3rab_jsons')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'));
      for (final f in files) {
        final list = jsonDecode(utf8.decode(f.readAsBytesSync()).replaceFirst('﻿', '')) as List;
        for (final e in list) {
          final text = '${(e as Map)['e3rab'] ?? ''}';
          final chunks = readingChunks(text);
          expect(chunks.every((c) => c.length <= 300), isTrue, reason: f.path);
          expect(_squash(chunks.join(' ')), _squash(text), reason: f.path);
        }
      }
    });
  });
}

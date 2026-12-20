import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/core/sync/serialization/backup_serializer.dart';
import 'package:lifeos/core/sync/serialization/canonical_json.dart';

/// 2026-12-20 ফোনে sync আটকেছিল: unsupported_value, stage snapshot।
/// Hive-এ থাকতে পারে এমন সব ধরনের value দিয়েও snapshot আটকাবে না।
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('lifeos_unsupported_');
    Hive.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    try {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('canonical json handles every Hive-storable value', () {
    final deep = <String, Object?>{'leaf': 1};
    var nested = deep;
    for (var i = 0; i < 30; i++) {
      nested = <String, Object?>{
        'children': [nested],
      };
    }
    final encoded = CanonicalJson.encode(<String, Object?>{
      'bytes': Uint8List.fromList([1, 2, 3, 255]),
      'nan': double.nan,
      'inf': double.infinity,
      'negInf': double.negativeInfinity,
      'bigInt': 9223372036854775807,
      'intKeys': <int, String>{1: 'a', 2: 'b'},
      'set': <String>{'b', 'a'},
      'when': DateTime.utc(2026, 12, 20),
      'deep': nested,
    });
    expect(encoded, contains('base64'));
    expect(encoded, contains('NaN'));
  });

  test('snapshot survives odd shapes in real boxes', () async {
    final deenMeta = await Hive.openBox<dynamic>('deen_meta');
    final salah = await Hive.openBox<dynamic>('salah_log');
    final amal = await Hive.openBox<dynamic>('amal_log');
    final noteMeta = await Hive.openBox<dynamic>('note_meta');
    final versions = await Hive.openBox<dynamic>('notes_versions');
    final trees = await Hive.openBox<dynamic>('ai_trees');
    final settings = await Hive.openBox<dynamic>('settings');
    final bazar = await Hive.openBox<dynamic>('bazar');

    // শিবির/সিলেবাস/বইয়ের নতুন data, নানা আকারে।
    await deenMeta.put('shibir_day_2026-12-20', <String, Object?>{
      'counts': <int, int>{1: 5, 2: 3},
      'ratio': double.nan,
      'signature': Uint8List.fromList([9, 8, 7]),
      'at': DateTime.utc(2026, 12, 20, 19),
    });
    await deenMeta.put('book_progress_x', 42);
    await salah.put('2026-12-20', 'fajr_done');
    await amal.put('2026-12-20', <Object?>['adhkar', 33]);
    await noteMeta.put('n1', 'plain-string-meta');
    await versions.put('n1', <String, Object?>{'v': 1});
    // গভীর nested tree (আগে depth 16-তে আটকাত)।
    var node = <String, Object?>{'title': 'leaf'};
    for (var i = 0; i < 12; i++) {
      node = <String, Object?>{
        'title': 'n$i',
        'children': [node],
      };
    }
    await trees.put('n_note1', <String, Object?>{
      'title': 'Tree',
      'nodes': [node],
    });
    await settings.put('budgets', <String, Object?>{'food': double.infinity});
    await bazar.put('lists', <Object?>[
      <String, Object?>{'id': 'l1', 'total': double.nan},
    ]);

    final snapshot = BackupSerializer(deviceTag: 'test').serialize(
      boxes: const [
        'deen_meta',
        'salah_log',
        'amal_log',
        'note_meta',
        'notes_versions',
        'ai_trees',
        'settings',
        'bazar',
      ],
      now: DateTime.utc(2026, 12, 20, 19, 30),
    );
    expect(
      snapshot.blockingIssues,
      isEmpty,
      reason: snapshot.blockingIssues
          .map((i) => '${i.code} ${i.box} ${i.detail}')
          .join('; '),
    );
    expect(snapshot.ok, isTrue);
    expect(snapshot.recordCount, greaterThan(0));
    // পুরো snapshot canonical JSON-এও যাবে।
    expect(snapshot.toCanonicalJson(), isNotEmpty);
  });
}

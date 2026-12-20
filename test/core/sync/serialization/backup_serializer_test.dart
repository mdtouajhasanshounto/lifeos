import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/serialization/backup_serializer.dart';
import 'package:lifeos/core/sync/serialization/canonical_json.dart';
import 'package:lifeos/core/sync/serialization/record_envelope.dart';
import 'package:lifeos/core/sync/sync_status.dart';

late Directory tempDir;

Future<void> initHive() async {
  tempDir = await Directory.systemTemp.createTemp('lifeos_serializer_');
  Hive.init(tempDir.path);
}

Future<void> closeAndDelete() async {
  await Hive.close();
  try {
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  } catch (_) {
    // Windows may keep a handle briefly; the OS temp dir is disposable.
  }
}

final DateTime fixedNow = DateTime.utc(2026, 11, 14, 12);

List<RecordEnvelope> envelopesOf(BackupSnapshot snapshot) => [
  for (final module in snapshot.modules.values)
    for (final shard in module.shards)
      for (final record in shard.records) record.envelope,
];

Set<String> idsOf(BackupSnapshot snapshot) =>
    envelopesOf(snapshot).map((envelope) => envelope.id).toSet();

List<SerializationIssue> issuesWith(BackupSnapshot snapshot, String code) =>
    snapshot.issues.where((issue) => issue.code == code).toList();

/// Canonical JSON of the record payloads only (no exclusion evidence).
String dataJsonOf(BackupSnapshot snapshot) =>
    CanonicalJson.encode(<String, Object?>{
      for (final envelope in envelopesOf(snapshot))
        '${envelope.box}:${envelope.id}': envelope.data,
    });

void main() {
  setUp(initHive);
  tearDown(closeAndDelete);

  test(
    'serialization is deterministic and never writes to the boxes',
    () async {
      final notes = await Hive.openBox<dynamic>('notes');
      final settings = await Hive.openBox<dynamic>('settings');
      final deen = await Hive.openBox<dynamic>('deen_settings');
      final collections = await Hive.openBox<dynamic>('collection_items');

      await notes.put(0, <String, Object?>{
        'id': 'n1',
        'title': 'First',
        'content': 'Body 🙂',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-02T00:00:00.000Z',
      });
      await notes.put(1, <String, Object?>{
        'id': 'n2',
        'title': 'Second',
        'content': 'More',
      });
      await settings.put('theme_index', 2);
      await deen.put('method', 'karachi');
      await deen.put('lat', 23.8103);
      await deen.put('lng', 90.4125);
      await collections.put('c1', <String, Object?>{
        'id': 'c1',
        'title': 'Book',
        'coverImagePath': '/data/cover.jpg',
      });

      final before = <String, Map<dynamic, dynamic>>{
        'notes': notes.toMap(),
        'settings': settings.toMap(),
        'deen_settings': deen.toMap(),
        'collection_items': collections.toMap(),
      };

      final serializer = BackupSerializer(deviceTag: 'dev00001');
      final requested = <String>[
        'notes',
        'settings',
        'deen_settings',
        'collection_items',
      ];
      final first = serializer.serialize(boxes: requested, now: fixedNow);
      final second = serializer.serialize(boxes: requested, now: fixedNow);

      expect(
        first.ok,
        isTrue,
        reason: first.issues.map((i) => i.detail).join(),
      );
      expect(second.toCanonicalJson(), first.toCanonicalJson());
      expect(first.createdAt, '2026-11-14T12:00:00.000Z');
      expect(idsOf(first), {
        'n1',
        'n2',
        'settings:theme_index',
        'deen_settings:method',
        'c1',
      });

      // Read-only guarantee: values and keys are unchanged.
      expect(notes.toMap(), equals(before['notes']));
      expect(settings.toMap(), equals(before['settings']));
      expect(deen.toMap(), equals(before['deen_settings']));
      expect(collections.toMap(), equals(before['collection_items']));
      expect(notes.length, 2);
      expect(deen.length, 3);

      // Privacy exclusions hold in the serialized bytes.
      final json = first.toCanonicalJson();
      expect(json.contains('"lat"'), isFalse);
      expect(json.contains('"lng"'), isFalse);
      expect(json.contains('23.8103'), isFalse);
      expect(json.contains('/data/cover.jpg'), isFalse);
      // Exclusion evidence records the *field name* that was dropped, so the
      // payload itself is what must be free of the removed fields.
      final payloadJson = dataJsonOf(first);
      expect(payloadJson.contains('coverImagePath'), isFalse);
      expect(payloadJson.contains('"lat"'), isFalse);
      expect(payloadJson.contains('"lng"'), isFalse);
      expect(
        issuesWith(first, SyncErrorCodes.excludedRecord).length,
        2,
        reason: 'both deen precise-location keys are excluded records',
      );
      final collectionRecord = first.modules['collections']!.shards
          .expand((shard) => shard.records)
          .firstWhere((record) => record.envelope.id == 'c1');
      expect(
        collectionRecord.exclusions.map((item) => item.path),
        contains('coverImagePath'),
      );
    },
  );

  test('only processed inbox items are exported', () async {
    final inbox = await Hive.openBox<dynamic>('inbox');
    await inbox.put(0, <String, Object?>{
      'id': 'i1',
      'text': 'not saved',
      'receivedAt': '2026-01-01T00:00:00.000Z',
      'processed': false,
    });
    await inbox.put(1, <String, Object?>{
      'id': 'i2',
      'path': '/data/user/pic.jpg',
      'text': 'saved',
      'receivedAt': '2026-01-02T00:00:00.000Z',
      'processed': true,
    });

    final snapshot = BackupSerializer(deviceTag: 'dev00001')
        .serialize(boxes: const ['inbox'], now: fixedNow);

    expect(snapshot.ok, isTrue);
    expect(idsOf(snapshot), {'i2'});
    expect(snapshot.toCanonicalJson().contains('/data/user/pic.jpg'), isFalse);
  });

  test('duplicate canonical ids block the snapshot (fail closed)', () async {
    final notes = await Hive.openBox<dynamic>('notes');
    await notes.put(0, <String, Object?>{'id': 'dup', 'title': 'A'});
    await notes.put(1, <String, Object?>{'id': 'dup', 'title': 'B'});

    final snapshot = BackupSerializer(deviceTag: 'dev00001')
        .serialize(boxes: const ['notes'], now: fixedNow);

    expect(snapshot.ok, isFalse);
    expect(idsOf(snapshot), isEmpty);
    expect(issuesWith(snapshot, SyncErrorCodes.duplicateId), hasLength(2));
  });

  test('missing ids block instead of inventing an identity', () async {
    final notes = await Hive.openBox<dynamic>('notes');
    await notes.put(0, <String, Object?>{'title': 'no id'});

    final snapshot = BackupSerializer(deviceTag: 'dev00001')
        .serialize(boxes: const ['notes'], now: fixedNow);

    expect(snapshot.ok, isFalse);
    expect(issuesWith(snapshot, SyncErrorCodes.missingId), hasLength(1));
    expect(idsOf(snapshot), isEmpty);
  });

  test('a nested forbidden key aborts the record (PRV-06)', () async {
    final collections = await Hive.openBox<dynamic>('collection_items');
    await collections.put('c1', <String, Object?>{
      'id': 'c1',
      'title': 'Book',
      'metadata': {'token': 'should-never-upload'},
    });

    final snapshot = BackupSerializer(deviceTag: 'dev00001')
        .serialize(boxes: const ['collection_items'], now: fixedNow);

    expect(snapshot.ok, isFalse);
    expect(issuesWith(snapshot, SyncErrorCodes.privacyViolation), hasLength(1));
    expect(idsOf(snapshot), isEmpty);
    expect(snapshot.toCanonicalJson().contains('should-never-upload'), isFalse);
  });

  test('records over 1 MiB are rejected, not silently dropped', () async {
    final notes = await Hive.openBox<dynamic>('notes');
    await notes.put(0, <String, Object?>{
      'id': 'big',
      'title': 'big',
      'content': List<String>.filled(1024 * 1024, 'x').join(),
    });

    final snapshot = BackupSerializer(deviceTag: 'dev00001')
        .serialize(boxes: const ['notes'], now: fixedNow);

    expect(snapshot.ok, isFalse);
    expect(issuesWith(snapshot, SyncErrorCodes.recordTooLarge), hasLength(1));
    expect(idsOf(snapshot), isEmpty);
  });

  test('sharding is deterministic and scales with record count', () async {
    final notes = await Hive.openBox<dynamic>('notes');
    for (var i = 0; i < 301; i++) {
      await notes.put(i, <String, Object?>{
        'id': 'n${i.toString().padLeft(4, '0')}',
        'title': 'note $i',
      });
    }

    final serializer = BackupSerializer(deviceTag: 'dev00001');
    final first = serializer.serialize(boxes: const ['notes'], now: fixedNow);
    final second = serializer.serialize(boxes: const ['notes'], now: fixedNow);

    expect(first.ok, isTrue);
    expect(first.recordCount, 301);
    final module = first.modules['notes']!;
    expect(module.shards, hasLength(2));
    expect(module.recordCount, 301);
    expect(module.shards.every((shard) => shard.records.isNotEmpty), isTrue);

    // Every record appears exactly once, and the layout is reproducible.
    expect(idsOf(first), hasLength(301));
    expect(second.toCanonicalJson(), first.toCanonicalJson());
  });

  test('notes_media metadata syncs without leaking the local path', () async {
    final notes = await Hive.openBox<dynamic>('notes');
    final media = await Hive.openBox<dynamic>('notes_media');
    await notes.put(0, <String, Object?>{'id': 'n1', 'title': 'kept'});
    await media.put('n1', [
      {'path': '/data/voice.m4a', 'name': 'voice'},
    ]);

    final snapshot = BackupSerializer(deviceTag: 'dev00001')
        .serialize(boxes: const ['notes', 'notes_media'], now: fixedNow);

    expect(snapshot.ok, isTrue);
    expect(snapshot.deferredBoxes, isEmpty);
    expect(snapshot.modules.keys, ['notes']);
    expect(idsOf(snapshot), {'n1'}); // note + তার media metadata
    expect(snapshot.toCanonicalJson().contains('/data/voice.m4a'), isFalse);
  });

  test(
    'id source distinguishes uuid, legacy millis and inherited ids',
    () async {
      final notes = await Hive.openBox<dynamic>('notes');
      final meta = await Hive.openBox<dynamic>('note_meta');
      await notes.put(0, <String, Object?>{
        'id': '5f0e2c8b-7d10-4a55-a1e0-9d3b7c1f4e2a',
        'title': 'uuid',
      });
      await notes.put(1, <String, Object?>{
        'id': '1730000000000',
        'title': 'millis',
      });
      await meta.put('1730000000000', <String, Object?>{
        'tags': ['a'],
      });

      final snapshot = BackupSerializer(deviceTag: 'dev00001')
          .serialize(boxes: const ['notes', 'note_meta'], now: fixedNow);

      expect(snapshot.ok, isTrue);
      final byId = <String, RecordEnvelope>{
        for (final envelope in envelopesOf(snapshot)) envelope.id: envelope,
      };
      expect(
        byId['5f0e2c8b-7d10-4a55-a1e0-9d3b7c1f4e2a']!.idSource,
        'embedded',
      );
      expect(byId['1730000000000']!.idSource, 'legacy-millis');
      expect(byId['1730000000000']!.box, 'notes');
      // note_meta shares the box-local id, so look it up per box.
      final inherited = envelopesOf(snapshot)
          .firstWhere((envelope) => envelope.box == 'note_meta');
      expect(inherited.idSource, 'inherited');
      expect(inherited.links['parentId'], '1730000000000');
    },
  );

  test(
    'hard-excluded and unknown boxes are reported, never serialized',
    () async {
      await Hive.openBox<dynamic>('clipboard');
      final snapshot = BackupSerializer(deviceTag: 'dev00001')
          .serialize(boxes: const ['clipboard', 'mystery_box'], now: fixedNow);

      expect(snapshot.ok, isFalse);
      expect(issuesWith(snapshot, SyncErrorCodes.unsupportedBox), hasLength(1));
      final excluded = issuesWith(snapshot, SyncErrorCodes.excludedRecord);
      expect(excluded, hasLength(1));
      expect(excluded.single.box, 'clipboard');
      expect(snapshot.modules, isEmpty);
    },
  );

  test('module metadata pins the privacy policy id', () async {
    final notes = await Hive.openBox<dynamic>('notes');
    await notes.put(0, <String, Object?>{'id': 'n1', 'title': 'x'});

    final snapshot = BackupSerializer(deviceTag: 'dev00001')
        .serialize(boxes: const ['notes'], now: fixedNow);

    expect(snapshot.modules['notes']!.privacyPolicyId, 'notes.v1');
    expect(snapshot.modules['notes']!.schemaVersion, 1);
    expect(snapshot.toMap()['privacyPolicyVersion'], PrivacyPolicy.version);
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/core/sync/sync_boxes.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/sync_status.dart';

late Directory tempDir;

Future<void> initHive() async {
  tempDir = await Directory.systemTemp.createTemp('lifeos_sync_repo_');
  Hive.init(tempDir.path);
  SyncBoxes.resetStateForTesting();
}

Future<void> openSidecars() async {
  await SyncBoxes.openAll();
  await SyncRepository.instance.ensureSelfDevice();
}

RecordMeta metaFor(
  String id, {
  String box = 'notes',
  Object localKey = 0,
  int rev = 1,
  SyncState status = SyncState.dirty,
  String? hash = 'hash-1',
  String? createdAt,
}) {
  return RecordMeta(
    canonicalId: id,
    box: box,
    module: SyncModules.moduleForBox(box),
    localKey: localKey,
    rev: rev,
    observedAt: '2026-01-01T00:00:00.000Z',
    createdAt: createdAt,
    contentHash: hash,
    syncStatus: status,
    idSource: SyncRecordIdentity.idSourceOf(id),
  );
}

Box<dynamic> metadataBox() => Hive.box<dynamic>(SyncBoxes.metadata);

Future<void> closeAndDelete() async {
  await Hive.close();
  SyncBoxes.resetStateForTesting();
  try {
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  } catch (_) {
    // Windows may keep a handle briefly; the OS temp dir is disposable.
  }
}

void main() {
  setUp(initHive);
  tearDown(closeAndDelete);

  group('bootstrap and sidecar boxes', () {
    test('flag off opens and creates no sidecar box', () async {
      final report = await SyncRepository.bootstrap(baseDir: tempDir);
      expect(report.enabled, isFalse);
      expect(report.opened, isFalse);
      for (final name in SyncBoxes.all) {
        expect(Hive.isBoxOpen(name), isFalse, reason: name);
      }
      expect(SyncBoxes.isClosed, isTrue);
      expect(Hive.isBoxOpen('notes'), isFalse);
    });

    test('flag on opens only the four intended sidecar boxes', () async {
      await SyncBoxes.writeFlag(enabled: true, baseDir: tempDir);
      final report = await SyncRepository.bootstrap(baseDir: tempDir);
      expect(report.enabled, isTrue);
      expect(report.opened, isTrue);
      for (final name in SyncBoxes.all) {
        expect(Hive.isBoxOpen(name), isTrue, reason: name);
      }
      for (final userBox in [
        'tasks',
        'notes',
        'expenses',
        'habits',
        'inbox',
        'clipboard',
        'nova_history',
        'settings',
        'deen_settings',
        'content_data',
      ]) {
        expect(Hive.isBoxOpen(userBox), isFalse, reason: userBox);
      }
      expect(
        metadataBox().get(SyncSchema.boxMetaKey),
        containsPair('schemaVersion', SyncSchema.version),
      );
    });

    test('reopening sidecar boxes is idempotent', () async {
      await openSidecars();
      final deviceId = SyncRepository.instance.readSelfDevice()!.deviceId;
      final marker = metadataBox().get(SyncSchema.boxMetaKey);
      final devicesLength = Hive.box<dynamic>(SyncBoxes.devices).length;

      await SyncBoxes.closeAll();
      expect(SyncBoxes.isClosed, isTrue);
      await SyncBoxes.openAll();
      await SyncRepository.instance.ensureSelfDevice();

      expect(SyncBoxes.isOpen, isTrue);
      expect(metadataBox().get(SyncSchema.boxMetaKey), equals(marker));
      expect(Hive.box<dynamic>(SyncBoxes.devices).length, devicesLength);
      expect(SyncRepository.instance.readSelfDevice()!.deviceId, deviceId);
    });

    test(
      'future sidecar schema fails closed for writes, reads survive',
      () async {
        await openSidecars();
        await metadataBox().put(SyncSchema.boxMetaKey, {'schemaVersion': 99});
        SyncBoxes.resetStateForTesting();
        await SyncBoxes.openAll();

        expect(SyncBoxes.isReadOnly, isTrue);
        await expectLater(
          SyncRepository.instance.saveMeta(metaFor('blocked')),
          throwsA(isA<SchemaIncompatibleException>()),
        );
        expect(metadataBox().get(SyncSchema.boxMetaKey), isNotNull);
      },
    );

    test('flag toggle off keeps sidecar data on disk', () async {
      await SyncBoxes.writeFlag(enabled: true, baseDir: tempDir);
      await SyncRepository.bootstrap(baseDir: tempDir);
      await SyncRepository.instance.saveMeta(metaFor('kept'));
      expect(
        SyncRepository.instance.getMeta('notes', 'kept')?.canonicalId,
        'kept',
      );

      await SyncBoxes.closeAll();
      await SyncBoxes.writeFlag(enabled: false, baseDir: tempDir);
      final off = await SyncRepository.bootstrap(baseDir: tempDir);
      expect(off.enabled, isFalse);
      expect(SyncBoxes.isClosed, isTrue);

      await SyncBoxes.writeFlag(enabled: true, baseDir: tempDir);
      final on = await SyncRepository.bootstrap(baseDir: tempDir);
      expect(on.enabled, isTrue);
      expect(SyncRepository.instance.getMeta('notes', 'kept')?.rev, 1);
    });
  });

  group('metadata repository', () {
    test('namespaced keys cannot collide', () {
      final first = SyncRepository.metaKey('notes', 'a|b\nc');
      final second = SyncRepository.metaKey('notes', 'a|b|c');
      expect(first, isNot(second));

      final indexFirst = SyncRepository.indexKey('notes', 'a|b\nc');
      final indexSecond = SyncRepository.indexKey('notes', 'a|b|c');
      expect(indexFirst, isNot(indexSecond));

      final idMapFirst = SyncRepository.idMapKey('notes', 'a|b');
      final idMapSecond = SyncRepository.idMapKey('notes', 'a');
      expect(idMapFirst, isNot(idMapSecond));
    });

    test('saveMeta writes rec/index/idmap and is byte-idempotent', () async {
      await openSidecars();
      final meta = metaFor('id-1');
      await SyncRepository.instance.saveMeta(meta);

      final repo = SyncRepository.instance;
      expect(repo.getMeta('notes', 'id-1')!.canonicalId, 'id-1');
      expect(repo.getIndex('notes', 'id-1')!.containsKey('localKey'), isTrue);
      expect(repo.resolveCanonicalId('notes', 0), 'id-1');

      final snapshot = metadataBox().toMap();
      await repo.saveMeta(meta);
      expect(metadataBox().toMap(), equals(snapshot));
    });

    test(
      'updateMeta rejects a stale expectedRev without overwriting',
      () async {
        await openSidecars();
        final repo = SyncRepository.instance;
        await repo.saveMeta(metaFor('id-2'));

        await expectLater(
          repo.updateMeta(
            'notes',
            'id-2',
            (current) => current.copyWith(rev: current.rev + 1),
            expectedRev: 99,
          ),
          throwsA(isA<StaleMetadataException>()),
        );
        expect(repo.getMeta('notes', 'id-2')!.rev, 1);
      },
    );

    test('sync state only moves along the allowlisted graph', () async {
      await openSidecars();
      final repo = SyncRepository.instance;
      await repo.saveMeta(metaFor('id-3', status: SyncState.dirty));

      await expectLater(
        repo.updateSyncState(
          'notes',
          'id-3',
          from: SyncState.dirty,
          to: SyncState.synced,
        ),
        throwsA(isA<InvalidStateTransitionException>()),
      );
      await repo.updateSyncState(
        'notes',
        'id-3',
        from: SyncState.dirty,
        to: SyncState.queued,
      );
      expect(repo.getMeta('notes', 'id-3')!.syncStatus, SyncState.queued);
      await repo.updateSyncState(
        'notes',
        'id-3',
        from: SyncState.queued,
        to: SyncState.dirty,
      );
      expect(repo.getMeta('notes', 'id-3')!.syncStatus, SyncState.dirty);
    });

    test(
      'reconcileMetadata is read-only over user boxes and idempotent',
      () async {
        await openSidecars();
        final userBox = await Hive.openBox<dynamic>('notes');
        await userBox.put(0, {
          'id': 'n1',
          'createdAt': '2024-01-01T00:00:00Z',
          'text': 'a',
        });
        await userBox.put(1, {'id': 'n2', 'text': 'b'});
        await userBox.put(2, {'title': 'missing id'});
        final before = {for (final key in userBox.keys) key: userBox.get(key)};

        final repo = SyncRepository.instance;
        final first = await repo.reconcileMetadata(boxes: ['notes']);
        expect(first.created, 2);
        expect(first.missingId, 1);
        expect(first.duplicatesSkipped, 0);
        expect(repo.getMeta('notes', 'n1')!.syncStatus, SyncState.dirty);
        expect(repo.getMeta('notes', 'n1')!.contentHash, isNotNull);

        final second = await repo.reconcileMetadata(boxes: ['notes']);
        expect(second.created, 0);
        expect(second.updated, 0);
        expect(second.unchanged, 2);

        expect({
          for (final key in userBox.keys) key: userBox.get(key),
        }, equals(before));
      },
    );

    test(
      'duplicate ids are skipped, never overwriting the owner metadata',
      () async {
        await openSidecars();
        final userBox = await Hive.openBox<dynamic>('notes');
        await userBox.put(0, {
          'id': 'dup',
          'createdAt': '2024-01-01T00:00:00Z',
        });
        await userBox.put(1, {
          'id': 'dup',
          'createdAt': '2025-01-01T00:00:00Z',
        });

        final repo = SyncRepository.instance;
        final report = await repo.reconcileMetadata(boxes: ['notes']);
        expect(report.created, 1);
        expect(report.duplicatesSkipped, 1);
        expect(repo.getMeta('notes', 'dup')!.localKey, 0);
      },
    );

    test(
      'unsupported Hive values are deferred, never silently hashed',
      () async {
        await openSidecars();
        final userBox = await Hive.openBox<dynamic>('notes');
        await userBox.put(0, {
          'id': 'typed-1',
          'when': DateTime.utc(2024, 1, 1),
        });

        final repo = SyncRepository.instance;
        final report = await repo.reconcileMetadata(boxes: ['notes']);
        expect(report.created, 1);
        final meta = repo.getMeta('notes', 'typed-1')!;
        expect(meta.hashDeferred, isTrue);
        expect(meta.contentHash, isNull);
        expect(meta.syncStatus, SyncState.notSynced);
      },
    );

    test('detectMissingMetadata creates nothing', () async {
      await openSidecars();
      final userBox = await Hive.openBox<dynamic>('notes');
      await userBox.put(0, {'id': 'only'});
      final before = metadataBox().length;

      final report = await SyncRepository.instance.detectMissingMetadata(
        boxes: ['notes'],
      );
      expect(report.total, 1);
      expect(metadataBox().length, before);
    });

    test(
      'validateIdentity reports duplicate/missing ids without mutation',
      () async {
        await openSidecars();
        final userBox = await Hive.openBox<dynamic>('notes');
        await userBox.put(0, {
          'id': 'dup',
          'createdAt': '2024-01-02T00:00:00Z',
        });
        await userBox.put(1, {
          'id': 'dup',
          'createdAt': '2024-01-01T00:00:00Z',
        });
        await userBox.put(2, {'id': 'solo'});
        await userBox.put(3, {'text': 'no id'});
        final before = userBox.toMap();

        final repo = SyncRepository.instance;
        final report = await repo.validateIdentity(boxes: ['notes']);
        expect(report.totalRecords, 4);
        expect(report.duplicateGroups.length, 1);
        expect(report.duplicateGroups.first.canonicalId, 'dup');
        expect(report.duplicateGroups.first.proposedOwnerKey, 'i:1');
        expect(report.missingIdCounts['notes'], 1);
        expect(userBox.toMap(), equals(before));

        expect(await repo.latestIdentityAudit(), isNotNull);
        expect(
          repo
              .sidecarKeys(SyncBoxes.metadata, prefix: 'audit|identity|')
              .length,
          1,
        );
      },
    );
  });
}

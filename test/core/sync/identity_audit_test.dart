import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/core/sync/identity/identity_audit.dart';
import 'package:lifeos/core/sync/sync_boxes.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_repository.dart';

late Directory tempDir;

Future<void> initHive() async {
  tempDir = await Directory.systemTemp.createTemp('lifeos_sync_identity_');
  Hive.init(tempDir.path);
  SyncBoxes.resetStateForTesting();
}

Future<void> openSidecars() async {
  await SyncBoxes.openAll();
  await SyncRepository.instance.ensureSelfDevice();
}

Future<void> closeAndDelete() async {
  await Hive.close();
  SyncBoxes.resetStateForTesting();
  try {
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  } catch (_) {}
}

void main() {
  setUp(initHive);
  tearDown(closeAndDelete);

  test(
    'duplicate, missing and legacy ids are reported without mutation',
    () async {
      await openSidecars();
      final notes = await Hive.openBox<dynamic>('notes');
      await notes.put(0, {'id': 'dup', 'createdAt': '2024-01-02T00:00:00Z'});
      await notes.put(1, {'id': 'dup', 'createdAt': '2024-01-01T00:00:00Z'});
      await notes.put(2, {'id': '1700000000000'});
      await notes.put(3, {'text': 'no id here'});
      final before = notes.toMap();

      final report = await SyncRepository.instance.validateIdentity(
        boxes: ['notes'],
      );
      expect(report.totalRecords, 4);
      expect(report.recordCounts['notes'], 4);
      expect(report.duplicateGroups.length, 1);
      final group = report.duplicateGroups.single;
      expect(group.canonicalId, 'dup');
      expect(group.localKeys, containsAll(['0', '1']));
      // Deterministic proposal only: earliest createdAt wins.
      expect(group.proposedOwnerKey, 'i:1');
      expect(report.missingIdCounts['notes'], 1);
      expect(report.millisIdCount, 1);
      expect(report.uuidIdCount, 0);
      expect(notes.toMap(), equals(before));
    },
  );

  test(
    'owner proposal is deterministic on createdAt then lowest key',
    () async {
      var persisted = 0;
      final auditor = IdentityAuditor(
        keysOf: (_) => [9, 2, 5],
        valueOf: (_, key) => {'id': 'tie', 'createdAt': '2024-05-05T00:00:00Z'},
        isBoxOpen: (_) => true,
        persistReport: (_) async => persisted++,
      );
      final first = await auditor.run(boxes: ['notes']);
      final second = await auditor.run(boxes: ['notes']);
      expect(persisted, 2);
      expect(first.duplicateGroups.single.proposedOwnerKey, 'i:2');
      expect(second.duplicateGroups.single.proposedOwnerKey, 'i:2');
      expect(
        first.duplicateGroups.single.canonicalId,
        second.duplicateGroups.single.canonicalId,
      );
      expect(first.runId, isNot(second.runId));
    },
  );

  test('a valid createdAt outranks an absent one', () async {
    final auditor = IdentityAuditor(
      keysOf: (_) => [1, 3],
      valueOf: (_, key) => {
        'id': 'owner',
        if (key == 3) 'createdAt': '2024-01-01T00:00:00Z',
      },
      isBoxOpen: (_) => true,
      persistReport: (_) async {},
    );
    final report = await auditor.run(boxes: ['notes']);
    expect(report.duplicateGroups.single.proposedOwnerKey, 'i:3');
  });

  test('local-only and unopened boxes are skipped, never read', () async {
    await openSidecars();
    final clipboard = await Hive.openBox<dynamic>('clipboard');
    await clipboard.put(0, {'id': 'local', 'text': 'secret'});
    await clipboard.put(1, {'id': 'local', 'text': 'secret2'});
    final before = clipboard.toMap();

    final report = await SyncRepository.instance.validateIdentity(
      boxes: ['clipboard', 'expenses'],
    );
    expect(report.skippedBoxes, containsAll(['clipboard', 'expenses']));
    expect(report.recordCounts.containsKey('clipboard'), isFalse);
    expect(report.duplicateGroups, isEmpty);
    expect(clipboard.toMap(), equals(before));
  });

  test('audit reports are retained for the last three runs', () async {
    await openSidecars();
    final notes = await Hive.openBox<dynamic>('notes');
    await notes.put(0, {'id': 'n1'});
    final repo = SyncRepository.instance;
    for (var i = 0; i < 4; i++) {
      await repo.validateIdentity(boxes: ['notes']);
    }
    expect(
      repo.sidecarKeys(SyncBoxes.metadata, prefix: 'audit|identity|').length,
      3,
    );
  });

  test('typed models are read through guarded dynamic access', () async {
    final auditor = IdentityAuditor(
      keysOf: (_) => [0, 1],
      valueOf: (_, key) => key == 0
          ? _Model('model-1', DateTime.utc(2024))
          : _Model('model-2', null),
      isBoxOpen: (_) => true,
      persistReport: (_) async {},
    );
    final report = await auditor.run(boxes: ['notes']);
    expect(report.recordCounts['notes'], 2);
    expect(report.duplicateGroups, isEmpty);
    expect(report.otherIdCount, 2);
  });

  test('bounded audits truncate instead of scanning forever', () async {
    final auditor = IdentityAuditor(
      keysOf: (_) => [0, 1, 2],
      valueOf: (_, key) => {'id': 'id-$key'},
      isBoxOpen: (_) => true,
      persistReport: (_) async {},
      maxRecords: 2,
    );
    final report = await auditor.run(boxes: ['notes']);
    expect(report.truncated, isTrue);
    expect(report.totalRecords, 2);
  });

  test('an empty audit is still persisted and readable', () async {
    await openSidecars();
    final report = await SyncRepository.instance.validateIdentity(
      boxes: ['notes'],
    );
    expect(report.totalRecords, 0);
    final latest = await SyncRepository.instance.latestIdentityAudit();
    expect(latest!.runId, report.runId);
    expect(latest.schemaVersion, SyncSchema.version);
  });
}

class _Model {
  _Model(this.id, this.createdAt);

  final String id;
  final DateTime? createdAt;
}

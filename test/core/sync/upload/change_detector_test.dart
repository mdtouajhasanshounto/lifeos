import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/change_detector.dart';
import 'package:lifeos/core/sync/serialization/backup_serializer.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_upload_helpers.dart';

void main() {
  const detector = ChangeDetector();

  List<SerializedRecord> recordsOf(BackupSnapshot snapshot) =>
      snapshot.modules['notes']!.shards.single.records;

  Map<String, RecordMeta> metasFor(Iterable<SerializedRecord> records) => {
    for (final record in records)
      ChangeDetector.metaKey(record.box, record.envelope.id): seedMeta(record),
  };

  test('creates, updates and skips synced identical records', () {
    final snapshot = defaultSnapshot(count: 3);
    final records = recordsOf(snapshot);
    final metas = metasFor(records.take(2));
    final key0 = ChangeDetector.metaKey('notes', records[0].envelope.id);
    metas[key0] = metas[key0]!.copyWith(
      syncStatus: SyncState.synced,
      lastSyncedRev: 1,
      lastSyncedHash: records[0].envelope.hash,
    );
    final key1 = ChangeDetector.metaKey('notes', records[1].envelope.id);
    metas[key1] = metas[key1]!.copyWith(lastSyncedHash: 'sha256:previous');

    final report = detector.detect(snapshot: snapshot, metas: metas);
    final byId = {for (final change in report.changes) change.id: change.kind};

    expect(byId.containsKey(records[0].envelope.id), isFalse);
    expect(byId[records[1].envelope.id], DetectedChangeKind.update);
    expect(byId[records[2].envelope.id], DetectedChangeKind.create);
    expect(report.unchangedCount, 1);
    expect(report.uploadable.length, 2);
    expect(report.blockedCount, 0);
  });

  test('identical hash in a non-synced state is a retry, never a skip', () {
    final snapshot = defaultSnapshot(count: 1);
    final record = recordsOf(snapshot).single;
    final meta = seedMeta(record).copyWith(
      syncStatus: SyncState.error,
      lastSyncedHash: record.envelope.hash,
    );

    final report = detector.detect(
      snapshot: snapshot,
      metas: {ChangeDetector.metaKey(record.box, record.envelope.id): meta},
    );

    expect(report.changes.single.kind, DetectedChangeKind.retry);
    expect(report.changes.single.reason, 'state_error');
    expect(report.uploadable.length, 1);
  });

  test('future schema blocked; tombstone never blocks backup', () {
    final snapshot = defaultSnapshot(count: 2);
    final records = recordsOf(snapshot);
    final metas = metasFor(records);
    final key0 = ChangeDetector.metaKey('notes', records[0].envelope.id);
    metas[key0] = metas[key0]!.copyWith(schemaVersion: 2);
    metas['tombstone'] = RecordMeta(
      canonicalId: 'tombstone',
      box: 'notes',
      module: 'notes',
      localKey: 's:tombstone',
      rev: 2,
      observedAt: SyncTime.iso(fixtureNow),
      syncStatus: SyncState.dirty,
      deleted: true,
      deletedAt: SyncTime.iso(fixtureNow),
    );

    final report = detector.detect(snapshot: snapshot, metas: metas);

    expect(report.blockedCount, 1);
    expect(report.tombstoneCount, 1);
    expect(
      report.changes
          .where((change) => change.reason == 'future_schema')
          .map((change) => change.id),
      contains(records[0].envelope.id),
    );
    expect(
      report.changes.where(
        (change) => change.reason == 'tombstone_upload_unsupported',
      ),
      isEmpty,
    );
    expect(report.uploadable.length, 1);
  });

  test('duplicate serialized ids are blocked', () {
    final record = serializedRecord('duplicate');
    final snapshot = snapshotOf(<String, List<SerializedRecord>>{
      'notes': [record, record],
    });
    final report = detector.detect(
      snapshot: snapshot,
      metas: metasFor([record]),
    );

    final duplicates = report.changes
        .where((change) => change.reason == 'duplicate_serialized_id')
        .toList();
    expect(report.blockedCount, 1);
    expect(duplicates.single.id, 'duplicate');
    expect(duplicates.single.kind, DetectedChangeKind.blocked);
    // The first occurrence is still classified, but the blocked duplicate
    // makes the whole detection pass unsafe for the engine to upload.
    expect(report.uploadable.length, 1);
  });

  test('blocking serialization issues abort detection', () {
    final snapshot = snapshotOf(<String, List<SerializedRecord>>{
      'notes': [serializedRecord('blocked')],
    }, ok: false);

    expect(
      () => detector.detect(snapshot: snapshot, metas: const {}),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.missingId,
        ),
      ),
    );
  });

  test('same id in different boxes is not a duplicate', () {
    final snapshot = snapshotOf(<String, List<SerializedRecord>>{
      'notes': [serializedRecord('settings', box: 'notes')],
      'money': [serializedRecord('settings', box: 'money')],
    });
    final report = detector.detect(snapshot: snapshot, metas: const {});
    expect(report.blockedCount, 0);
    expect(report.uploadable.length, 2);
    });
}

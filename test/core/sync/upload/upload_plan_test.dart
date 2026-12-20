import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/integrity/integrity_validator.dart';
import 'package:lifeos/core/sync/serialization/backup_serializer.dart';
import 'package:lifeos/core/sync/sync_engine.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/transport/github_transport.dart';
import 'package:lifeos/core/sync/transport/remote_transport.dart';

import '_upload_helpers.dart';

void main() {
  const validator = IntegrityValidator();

  test('first backup publishes a verified, countable manifest', () async {
    final snapshot = defaultSnapshot(count: 3);
    final harness = await buildHarness(snapshot: snapshot);
    seedDefault(snapshot, harness.metadata);

    final report = await harness.engine.run();

    expect(report.ok, isTrue);
    expect(report.verified, isTrue);
    expect(report.generation, 1);
    expect(report.records, 3);
    expect(report.shards, 1);
    expect(report.syncedRecords, 3);
    expect(report.commits, 2);
    expect(report.changesDetected, 3);

    final manifest = validator.parse(harness.transport.manifestBytes!);
    expect(manifest.generation, 1);
    expect(manifest.parentGeneration, 0);
    expect(manifest.commitSha, isNot(zeroSha));
    expect(manifest.parentCommitSha, zeroSha);
    expect(manifest.modules.length, 1);

    final module = manifest.modules['notes']!;
    expect(module.recordCount, 3);
    expect(module.shardCount, 1);
    expect(module.shards.single.recordCount, 3);
    expect(module.shards.single.path, 'data/notes/shard-00.json.enc');
    expect(module.indexPath, 'data/notes/index.json.enc');

    expect(
      harness.metadata.events
          .where((event) => event.startsWith('uploading:'))
          .length,
      3,
    );
    expect(
      harness.metadata.events
          .where((event) => event.startsWith('synced:'))
          .length,
      3,
    );
    expect(harness.metadata.markSyncedCalls, 1);
  });

  test('প্রথম backup: sidecar meta না থাকলেও আটকায় না', () async {
    final snapshot = defaultSnapshot(count: 3);
    final harness = await buildHarness(snapshot: snapshot);
    // ইচ্ছা করে seedDefault করা হয়নি — আসল ফোনে প্রথম sync-এ
    // কোনো record-এরই metadata থাকে না।

    final report = await harness.engine.run();

    expect(report.ok, isTrue);
    expect(report.generation, 1);
    expect(report.syncedRecords, 3);
  });

  test('blocked snapshot-এ আসল issue code যায়, generic নয়', () async {
    final snapshot = snapshotOf(
      <String, List<SerializedRecord>>{
        'notes': [serializedRecord('n000')],
      },
      ok: false,
    );
    final harness = await buildHarness(snapshot: snapshot);

    await expectLater(
      harness.engine.run(),
      throwsA(
        isA<SyncException>().having(
          (e) => e.code,
          'code',
          SyncErrorCodes.missingId,
        ),
      ),
    );
  });

  test('large plans are split into bounded commits', () async {
    final snapshot = snapshotOf(<String, List<SerializedRecord>>{
      'notes': [for (var i = 0; i < 3; i++) serializedRecord('n$i')],
      'tasks': [
        for (var i = 0; i < 3; i++) serializedRecord('t$i', box: 'tasks'),
      ],
      'habits': [
        for (var i = 0; i < 3; i++) serializedRecord('h$i', box: 'habits'),
      ],
    });
    final harness = await buildHarness(
      snapshot: snapshot,
      limits: fixtureLimits(maxBlobsPerCommit: 2),
    );
    seedDefault(snapshot, harness.metadata);

    final report = await harness.engine.run();

    expect(report.ok, isTrue);
    expect(harness.transport.requests.length, 4);
    expect(
      harness.transport.requests.map((request) => request.changes.length),
      <int>[2, 2, 2, 1],
    );
    expect(report.commits, 4);
    final manifest = validator.parse(harness.transport.manifestBytes!);
    expect(manifest.modules.length, 3);
    expect(
      manifest.modules.values.fold<int>(
        0,
        (sum, module) => sum + module.recordCount,
      ),
      9,
    );
  });

  test('oversized manifest fails closed before any publish', () async {
    final snapshot = defaultSnapshot(count: 1);
    final harness = await buildHarness(
      snapshot: snapshot,
      limits: const GitHubTransportLimits(maxManifestBytes: 16),
    );
    seedDefault(snapshot, harness.metadata);

    await expectLater(
      harness.engine.run(),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.payloadTooLarge,
        ),
      ),
    );
    expect(harness.transport.publishCalls, 0);
    expect(harness.metadata.markSyncedCalls, 0);
    expect(
      harness.metadata.events
          .where((event) => event.startsWith('failed:'))
          .length,
      1,
    );
  });

  test('cancellation stops before transport work', () async {
    final snapshot = defaultSnapshot(count: 1);
    final harness = await buildHarness(snapshot: snapshot);
    seedDefault(snapshot, harness.metadata);
    harness.token.cancel();

    await expectLater(
      harness.engine.run(),
      throwsA(isA<SyncCancelledException>()),
    );
    expect(harness.transport.publishCalls, 0);
    expect(harness.metadata.markSyncedCalls, 0);
    // Cancellation before the write path starts leaves records dirty; no
    // upload was attempted, so there is no failure to journal.
    expect(harness.metadata.events, isEmpty);
    expect(
      harness.metadata.metas.values.every(
        (meta) => meta.syncStatus == SyncState.dirty,
      ),
      isTrue,
    );
  });

  test('remote paths and priorities stay transport-structural', () async {
    final snapshot = defaultSnapshot(count: 2);
    final harness = await buildHarness(snapshot: snapshot);
    seedDefault(snapshot, harness.metadata);

    await harness.engine.run();

    final shards = harness.transport.requests
        .expand((request) => request.changes)
        .where((change) => change.path.contains('/data/'))
        .toList();
    expect(shards.length, 2);
    expect(
      shards.every((change) => change.path.startsWith('lifeos/data/notes/')),
      isTrue,
    );
    expect(
      shards.where((change) => change.path.endsWith('index.json.enc')).length,
      1,
    );
    expect(
      shards
          .where((change) => change.path.endsWith('index.json.enc'))
          .single
          .priority,
      RemoteRequestPriority.metadata,
    );
    expect(
      shards
          .where((change) => change.path.contains('shard-'))
          .every((change) => change.priority == RemoteRequestPriority.media),
      isTrue,
    );
  });
}

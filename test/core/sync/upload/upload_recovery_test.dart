import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/integrity/integrity_validator.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_upload_helpers.dart';

void main() {
  const validator = IntegrityValidator();

  test(
    'an unchanged second run performs no publish and no markSynced',
    () async {
      final snapshot = defaultSnapshot(count: 3);
      final harness = await buildHarness(snapshot: snapshot);
      seedDefault(snapshot, harness.metadata);

      final first = await harness.engine.run();
      final second = await harness.engine.run();

      expect(first.ok, isTrue);
      expect(second.ok, isTrue);
      expect(second.changesDetected, 0);
      expect(second.commits, 0);
      expect(second.requestCount, 0);
      expect(harness.transport.publishCalls, 2);
      expect(harness.metadata.markSyncedCalls, 1);
    },
  );

  test('crash before commit retries without duplicating records', () async {
    final snapshot = defaultSnapshot(count: 3);
    final harness = await buildHarness(
      snapshot: snapshot,
      failPublishAt: const <int>{1},
    );
    seedDefault(snapshot, harness.metadata);

    await expectLater(
      harness.engine.run(),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.transportNetwork,
        ),
      ),
    );
    expect(harness.transport.manifestBytes, isNull);
    expect(harness.metadata.markSyncedCalls, 0);
    expect(
      harness.metadata.metas.values.every(
        (meta) => meta.syncStatus == SyncState.dirty,
      ),
      isTrue,
    );

    final retry = await harness.engine.run();
    expect(retry.ok, isTrue);
    expect(retry.verified, isTrue);
    expect(harness.metadata.markSyncedCalls, 1);

    final manifest = validator.parse(harness.transport.manifestBytes!);
    final module = manifest.modules['notes']!;
    expect(module.recordCount, 3);
    expect(module.shardCount, 1);
    expect(module.shards.single.recordCount, 3);
    expect(
      harness.transport.blobsByPath.keys
          .where((path) => path.contains('shard-'))
          .length,
      1,
    );
  });

  test(
    'lost manifest ack is verified before being treated as success',
    () async {
      final snapshot = defaultSnapshot(count: 2);
      final harness = await buildHarness(
        snapshot: snapshot,
        ackLostAt: const <int>{2},
      );
      seedDefault(snapshot, harness.metadata);

      final report = await harness.engine.run();

      expect(report.ok, isTrue);
      expect(report.ackLost, isTrue);
      expect(report.verified, isTrue);
      expect(harness.metadata.markSyncedCalls, 1);
      expect(report.generation, 1);
    },
  );

  test('lost ack with mismatched remote bytes fails closed', () async {
    final snapshot = defaultSnapshot(count: 2);
    final harness = await buildHarness(
      snapshot: snapshot,
      ackLostAt: const <int>{2},
    );
    seedDefault(snapshot, harness.metadata);
    harness.transport.corruptReadBlobs = true;

    await expectLater(
      harness.engine.run(),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.transportNetwork,
        ),
      ),
    );
    expect(harness.metadata.markSyncedCalls, 0);
    expect(
      harness.metadata.metas.values.every(
        (meta) => meta.syncStatus == SyncState.dirty,
      ),
      isTrue,
    );
  });

  test('resume after a verified manifest accepts the previous ref', () async {
    final snapshot = defaultSnapshot(count: 2);
    final first = await buildHarness(snapshot: snapshot);
    seedDefault(snapshot, first.metadata);
    first.metadata.allowMarkSynced = false;

    await expectLater(
      first.engine.run(),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.integrityFailed,
        ),
      ),
    );
    expect(first.transport.manifestBytes, isNotNull);
    expect(first.metadata.markSyncedCalls, 1);

    final resume = await buildHarness(
      snapshot: snapshot,
      transport: first.transport,
      metadata: first.metadata,
    );
    // The marker failure was the simulated crash; the resumed process can
    // complete the sidecar write.
    resume.metadata.allowMarkSynced = true;
    final report = await resume.engine.run();

    expect(report.ok, isTrue);
    expect(report.verified, isTrue);
    expect(report.generation, 2);
    expect(resume.metadata.markSyncedCalls, 2);
    expect(
      resume.metadata.metas.values.every(
        (meta) => meta.syncStatus == SyncState.synced,
      ),
      isTrue,
    );
  });
}

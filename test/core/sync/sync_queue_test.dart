import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/core/sync/queue/sync_queue.dart';
import 'package:lifeos/core/sync/sync_boxes.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/sync_status.dart';

late Directory tempDir;

Future<void> initHive() async {
  tempDir = await Directory.systemTemp.createTemp('lifeos_sync_queue_');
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

  test('jobs are claimed in explicit seq order (FIFO)', () async {
    await openSidecars();
    final queue = SyncQueue(SyncRepository.instance);
    final ids = <String>[];
    for (var i = 0; i < 12; i++) {
      final job = await queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'record-$i',
        payload: {'i': i},
      );
      ids.add(job.operationId);
    }
    for (var i = 0; i < ids.length; i++) {
      final claimed = await queue.claimNext();
      expect(claimed, isNotNull);
      expect(claimed!.operationId, ids[i]);
      await queue.complete(claimed.operationId);
    }
    expect(await queue.claimNext(), isNull);
  });

  test('100 identical enqueues coalesce into one job', () async {
    await openSidecars();
    final queue = SyncQueue(SyncRepository.instance);
    String? operationId;
    for (var i = 0; i < 100; i++) {
      final job = await queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'coalesce',
        payload: {'same': true},
      );
      operationId ??= job.operationId;
      expect(job.operationId, operationId);
    }
    final jobs = await queue.listJobs();
    expect(jobs.length, 1);
    expect(jobs.single.operationId, operationId);
    expect(jobs.single.state, QueueState.pending);
  });

  test('a processing job sets rerunRequested instead of duplicating', () async {
    await openSidecars();
    final queue = SyncQueue(SyncRepository.instance);
    final first = await queue.enqueue(
      type: SyncJobTypes.identityAudit,
      targetBox: SyncBoxes.metadata,
      canonicalId: 'rerun',
      payload: {'v': 1},
    );
    await queue.claimNext();
    final again = await queue.enqueue(
      type: SyncJobTypes.identityAudit,
      targetBox: SyncBoxes.metadata,
      canonicalId: 'rerun',
      payload: {'v': 1},
    );
    expect(again.operationId, first.operationId);
    expect(again.rerunRequested, isTrue);
    expect((await queue.listJobs()).length, 1);
  });

  test('the queue fails fast when the active bound is reached', () async {
    await openSidecars();
    final queue = SyncQueue(SyncRepository.instance, maxActiveJobs: 3);
    for (var i = 0; i < 3; i++) {
      await queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'bounded-$i',
        payload: {'i': i},
      );
    }
    await expectLater(
      queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'bounded-overflow',
        payload: {'i': 4},
      ),
      throwsA(isA<QueueFullException>()),
    );
    expect((await queue.listJobs()).length, 3);
  });

  test(
    'latest state wins: older queued work for a record is cancelled',
    () async {
      await openSidecars();
      final queue = SyncQueue(SyncRepository.instance);
      final old = await queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'latest',
        payload: {'v': 1},
      );
      final fresh = await queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'latest',
        payload: {'v': 2},
      );
      expect(fresh.operationId, isNot(old.operationId));
      expect(
        (await queue.findJob(old.operationId))!.state,
        QueueState.cancelled,
      );
      final active = await queue.activeJobs();
      expect(active.length, 1);
      expect(active.single.operationId, fresh.operationId);
    },
  );

  test(
    'per-record serialization blocks a second claim while processing',
    () async {
      await openSidecars();
      final queue = SyncQueue(SyncRepository.instance);
      final first = await queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'serial',
        payload: {'v': 1},
      );
      final claimed = await queue.claimNext();
      expect(claimed!.operationId, first.operationId);

      final second = await queue.enqueue(
        type: SyncJobTypes.identityAudit,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'serial',
        payload: {'v': 2},
      );
      expect(await queue.claimNext(), isNull);
      await queue.complete(first.operationId);
      final next = await queue.claimNext();
      expect(next!.operationId, second.operationId);
    },
  );

  test('retry uses bounded backoff and respects the attempt limit', () async {
    await openSidecars();
    var now = DateTime.utc(2026, 1, 1, 12);
    final queue = SyncQueue(
      SyncRepository.instance,
      maxAttempts: 3,
      clock: () => now,
    );
    final job = await queue.enqueue(
      type: SyncJobTypes.metadataReconcile,
      targetBox: SyncBoxes.metadata,
      canonicalId: 'retry',
      payload: {'v': 1},
    );
    await queue.claimNext();

    final firstRetry = await queue.retry(job.operationId, error: 'io');
    expect(firstRetry.state, QueueState.retry);
    expect(firstRetry.attempts, 1);
    expect(DateTime.parse(firstRetry.notBefore!).isAfter(now), isTrue);
    expect(await queue.claimNext(), isNull);

    now = now.add(const Duration(seconds: 3));
    final second = await queue.claimNext();
    expect(second!.operationId, job.operationId);
    final secondRetry = await queue.retry(job.operationId, error: 'io');
    expect(secondRetry.attempts, 2);

    now = now.add(const Duration(seconds: 5));
    await queue.claimNext();
    final terminal = await queue.retry(job.operationId, error: 'io');
    expect(terminal.state, QueueState.failed);
    expect(terminal.attempts, 3);
    expect(await queue.claimNext(), isNull);
  });

  test(
    'crash recovery requeues processing jobs and bounds crash loops',
    () async {
      await openSidecars();
      final queue = SyncQueue(SyncRepository.instance);
      final job = await queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'crash',
        payload: {'v': 1},
      );
      await queue.claimNext();
      final first = await queue.recover();
      expect(first.requeued, 1);
      var stored = (await queue.findJob(job.operationId))!;
      expect(stored.state, QueueState.pending);
      expect(stored.crashCount, 1);
      expect(stored.attempts, 1);

      // Idempotent second pass: nothing is processing anymore.
      final idle = await queue.recover();
      expect(idle.requeued, 0);

      for (var i = 0; i < 3; i++) {
        await queue.claimNext();
        await queue.recover();
      }
      stored = (await queue.findJob(job.operationId))!;
      expect(stored.crashCount, 4);
      expect(stored.state, QueueState.failed);
    },
  );

  test(
    'recovery rebuilds missing dedup pointers and removes orphans',
    () async {
      await openSidecars();
      final repo = SyncRepository.instance;
      final queue = SyncQueue(repo);
      final job = await queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'pointer',
        payload: {'v': 1},
      );
      final pointerKey = RepositoryKeys.dedup(job.dedupKey);
      expect(repo.readSidecarMap(SyncBoxes.queue, pointerKey), isNotNull);
      await repo.writeSidecar(
        targetBox: SyncBoxes.queue,
        operationType: 'queueCompact',
        after: {pointerKey: JournalSlot.absent()},
      );
      final rebuilt = await queue.recover();
      expect(rebuilt.pointersRebuilt, 1);
      expect(repo.readSidecarMap(SyncBoxes.queue, pointerKey), isNotNull);

      final orphanKey = RepositoryKeys.dedup('orphan-pointer');
      await repo.writeSidecar(
        targetBox: SyncBoxes.queue,
        operationType: 'queueEnqueue',
        after: {
          orphanKey: JournalSlot.of({
            'operationId': 'does-not-exist',
            'seq': 999,
          }),
        },
      );
      final cleaned = await queue.recover();
      expect(cleaned.pointersRemoved, 1);
      expect(repo.readSidecarMap(SyncBoxes.queue, orphanKey), isNull);
    },
  );

  test('stat counters are recomputed from stored jobs', () async {
    await openSidecars();
    final queue = SyncQueue(SyncRepository.instance);
    for (var i = 0; i < 2; i++) {
      await queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'stat-$i',
        payload: {'i': i},
      );
    }
    await queue.claimNext();
    final stat = await queue.stat();
    expect(stat['nextSeq'], 3);
    expect(stat['pendingCount'], 1);
    expect(stat['processingCount'], 1);
    expect(stat['schemaVersion'], SyncSchema.version);
  });

  test('prune removes expired completed and cancelled jobs', () async {
    await openSidecars();
    var now = DateTime.utc(2026, 1, 1, 12);
    final queue = SyncQueue(SyncRepository.instance, clock: () => now);
    final completed = await queue.enqueue(
      type: SyncJobTypes.metadataReconcile,
      targetBox: SyncBoxes.metadata,
      canonicalId: 'done',
      payload: {'v': 1},
    );
    await queue.claimNext();
    await queue.complete(completed.operationId);

    final cancelled = await queue.enqueue(
      type: SyncJobTypes.metadataReconcile,
      targetBox: SyncBoxes.metadata,
      canonicalId: 'gone',
      payload: {'v': 2},
    );
    await queue.cancel(cancelled.operationId);

    now = now.add(const Duration(hours: 25));
    final removed = await queue.prune();
    expect(removed, 2);
    expect(await queue.listJobs(), isEmpty);
    expect(
      SyncRepository.instance.sidecarKeys(SyncBoxes.queue, prefix: 'dedup|'),
      isEmpty,
    );
  });

  test('jobs survive a box close/reopen cycle', () async {
    await openSidecars();
    final queue = SyncQueue(SyncRepository.instance);
    final job = await queue.enqueue(
      type: SyncJobTypes.metadataReconcile,
      targetBox: SyncBoxes.metadata,
      canonicalId: 'persist',
      payload: {'v': 1},
    );
    await SyncBoxes.closeAll();
    await SyncBoxes.openAll();

    final claimed = await queue.claimNext();
    expect(claimed!.operationId, job.operationId);
    expect(SyncBoxes.isOpen, isTrue);
  });

  test('invalid job types and non-sidecar targets are rejected', () async {
    await openSidecars();
    final queue = SyncQueue(SyncRepository.instance);
    await expectLater(
      queue.enqueue(type: 'notAJob', targetBox: SyncBoxes.metadata),
      throwsA(isA<UnsupportedJobTypeException>()),
    );
    await expectLater(
      queue.enqueue(type: SyncJobTypes.metadataReconcile, targetBox: 'notes'),
      throwsA(isA<SyncException>()),
    );
  });

  test('a future-schema job is left untouched and never claimed', () async {
    await openSidecars();
    final queue = SyncQueue(SyncRepository.instance);
    final key = RepositoryKeys.job(1, 'future-job');
    await Hive.box<dynamic>(SyncBoxes.queue).put(key, {
      'operationId': 'future-job',
      'seq': 1,
      'type': SyncJobTypes.metadataReconcile,
      'targetBox': SyncBoxes.metadata,
      'dedupKey': 'future',
      'payloadHash': 'h',
      'state': 'pending',
      'createdAt': '2026-01-01T00:00:00.000Z',
      'updatedAt': '2026-01-01T00:00:00.000Z',
      'schemaVersion': SyncSchema.version + 1,
    });

    expect(await queue.claimNext(), isNull);
    expect(Hive.box<dynamic>(SyncBoxes.queue).containsKey(key), isTrue);
  });

  test('oversized payloads are rejected instead of truncated', () async {
    await openSidecars();
    final queue = SyncQueue(SyncRepository.instance);
    await expectLater(
      queue.enqueue(
        type: SyncJobTypes.metadataReconcile,
        targetBox: SyncBoxes.metadata,
        canonicalId: 'huge',
        payload: {'blob': 'x' * (SyncSchema.maxValueBytes + 1)},
      ),
      throwsA(isA<PayloadTooLargeException>()),
    );
  });
}

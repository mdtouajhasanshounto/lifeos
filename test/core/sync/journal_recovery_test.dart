import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/core/sync/sync_boxes.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/sync_status.dart';

late Directory tempDir;

Future<void> initHive() async {
  tempDir = await Directory.systemTemp.createTemp('lifeos_sync_journal_');
  Hive.init(tempDir.path);
  SyncBoxes.resetStateForTesting();
}

Future<void> openSidecars() async {
  await SyncBoxes.openAll();
  await SyncRepository.instance.ensureSelfDevice();
}

Box<dynamic> metadataBox() => Hive.box<dynamic>(SyncBoxes.metadata);

Future<Map<String, Object?>> readJournalMap(String operationId) async {
  final raw = metadataBox().get(SyncRepository.journalKey(operationId));
  expect(raw, isA<Map>());
  return {
    for (final entry in (raw as Map).entries) entry.key.toString(): entry.value,
  };
}

Future<void> writeJournalMap(
  String operationId,
  Map<String, Object?> map,
) async {
  await metadataBox().put(SyncRepository.journalKey(operationId), map);
}

JournalEntry journalOf(Map<String, Object?> map) => JournalEntry.fromMap(map);

RecordMeta metaFor(String id, {SyncState status = SyncState.dirty}) {
  return RecordMeta(
    canonicalId: id,
    box: 'notes',
    module: 'notes',
    localKey: 0,
    rev: 1,
    observedAt: '2026-01-01T00:00:00.000Z',
    contentHash: 'h-$id',
    syncStatus: status,
    idSource: SyncRecordIdentity.idSourceOf(id),
  );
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
    'R1 — a saved user record is reconciled, never touched by recovery',
    () async {
      await openSidecars();
      final notes = await Hive.openBox<dynamic>('notes');
      await notes.put(0, {'id': 'r1', 'text': 'hello'});
      final before = notes.toMap();

      final repo = SyncRepository.instance;
      final recovery = await repo.recoverOnStartup();
      expect(recovery.failed, 0);
      expect(repo.sidecarKeys(SyncBoxes.metadata, prefix: 'rec|'), isEmpty);
      expect(notes.toMap(), equals(before));

      final report = await repo.reconcileMetadata(boxes: ['notes']);
      expect(report.created, 1);
      expect(repo.getMeta('notes', 'r1')!.syncStatus, SyncState.dirty);
      expect(notes.toMap(), equals(before));
    },
  );

  test(
    'R2 — metadata stuck at queued without a job is repaired to dirty',
    () async {
      await openSidecars();
      final repo = SyncRepository.instance;
      await repo.saveMeta(metaFor('r2', status: SyncState.queued));
      expect((await repo.queue.activeJobSummary()).isEmpty, isTrue);

      final repaired = await repo.repairQueuedWithoutJobs();
      expect(repaired, 1);
      expect(repo.getMeta('notes', 'r2')!.syncStatus, SyncState.dirty);
    },
  );

  test(
    'R3 — an unapplied intent aborts and leaves the target untouched',
    () async {
      await openSidecars();
      final repo = SyncRepository.instance;
      final intent = await repo.beginIntent(
        operationType: 'metaUpsert',
        targetBox: SyncBoxes.metadata,
        afterValues: {
          'demo|a': {'v': 2},
        },
      );
      expect(metadataBox().containsKey('demo|a'), isFalse);

      final report = await repo.recoverOnStartup();
      expect(report.aborted, 1);
      expect(report.failed, 0);
      expect(metadataBox().containsKey('demo|a'), isFalse);
      expect(
        journalOf(await readJournalMap(intent.operationId)).state,
        JournalState.aborted,
      );

      final second = await repo.recoverOnStartup();
      expect(second.scanned, 0);
      expect(second.aborted, 0);
    },
  );

  test(
    'R3/R5 — an interrupted multi-key write rolls forward exactly once',
    () async {
      await openSidecars();
      final repo = SyncRepository.instance;
      await metadataBox().put('demo|extra', {'keep': true});
      final intent = await repo.beginIntent(
        operationType: 'metaUpsert',
        targetBox: SyncBoxes.metadata,
        afterValues: {
          'demo|b': {'v': 3},
          'demo|c': {'v': 4},
        },
      );
      // Simulate a crash after the first key was written.
      await metadataBox().put('demo|b', {'v': 3});
      final map = await readJournalMap(intent.operationId);
      map['state'] = 'applied';
      await writeJournalMap(intent.operationId, map);

      final first = await repo.recoverOnStartup();
      expect(first.committed, 1);
      expect(metadataBox().get('demo|b'), {'v': 3});
      expect(metadataBox().get('demo|c'), {'v': 4});
      expect(metadataBox().get('demo|extra'), {'keep': true});
      expect(
        journalOf(await readJournalMap(intent.operationId)).state,
        JournalState.committed,
      );

      final second = await repo.recoverOnStartup();
      expect(second.scanned, 0);
      expect(second.committed, 0);
      expect(metadataBox().get('demo|c'), {'v': 4});
    },
  );

  test('unknown actual state fails closed and preserves evidence', () async {
    await openSidecars();
    final repo = SyncRepository.instance;
    final intent = await repo.beginIntent(
      operationType: 'metaUpsert',
      targetBox: SyncBoxes.metadata,
      afterValues: {
        'demo|u': {'v': 5},
      },
    );
    await metadataBox().put('demo|u', {'v': 99});

    final report = await repo.recoverOnStartup();
    expect(report.failed, 1);
    expect(report.failures.single['error'], 'unknown_state');
    expect(metadataBox().get('demo|u'), {'v': 99});
    final stored = journalOf(await readJournalMap(intent.operationId));
    expect(stored.state, JournalState.failed);
    expect(stored.lastError, 'unknown_state');
  });

  test('R4 — committing the same intent twice is a no-op', () async {
    await openSidecars();
    final repo = SyncRepository.instance;
    final intent = await repo.beginIntent(
      operationType: 'metaUpsert',
      targetBox: SyncBoxes.metadata,
      afterValues: {
        'demo|r4': {'v': 7},
      },
    );
    final committed = await repo.commitIntent(intent.operationId);
    expect(committed.state, JournalState.committed);
    final snapshot = metadataBox().toMap();

    final again = await repo.commitIntent(intent.operationId);
    expect(again.state, JournalState.committed);
    expect(metadataBox().toMap(), equals(snapshot));
  });

  test(
    'R6 — restart mid-op commits, then the crash budget fails closed',
    () async {
      await openSidecars();
      final repo = SyncRepository.instance;
      final intent = await repo.beginIntent(
        operationType: 'metaUpsert',
        targetBox: SyncBoxes.metadata,
        afterValues: {
          'demo|r6a': {'v': 8},
          'demo|r6b': {'v': 9},
        },
      );
      await metadataBox().put('demo|r6a', {'v': 8});
      final map = await readJournalMap(intent.operationId);
      map['state'] = 'applied';
      await writeJournalMap(intent.operationId, map);

      final recovered = await repo.recoverOnStartup();
      expect(recovered.committed, 1);
      expect(metadataBox().get('demo|r6b'), {'v': 9});

      // A separate op that keeps crashing hits the bounded budget.
      final stuck = await repo.beginIntent(
        operationType: 'metaUpsert',
        targetBox: SyncBoxes.metadata,
        afterValues: {
          'demo|stuck': {'v': 10},
        },
      );
      final stuckMap = await readJournalMap(stuck.operationId);
      stuckMap['state'] = 'applied';
      stuckMap['crashCount'] = JournalLimits.maxCrashRetries;
      await writeJournalMap(stuck.operationId, stuckMap);

      final failed = await repo.recoverOnStartup();
      expect(failed.failed, 1);
      expect(failed.failures.single['error'], 'crash_budget_exhausted');
      expect(metadataBox().containsKey('demo|stuck'), isFalse);
      expect(
        journalOf(await readJournalMap(stuck.operationId)).state,
        JournalState.failed,
      );
    },
  );

  test('attempt budget is bounded for a non-terminal entry', () async {
    await openSidecars();
    final repo = SyncRepository.instance;
    final intent = await repo.beginIntent(
      operationType: 'metaUpsert',
      targetBox: SyncBoxes.metadata,
      afterValues: {
        'demo|attempts': {'v': 11},
      },
    );
    final map = await readJournalMap(intent.operationId);
    map['attempts'] = JournalLimits.maxAttempts;
    await writeJournalMap(intent.operationId, map);

    final report = await repo.recoverOnStartup();
    expect(report.failed, 1);
    expect(report.failures.single['error'], 'max_attempts');
  });

  test('journal retention prunes committed entries above the cap', () async {
    await openSidecars();
    final repo = SyncRepository.instance;
    for (var i = 0; i < JournalLimits.committedKeep + 5; i++) {
      await repo.writeSidecar(
        targetBox: SyncBoxes.metadata,
        operationType: 'testWrite',
        after: {
          'prune|$i': JournalSlot.of({'i': i}),
        },
      );
    }
    final report = await repo.recoverOnStartup();
    expect(report.prunedJournals, greaterThanOrEqualTo(5));
    expect(
      repo.sidecarKeys(SyncBoxes.metadata, prefix: 'jrn|').length,
      lessThanOrEqualTo(JournalLimits.committedKeep),
    );
  });

  test('a corrupted journal hash fails closed and keeps evidence', () async {
    await openSidecars();
    final repo = SyncRepository.instance;
    final intent = await repo.beginIntent(
      operationType: 'metaUpsert',
      targetBox: SyncBoxes.metadata,
      afterValues: {
        'demo|corrupt': {'v': 14},
      },
    );
    final map = await readJournalMap(intent.operationId);
    map['after'] = {
      'demo|corrupt': {
        'present': true,
        'value': {'v': 14},
        'hash': 'deadbeef',
      },
    };
    await writeJournalMap(intent.operationId, map);

    final report = await repo.recoverOnStartup();
    expect(report.failed, 1);
    expect(report.failures.single['error'], 'unreadable_journal');
    expect(metadataBox().containsKey('demo|corrupt'), isFalse);
    expect(
      metadataBox().containsKey(SyncRepository.journalKey(intent.operationId)),
      isTrue,
    );
  });

  test('a future journal schema is never interpreted', () async {
    await openSidecars();
    final repo = SyncRepository.instance;
    final intent = await repo.beginIntent(
      operationType: 'metaUpsert',
      targetBox: SyncBoxes.metadata,
      afterValues: {
        'demo|future': {'v': 15},
      },
    );
    final map = await readJournalMap(intent.operationId);
    map['schemaVersion'] = SyncSchema.version + 1;
    await writeJournalMap(intent.operationId, map);

    final report = await repo.recoverOnStartup();
    expect(report.failed, 1);
    expect(report.failures.single['error'], 'unreadable_journal');
    expect(metadataBox().containsKey('demo|future'), isFalse);
  });

  test('aborted journals expire after the retention window', () async {
    await openSidecars();
    final repo = SyncRepository.instance;
    final old = await repo.beginIntent(
      operationType: 'metaUpsert',
      targetBox: SyncBoxes.metadata,
      afterValues: {
        'demo|old': {'v': 12},
      },
    );
    await repo.abortIntent(old.operationId);
    final recent = await repo.beginIntent(
      operationType: 'metaUpsert',
      targetBox: SyncBoxes.metadata,
      afterValues: {
        'demo|recent': {'v': 13},
      },
    );
    await repo.abortIntent(recent.operationId);

    final map = await readJournalMap(old.operationId);
    map['createdAt'] = '2020-01-01T00:00:00.000Z';
    await writeJournalMap(old.operationId, map);

    final report = await repo.recoverOnStartup();
    expect(report.prunedJournals, 1);
    final keys = repo.sidecarKeys(SyncBoxes.metadata, prefix: 'jrn|');
    expect(keys, contains(SyncRepository.journalKey(recent.operationId)));
    expect(keys, isNot(contains(SyncRepository.journalKey(old.operationId))));
  });
}

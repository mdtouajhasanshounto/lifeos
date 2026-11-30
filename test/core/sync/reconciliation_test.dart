import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/core/sync/identity/reconciler.dart';
import 'package:lifeos/core/sync/identity/reconciliation_plan.dart';
import 'package:lifeos/core/sync/identity/reference_graph.dart';
import 'package:lifeos/core/sync/recovery/reconcile_snapshot.dart';
import 'package:lifeos/core/sync/sync_boxes.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/sync_status.dart';

late Directory tempDir;

Future<void> initHive() async {
  tempDir = await Directory.systemTemp.createTemp('lifeos_reconcile_');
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
  } catch (_) {
    // Windows may keep a handle briefly; the OS temp dir is disposable.
  }
}

class _FinalIdModel {
  _FinalIdModel(this.id);
  final String id;
}

class _MutableIdModel {
  _MutableIdModel(this.id);
  String id;
}

class _FinalIdModelAdapter extends TypeAdapter<_FinalIdModel> {
  @override
  final int typeId = 90;

  @override
  _FinalIdModel read(BinaryReader reader) => _FinalIdModel(reader.readString());

  @override
  void write(BinaryWriter writer, _FinalIdModel obj) =>
      writer.writeString(obj.id);
}

IdentityAuditReport auditWith({
  List<DuplicateIdGroup> duplicates = const [],
  Map<String, int> missing = const {},
}) {
  return IdentityAuditReport(
    runId: 'audit-test',
    startedAt: '2026-01-01T00:00:00.000Z',
    finishedAt: '2026-01-01T00:00:01.000Z',
    boxes: const ['expenses'],
    duplicateGroups: duplicates,
    missingIdCounts: missing,
  );
}

void main() {
  setUp(initHive);
  tearDown(closeAndDelete);

  group('reference graph', () {
    test('reports dangling, ambiguous and orphan references', () async {
      final store = <String, Map<Object, Object?>>{
        'notes': {
          1: {'id': 'n1'},
          2: {'id': 'dup'},
          3: {'id': 'dup'},
        },
        'note_meta': {
          'n1': {
            'links': ['missing', 'dup'],
          },
          'ghost': {'links': <String>[]},
        },
        'tasks': {
          1: {'id': 't1', 'parentId': 't1'},
          2: {'id': 't1'},
          3: {'parentId': 'gone'},
        },
        'ai_trees': {
          'n_n1': {'x': 1},
          't_gone': {'x': 2},
        },
      };
      final report = await ReferenceGraph(
        isBoxOpen: store.containsKey,
        keysOf: (box) => store[box]!.keys.toList(),
        valueOf: (box, key) => store[box]![key],
      ).scan(boxes: ['notes', 'tasks']);

      expect(report.issues, isNotEmpty);
      expect(report.dangling, greaterThanOrEqualTo(2));
      expect(report.ambiguous, greaterThanOrEqualTo(2));
      expect(report.orphans, greaterThanOrEqualTo(2));
      expect(report.isClean, isFalse);
      // Only ids/keys are reported, never record content.
      for (final issue in report.issues) {
        expect(issue.toMap().keys, isNot(contains('links')));
      }
    });

    test(
      'clean graph is reported clean and truncated scan stops early',
      () async {
        final store = <String, Map<Object, Object?>>{
          'notes': {
            1: {'id': 'n1'},
          },
          'note_meta': {
            'n1': {'links': <String>[]},
          },
        };
        final clean = await ReferenceGraph(
          isBoxOpen: store.containsKey,
          keysOf: (box) => store[box]!.keys.toList(),
          valueOf: (box, key) => store[box]![key],
        ).scan(boxes: ['notes']);
        expect(clean.isClean, isTrue);

        final bounded = await ReferenceGraph(
          isBoxOpen: store.containsKey,
          keysOf: (box) => store[box]!.keys.toList(),
          valueOf: (box, key) => store[box]![key],
          maxIssues: 1,
        ).scan(boxes: ['notes']);
        expect(bounded.issues.length, lessThanOrEqualTo(1));
      },
    );
  });

  group('reconcile plan (dry-run)', () {
    late Map<String, Map<Object, Object?>> store;

    Map<Object, Object?> snapshotOf() => {
      for (final entry in store.entries)
        entry.key: {
          for (final record in entry.value.entries)
            record.key: Map<String, Object?>.from(record.value as Map),
        },
    };

    ReconcilePlanner planner(IdentityAuditReport audit) => ReconcilePlanner(
      audit: audit,
      isBoxOpen: store.containsKey,
      keysOf: (box) => store[box]!.keys.toList(),
      valueOf: (box, key) => store[box]![key],
    );

    test('is deterministic, keeps the earliest owner and never writes', () {
      store = {
        'expenses': {
          7: {'id': 'dup', 'createdAt': '2024-01-02T00:00:00Z'},
          3: {'id': 'dup', 'createdAt': '2024-01-01T00:00:00Z'},
          9: {'amount': 10},
        },
      };
      final before = snapshotOf();
      final audit = auditWith(
        duplicates: const [
          DuplicateIdGroup(
            box: 'expenses',
            canonicalId: 'dup',
            localKeys: ['i:7', 'i:3'],
            proposedOwnerKey: 'i:3',
          ),
        ],
        missing: const {'expenses': 1},
      );

      final first = planner(audit).build();
      final second = planner(audit).build();

      expect(store, equals(before), reason: 'planning must not mutate data');
      expect(second.planId, first.planId);
      expect(second.planHash, first.planHash);
      expect(first.entries.map((entry) => entry.toMap()), [
        for (final entry in second.entries) entry.toMap(),
      ]);

      final owner = first.entries.firstWhere((entry) => entry.role == 'owner');
      expect(owner.localKey, 3);
      expect(owner.newCanonicalId, 'dup');

      final reassign = first.applicable.firstWhere(
        (entry) => entry.role == 'reassign',
      );
      expect(reassign.role, 'reassign');
      expect(reassign.localKey, 7);
      expect(
        reassign.newCanonicalId,
        ReconcilePlanner.deriveId('expenses', 'dup', 'i:7'),
      );
      expect(SyncRecordIdentity.looksLikeUuid(reassign.newCanonicalId), isTrue);

      final assign = first.assignments.single;
      expect(assign.localKey, 9);
      expect(
        assign.newCanonicalId,
        ReconcilePlanner.deriveId('expenses', '<missing>', 'i:9'),
      );
    });

    test('duplicates in a referenced box are blocked by default', () {
      store = {
        'tasks': {
          1: {'id': 't', 'createdAt': '2024-02-01T00:00:00Z'},
          2: {'id': 't', 'createdAt': '2024-01-01T00:00:00Z'},
        },
      };
      final audit = auditWith(
        duplicates: const [
          DuplicateIdGroup(
            box: 'tasks',
            canonicalId: 't',
            localKeys: ['i:1', 'i:2'],
            proposedOwnerKey: 'i:2',
          ),
        ],
      );

      final blocked = planner(audit).build();
      expect(blocked.applicable.map((entry) => entry.role), ['owner']);
      expect(
        blocked.blocked.single.blockedReason,
        SyncErrorCodes.ambiguousReference,
      );
      expect(blocked.blocked.single.blockedRelations, isNotEmpty);

      final explicit = ReconcilePlanner(
        audit: audit,
        isBoxOpen: store.containsKey,
        keysOf: (box) => store[box]!.keys.toList(),
        valueOf: (box, key) => store[box]![key],
        assumeChildrenBelongToOwner: true,
      ).build();
      expect(explicit.reassignments.single.localKey, 1);
      expect(explicit.reassignments.single.blockedReason, isNull);
    });

    test('models with a non-writable id are blocked as unsupported', () {
      store = {
        'expenses': {
          1: _FinalIdModel('dup'),
          2: _FinalIdModel('dup'),
          3: _MutableIdModel('dup'),
          4: _MutableIdModel('dup'),
        },
      };
      final blocked = planner(
        auditWith(
          duplicates: const [
            DuplicateIdGroup(
              box: 'expenses',
              canonicalId: 'dup',
              localKeys: ['i:1', 'i:2', 'i:3', 'i:4'],
              proposedOwnerKey: 'i:1',
            ),
          ],
        ),
      ).build();

      final finalBlocked = blocked.blocked
          .where((entry) => entry.localKey == 2)
          .single;
      expect(finalBlocked.blockedReason, SyncErrorCodes.unsupportedRecordModel);
      expect(SyncRecordIdentity.canWriteId(_FinalIdModel('x')), isFalse);
      expect(SyncRecordIdentity.canWriteId(_MutableIdModel('x')), isTrue);
    });

    test('derived ids never collide with an existing id', () {
      final salt = ReconcilePlanner.deriveId('expenses', 'dup', 'i:2');
      store = {
        'expenses': {
          1: {'id': 'dup'},
          2: {'id': 'dup'},
          3: {'id': salt},
        },
      };
      final plan = planner(
        auditWith(
          duplicates: const [
            DuplicateIdGroup(
              box: 'expenses',
              canonicalId: 'dup',
              localKeys: ['i:1', 'i:2'],
              proposedOwnerKey: 'i:1',
            ),
          ],
        ),
      ).build();
      expect(plan.assignments, isEmpty);
      final reassign = plan.reassignments.single;
      expect(reassign.newCanonicalId, isNot(salt));
      expect(
        reassign.newCanonicalId,
        ReconcilePlanner.deriveId('expenses', 'dup', 'i:2', attempt: 1),
      );
    });
  });

  group('reconciler (Hive)', () {
    Future<Box<dynamic>> openExpenses() async {
      await openSidecars();
      return Hive.openBox<dynamic>('expenses');
    }

    Future<void> seedDuplicates(Box<dynamic> box) async {
      await box.put(0, {
        'id': 'dup',
        'createdAt': '2024-01-02T00:00:00Z',
        'amount': 100,
      });
      await box.put(1, {
        'id': 'dup',
        'createdAt': '2024-01-01T00:00:00Z',
        'amount': 200,
      });
      await box.put(2, {'amount': 300});
    }

    test('guards fail before any user write', () async {
      final box = await openExpenses();
      await seedDuplicates(box);
      final original = box.toMap();
      final reconciler = Reconciler(SyncRepository.instance);
      final plan = await reconciler.plan(boxes: ['expenses']);
      expect(plan.entries, hasLength(3));
      expect(plan.reassignments, hasLength(1));
      expect(plan.assignments, hasLength(1));

      await expectLater(
        reconciler.apply(
          plan: plan,
          confirmation: 'reconcile',
          snapshot: ReconcileSnapshot(
            snapshotId: 'x',
            createdAt: '',
            directory: tempDir.path,
            boxes: const {},
            totalBytes: 0,
            schemaVersion: 1,
          ),
        ),
        throwsA(isA<ConfirmationRequiredException>()),
      );
      expect(box.toMap(), equals(original));

      final snapshot = await ReconcileSnapshot.create(
        snapshotId: 'exp-1',
        boxes: const ['expenses'],
        baseDir: tempDir,
      );
      // A snapshot that does not cover every touched box must block the run.
      final habits = await Hive.openBox<dynamic>('habits');
      await habits.put(0, {'id': 'h1'});
      final partial = await ReconcileSnapshot.create(
        snapshotId: 'hab-1',
        boxes: const ['habits'],
        baseDir: tempDir,
      );
      await expectLater(
        reconciler.apply(
          plan: plan,
          confirmation: 'RECONCILE',
          snapshot: partial,
        ),
        throwsA(isA<SnapshotRequiredException>()),
      );
      expect(box.toMap(), equals(original));
      expect(snapshot.covers(const ['expenses']), isTrue);

      final tampered = ReconcilePlan(
        planId: plan.planId,
        planHash: plan.planHash,
        generatedAt: plan.generatedAt,
        entries: [
          for (final entry in plan.entries)
            entry.isReassignment
                ? ReconcileEntry(
                    box: entry.box,
                    localKey: entry.localKey,
                    localKeyTag: entry.localKeyTag,
                    oldCanonicalId: entry.oldCanonicalId,
                    newCanonicalId: 'rcp-tampered',
                    role: entry.role,
                    recordHash: entry.recordHash,
                    recordKind: entry.recordKind,
                    blockedReason: entry.blockedReason,
                    blockedRelations: entry.blockedRelations,
                  )
                : entry,
        ],
      );
      await expectLater(
        reconciler.apply(
          plan: tampered,
          confirmation: 'RECONCILE',
          snapshot: await ReconcileSnapshot.create(
            snapshotId: 'exp-2',
            boxes: const ['expenses'],
            baseDir: tempDir,
          ),
        ),
        throwsA(isA<PlanMismatchException>()),
      );
      expect(box.toMap(), equals(original));
    });

    test(
      'apply remaps deterministically, is idempotent and rolls back',
      () async {
        final box = await openExpenses();
        await seedDuplicates(box);
        final original = box.toMap();
        final reconciler = Reconciler(SyncRepository.instance);
        final plan = await reconciler.plan(boxes: ['expenses']);
        final snapshot = await ReconcileSnapshot.create(
          snapshotId: 'exp-3',
          boxes: const ['expenses'],
          baseDir: tempDir,
        );

        final report = await reconciler.apply(
          plan: plan,
          confirmation: 'RECONCILE',
          snapshot: snapshot,
        );
        expect(report.finished, isTrue);
        expect(report.applied, 2);
        expect(report.failed, 0);

        final expectedReassign = ReconcilePlanner.deriveId(
          'expenses',
          'dup',
          'i:0',
        );
        final expectedAssign = ReconcilePlanner.deriveId(
          'expenses',
          '<missing>',
          'i:2',
        );
        final after = Hive.box<dynamic>('expenses').toMap();
        expect(after.keys, original.keys);
        expect(after[0]['id'], expectedReassign);
        expect(after[0]['amount'], 100);
        expect(after[1]['id'], 'dup');
        expect(after[2]['id'], expectedAssign);
        expect(after[2]['amount'], 300);

        final repo = SyncRepository.instance;
        expect(repo.getMeta('expenses', expectedReassign), isNotNull);
        expect(repo.resolveCanonicalId('expenses', 0), expectedReassign);
        expect(repo.resolveCanonicalId('expenses', 2), expectedAssign);

        final journals = [
          for (final key in repo.sidecarKeys(
            SyncBoxes.metadata,
            prefix: 'jrn|',
          ))
            JournalEntry.fromMap(repo.readSidecarMap(SyncBoxes.metadata, key)!),
        ].where((entry) => entry.operationType == 'reconcileRecord').toList();
        expect(journals, hasLength(2));
        expect(
          journals.every((entry) => entry.state == JournalState.committed),
          isTrue,
        );
        expect(
          journals.every((entry) => entry.extras['runId'] == plan.planId),
          isTrue,
        );

        final again = await reconciler.apply(
          plan: plan,
          confirmation: 'RECONCILE',
          snapshot: snapshot,
        );
        expect(again.applied, 0);
        expect(again.skipped, 2);
        expect(again.finished, isTrue);
        expect(Hive.box<dynamic>('expenses').toMap(), equals(after));

        final rolledBack = await reconciler.rollback(
          runId: plan.planId,
          confirmation: 'RECONCILE',
        );
        expect(rolledBack.state, 'rolled_back');
        expect(Hive.box<dynamic>('expenses').toMap(), equals(original));
        expect(reconciler.status()?.state, 'rolled_back');
      },
    );

    test(
      'snapshot is byte-exact, detects tampering and restores files',
      () async {
        final box = await openExpenses();
        await seedDuplicates(box);
        final original = box.toMap();
        final snapshot = await ReconcileSnapshot.create(
          snapshotId: 'exp-4',
          boxes: const ['expenses'],
          baseDir: tempDir,
        );
        expect(snapshot.boxes, contains('expenses'));
        expect((await snapshot.verify()).ok, isTrue);

        await Hive.box<dynamic>('expenses')
            .put(0, {'id': 'changed', 'amount': 1});
        await snapshot.restore();
        expect(Hive.box<dynamic>('expenses').toMap(), equals(original));

        final copy = File(
          [
            snapshot.directory,
            snapshot.boxes['expenses']!.fileName,
          ].join(Platform.pathSeparator),
        );
        await copy.writeAsString('tampered', mode: FileMode.append);
        final verification = await snapshot.verify();
        expect(verification.ok, isFalse);
        await expectLater(
          snapshot.restore(),
          throwsA(isA<SnapshotVerificationException>()),
        );
      },
    );

    test(
      'typed models with a final id are refused without a journal',
      () async {
        final box = await openExpenses();
        if (!Hive.isAdapterRegistered(90)) {
          Hive.registerAdapter(_FinalIdModelAdapter());
        }
        await box.put(0, _FinalIdModel('dup'));
        await box.put(1, _FinalIdModel('dup'));
        final reconciler = Reconciler(SyncRepository.instance);
        final plan = await reconciler.plan(boxes: ['expenses']);
        expect(plan.applicable.map((entry) => entry.role), ['owner']);
        expect(
          plan.blocked.single.blockedReason,
          SyncErrorCodes.unsupportedRecordModel,
        );

        final snapshot = await ReconcileSnapshot.create(
          snapshotId: 'exp-5',
          boxes: const ['expenses'],
          baseDir: tempDir,
        );
        final report = await reconciler.apply(
          plan: plan,
          confirmation: 'RECONCILE',
          snapshot: snapshot,
        );
        expect(report.applied, 0);
        final reopened = Hive.box<dynamic>('expenses');
        expect(reopened.length, 2);
        expect((reopened.get(0) as _FinalIdModel).id, 'dup');
        expect(
          SyncRepository.instance
              .sidecarKeys(SyncBoxes.metadata, prefix: 'jrn|')
              .where((key) {
                final raw = SyncRepository.instance.readSidecarMap(
                  SyncBoxes.metadata,
                  key,
                );
                return raw?['operationType'] == 'reconcileRecord';
              }),
          isEmpty,
        );
      },
    );
  });

  group('user journal', () {
    test('recovery rolls forward, fails closed on unknown state', () async {
      await openSidecars();
      final box = await Hive.openBox<dynamic>('expenses');
      final repo = SyncRepository.instance;
      await box.put(0, {'id': 'a'});

      final prepared = await repo.beginUserIntent(
        box: 'expenses',
        operationType: 'reconcileRecord',
        afterValues: {
          0: {'id': 'b'},
        },
      );
      await box.put(0, {'id': 'b'});
      final recovered = await repo.recoverOnStartup();
      expect(recovered.committed, greaterThanOrEqualTo(1));
      final committed = JournalEntry.fromMap(
        repo.readSidecarMap(
          SyncBoxes.metadata,
          SyncRepository.journalKey(prepared.operationId),
        )!,
      );
      expect(committed.state, JournalState.committed);

      final unknown = await repo.beginUserIntent(
        box: 'expenses',
        operationType: 'reconcileRecord',
        afterValues: {
          0: {'id': 'c'},
        },
      );
      await box.put(0, {'id': 'ghost'});
      await repo.recoverOnStartup();
      final failed = JournalEntry.fromMap(
        repo.readSidecarMap(
          SyncBoxes.metadata,
          SyncRepository.journalKey(unknown.operationId),
        )!,
      );
      expect(failed.state, JournalState.failed);
      expect(failed.lastError, 'unknown_state');
      expect(box.get(0), {'id': 'ghost'});
    });

    test('revert is idempotent and forbidden targets are rejected', () async {
      await openSidecars();
      final box = await Hive.openBox<dynamic>('expenses');
      final repo = SyncRepository.instance;
      await box.put(0, {'id': 'old', 'v': 1});

      final intent = await repo.beginUserIntent(
        box: 'expenses',
        operationType: 'reconcileRecord',
        afterValues: {
          0: {'id': 'new', 'v': 1},
        },
      );
      expect(
        (await repo.applyUserIntent(intent.operationId)).state,
        JournalState.committed,
      );
      expect(box.get(0), {'id': 'new', 'v': 1});

      final reverted = await repo.revertJournal(intent.operationId);
      expect(reverted.state, JournalState.aborted);
      expect(reverted.completionState, 'reverted');
      expect(box.get(0), {'id': 'old', 'v': 1});
      expect(
        (await repo.revertJournal(intent.operationId)).state,
        JournalState.aborted,
      );

      await Hive.openBox<dynamic>('clipboard');
      await expectLater(
        repo.beginUserIntent(
          box: 'clipboard',
          operationType: 'reconcileRecord',
          afterValues: {
            0: {'id': 'x'},
          },
        ),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.forbiddenTarget,
          ),
        ),
      );
    });
  });
}

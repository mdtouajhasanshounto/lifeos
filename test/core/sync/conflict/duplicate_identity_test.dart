import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/conflict/conflict_resolver.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_conflict_fixtures.dart';

DuplicateGroup groupOf(
  List<DuplicateRecord> records, {
  Set<String> children = const <String>{},
}) => DuplicateGroup(
  box: 'notes',
  canonicalId: 'dup-id',
  records: records,
  relatedChildKeys: children,
);

void main() {
  group('duplicate id reconciliation', () {
    test('ID-01 earliest createdAt owns; losers get deterministic new ids', () {
      final group = groupOf(<DuplicateRecord>[
        const DuplicateRecord(
          hiveKeyLabel: 'i:7',
          createdAt: '2026-01-02T00:00:00Z',
          data: <String, Object?>{'title': 'later'},
        ),
        const DuplicateRecord(
          hiveKeyLabel: 'i:3',
          createdAt: '2026-01-01T00:00:00Z',
          data: <String, Object?>{'title': 'earlier'},
        ),
      ]);
      final first = DuplicateIdentityResolver.plan(
        group,
        runId: 'run-1',
        now: fixtureNow,
      );
      final second = DuplicateIdentityResolver.plan(
        group,
        runId: 'run-1',
        now: fixtureNow,
      );

      expect(first.ownerKey, 'i:3');
      expect(first.remaps, hasLength(1));
      expect(first.remaps.single.contentHash, isNotEmpty);
      expect(first.remaps.single.newId, second.remaps.single.newId);
      expect(first.remaps.single.newId, isNot('dup-id'));
    });

    test('ID-02 simultaneous cross-device claim uses lower deviceTag', () {
      final group = groupOf(<DuplicateRecord>[
        const DuplicateRecord(
          hiveKeyLabel: 'i:9',
          createdAt: '2026-01-01T00:00:00Z',
          deviceTag: 'B',
          data: <String, Object?>{'title': 'b'},
        ),
        const DuplicateRecord(
          hiveKeyLabel: 'i:2',
          createdAt: '2026-01-01T00:00:00Z',
          deviceTag: 'A',
          data: <String, Object?>{'title': 'a'},
        ),
      ]);
      final plan = DuplicateIdentityResolver.plan(
        group,
        runId: 'run-2',
        now: fixtureNow,
      );
      expect(plan.ownerKey, 'i:2');
      expect(plan.remaps.single.hiveKeyLabel, 'i:9');
    });

    test('ID-03 related children are copied for owner and remapped id', () {
      final group = groupOf(
        <DuplicateRecord>[
          const DuplicateRecord(
            hiveKeyLabel: 'i:1',
            createdAt: '2026-01-01T00:00:00Z',
            data: <String, Object?>{},
          ),
          const DuplicateRecord(
            hiveKeyLabel: 'i:2',
            createdAt: '2026-01-02T00:00:00Z',
            data: <String, Object?>{},
          ),
        ],
        children: const <String>{'meta:1', 'media:1'},
      );
      final plan = DuplicateIdentityResolver.plan(
        group,
        runId: 'run-3',
        now: fixtureNow,
      );
      expect(
        plan.childCopies.map((target) => target.childKey).toSet(),
        <String>{'meta:1', 'media:1'},
      );
      expect(
        plan.childCopies.map((target) => target.parentId).toSet(),
        containsAll(<String>['dup-id', plan.remaps.single.newId]),
      );
    });

    test('ID-04 interrupted run refuses sync and resumes or rolls back', () {
      final group = groupOf(
        <DuplicateRecord>[
          const DuplicateRecord(
            hiveKeyLabel: 'i:1',
            createdAt: '2026-01-01T00:00:00Z',
            data: <String, Object?>{},
          ),
          const DuplicateRecord(
            hiveKeyLabel: 'i:2',
            createdAt: '2026-01-02T00:00:00Z',
            data: <String, Object?>{},
          ),
        ],
        children: const <String>{'meta:1'},
      );
      final plan = DuplicateIdentityResolver.plan(
        group,
        runId: 'run-4',
        now: fixtureNow,
      );
      final ledger = DuplicateReconcileLedger();
      final started = ledger.begin(plan);
      expect(started.safeToSync, isTrue);

      final partial = ledger.applyStep('run-4', plan.stepIds.first);
      expect(partial.phase, ReconcileRunPhase.applied);
      expect(partial.safeToSync, isFalse);

      final resumed = ledger.begin(plan);
      expect(resumed.appliedSteps, partial.appliedSteps);
      expect(resumed.hasUnappliedSteps, isTrue);
      expect(
        () => ledger.commit('run-4'),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.partialWrite,
          ),
        ),
      );

      final rolledBack = ledger.rollback('run-4');
      expect(rolledBack.safeToSync, isTrue);
      expect(rolledBack.appliedSteps, isEmpty);
    });

    test('ID-05 rerun after commit produces no additional changes', () {
      final group = groupOf(<DuplicateRecord>[
        const DuplicateRecord(
          hiveKeyLabel: 'i:1',
          createdAt: '2026-01-01T00:00:00Z',
          data: <String, Object?>{},
        ),
        const DuplicateRecord(
          hiveKeyLabel: 'i:2',
          createdAt: '2026-01-02T00:00:00Z',
          data: <String, Object?>{},
        ),
      ]);
      final plan = DuplicateIdentityResolver.plan(
        group,
        runId: 'run-5',
        now: fixtureNow,
      );
      final ledger = DuplicateReconcileLedger();
      var run = ledger.begin(plan);
      for (final step in plan.stepIds) {
        run = ledger.applyStep('run-5', step);
      }
      ledger.commit('run-5');

      final rerunPlan = DuplicateIdentityResolver.plan(
        group,
        runId: 'run-5',
        now: fixtureNow,
      );
      final rerun = ledger.begin(rerunPlan);
      expect(rerun.plan.remaps, hasLength(plan.remaps.length));
      expect(rerun.phase, ReconcileRunPhase.committed);
      expect(rerun.plan.stepIds, plan.stepIds);
      expect(run.phase, ReconcileRunPhase.applied);
    });
  });
}

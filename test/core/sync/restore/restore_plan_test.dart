import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/restore/restore_plan.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_restore_fakes.dart';

void main() {
  test('merge is the default and never silently overwrites local data', () {
    final manifest = fixtureManifest(modules: const <String>{'notes'});
    final plan = RestorePlanner().build(
      restoreId: 'rst_merge',
      manifest: manifest,
      mode: RestoreMode.merge,
      selection: const <String>{},
      expectedSnapshotBytes: 64,
      now: DateTime.utc(2026, 11, 30),
      input: RestorePlanningInput(
        remoteRecords: <String, Map<String, RestoreRecordRef>>{
          'notes': <String, RestoreRecordRef>{
            'n1': RestoreRecordRef(
              module: 'notes',
              id: 'n1',
              hash: fixtureHash('remote'),
            ),
          },
        },
        localHashes: <String, Map<String, String>>{
          'notes': <String, String>{'n1': fixtureHash('local')},
        },
      ),
    );

    final row = plan.modules.single;
    expect(plan.mode, RestoreMode.merge);
    expect(row.actions['n1'], RestoreAction.conflict);
    expect(row.mirrorDeletes, 0);
    expect(plan.totalMirrorDeletes, 0);
  });

  test('selective mode expands dependencies transitively', () {
    final manifest = fixtureManifest(modules: const <String>{'tasks'});
    final plan = RestorePlanner().build(
      restoreId: 'rst_selective',
      manifest: manifest,
      mode: RestoreMode.selective,
      selection: const <String>{'tasks'},
      expectedSnapshotBytes: 0,
      now: DateTime.utc(2026, 11, 30),
      input: const RestorePlanningInput(
        remoteRecords: <String, Map<String, RestoreRecordRef>>{},
        localHashes: <String, Map<String, String>>{},
      ),
    );

    expect(
      plan.expandedModules,
      containsAll(<String>[
        'tasks',
        'task_profiles',
        'task_covers',
        'task_versions',
        'task_templates',
        'task_filters',
      ]),
    );
    // tasks + তার ১২টি child module (আগের 6 প্রত্যাশা পুরনো ছিল)।
    expect(plan.modules.length, 13);
  });

  test('replace mirrors remote state and local-only deletions', () {
    final manifest = fixtureManifest(modules: const <String>{'notes'});
    final plan = RestorePlanner().build(
      restoreId: 'rst_replace',
      manifest: manifest,
      mode: RestoreMode.replace,
      selection: const <String>{},
      expectedSnapshotBytes: 10,
      now: DateTime.utc(2026, 11, 30),
      input: RestorePlanningInput(
        remoteRecords: <String, Map<String, RestoreRecordRef>>{
          'notes': <String, RestoreRecordRef>{
            'n1': RestoreRecordRef(
              module: 'notes',
              id: 'n1',
              hash: fixtureHash('remote'),
              tombstone: true,
            ),
          },
        },
        localHashes: <String, Map<String, String>>{
          'notes': <String, String>{
            'n1': fixtureHash('local'),
            'local-only': fixtureHash('keep'),
          },
        },
      ),
    );

    expect(plan.modules.single.actions['n1'], RestoreAction.mirrorDelete);
    expect(
      plan.modules.single.actions['local-only'],
      RestoreAction.mirrorDelete,
    );
    expect(plan.totalMirrorDeletes, 2);
  });

  test('plan hash is deterministic for identical metadata', () {
    RestorePlan build() => RestorePlanner().build(
      restoreId: 'rst_stable',
      manifest: fixtureManifest(modules: const <String>{'notes'}),
      mode: RestoreMode.merge,
      selection: const <String>{},
      expectedSnapshotBytes: 12,
      now: DateTime.utc(2026, 11, 30),
      input: const RestorePlanningInput(
        remoteRecords: <String, Map<String, RestoreRecordRef>>{},
        localHashes: <String, Map<String, String>>{},
      ),
    );

    expect(build().planHash, build().planHash);
  });

  test('incompatible manifests are rejected before any key use', () {
    expect(
      () => RestorePlanner().build(
        restoreId: 'rst_bad',
        manifest: fixtureManifest(formatVersion: 99),
        mode: RestoreMode.merge,
        selection: const <String>{},
        expectedSnapshotBytes: 0,
        now: DateTime.utc(2026, 11, 30),
        input: const RestorePlanningInput(
          remoteRecords: <String, Map<String, RestoreRecordRef>>{},
          localHashes: <String, Map<String, String>>{},
        ),
      ),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.schemaIncompatible,
        ),
      ),
    );
  });
}

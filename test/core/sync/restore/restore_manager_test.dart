import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/restore/restore_manager.dart';
import 'package:lifeos/core/sync/restore/restore_plan.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_restore_fakes.dart';

void main() {
  test('wrong RESTORE phrase causes zero snapshot or target writes', () async {
    final harness = buildRestoreHarness();
    await harness.files.writeAll(<String, Uint8List>{
      'notes|n1': fixtureBytes('original'),
    });
    final plan = await previewPlan(harness, mode: RestoreMode.replace);

    await expectLater(
      harness.manager.apply(
        plan: plan,
        gate: const TypedRestoreKeyGate(),
        typedConfirmation: 'restore',
        previewAcknowledged: true,
      ),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.confirmationRequired,
        ),
      ),
    );
    expect(await journalPhase(harness), isNull);
    expect(utf8Text(harness.files.files['notes|n1']!), 'original');
    expect(harness.target.writeCounts, isEmpty);
  });

  test('merge apply verifies snapshot, writes modules, and commits', () async {
    final harness = buildRestoreHarness();
    await harness.files.writeAll(<String, Uint8List>{
      'notes|n1': fixtureBytes('before'),
    });
    final plan = await previewPlan(harness);

    final result = await harness.manager.apply(
      plan: plan,
      gate: const TypedRestoreKeyGate(),
      typedConfirmation: '',
      previewAcknowledged: false,
    );

    expect(result.committed, isTrue);
    expect(result.appliedModules, containsAll(<String>['notes', 'tasks']));
    expect(result.snapshot.entryCount, greaterThan(0));
    expect(await journalPhase(harness), RestoreJournalPhase.done);
    expect(utf8Text(harness.files.files['notes|n1']!), 'note-one');
    expect(utf8Text(harness.files.files['tasks|t1']!), 'task-one');
  });

  test(
    'a module failing verification is rolled back without reverting peers',
    () async {
      final harness = buildRestoreHarness(
        target: FixtureRestoreTarget(failVerification: const <String>{'notes'}),
      );
      final plan = await previewPlan(harness);

      final result = await harness.manager.apply(
        plan: plan,
        gate: const TypedRestoreKeyGate(),
        typedConfirmation: '',
        previewAcknowledged: false,
      );

      expect(result.appliedModules, contains('tasks'));
      expect(result.rolledBackModules, contains('notes'));
      expect(harness.target.writeCounts.containsKey('notes'), isFalse);
      expect(harness.target.writeCounts['tasks'], 1);
      expect(result.committed, isTrue);
    },
  );

  test(
    'interrupted apply is rolled back from the encrypted snapshot',
    () async {
      final crash = ThrowingCrashHook(const <String>{'after_intent'});
      final harness = buildRestoreHarness(crashHook: crash);
      await harness.files.writeAll(<String, Uint8List>{
        'notes|n1': fixtureBytes('pre-restore'),
      });
      final plan = await previewPlan(harness);

      await expectLater(
        harness.manager.apply(
          plan: plan,
          gate: const TypedRestoreKeyGate(),
          typedConfirmation: '',
          previewAcknowledged: false,
        ),
        throwsA(isA<SyncException>()),
      );
      expect(await journalPhase(harness), RestoreJournalPhase.prepared);

      final recovery = await harness.manager.recover();
      expect(recovery.action, 'rolled_back');
      expect(await journalPhase(harness), RestoreJournalPhase.rolledBack);
      expect(utf8Text(harness.files.files['notes|n1']!), 'pre-restore');
    },
  );

  test('missing media is reported without failing the data restore', () async {
    final ref = RestoreMediaRef(
      module: 'notes',
      sha256: fixtureHash('missing-media'),
      bytes: 32,
    );
    final source = FixtureRestoreSource(media: <RestoreMediaRef>[ref]);
    final harness = buildRestoreHarness(source: source);
    final plan = await previewPlan(harness);

    final result = await harness.manager.apply(
      plan: plan,
      gate: const TypedRestoreKeyGate(),
      typedConfirmation: '',
      previewAcknowledged: false,
    );

    expect(result.committed, isTrue);
    expect(result.mediaApplied, 0);
    expect(result.missingMedia.single.sha256, ref.sha256);
  });

  test('corrupted snapshot blocks all writes', () async {
    final harness = buildRestoreHarness(decrypt: wrongKeyDecrypt);
    final plan = await previewPlan(harness);

    await expectLater(
      harness.manager.apply(
        plan: plan,
        gate: const TypedRestoreKeyGate(),
        typedConfirmation: '',
        previewAcknowledged: false,
      ),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.snapshotVerificationFailed,
        ),
      ),
    );
    expect(harness.target.writeCounts, isEmpty);
    expect(await journalPhase(harness), isNull);
  });

  test(
    'replace succeeds only with the exact phrase and preview acknowledgement',
    () async {
      final harness = buildRestoreHarness();
      final plan = await previewPlan(harness, mode: RestoreMode.replace);

      final result = await harness.manager.apply(
        plan: plan,
        gate: const TypedRestoreKeyGate(),
        typedConfirmation: 'RESTORE',
        previewAcknowledged: true,
      );
      expect(result.mode, RestoreMode.replace);
      expect(result.committed, isTrue);
    },
  );
}

Future<String?> journalPhase(RestoreHarness harness) async =>
    (await harness.journal.read())?.phase;

String utf8Text(Uint8List bytes) => String.fromCharCodes(bytes);

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/restore/safety_snapshot.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_restore_fakes.dart';

void main() {
  SafetySnapshotService serviceFor(InMemorySafetySnapshotFileStore store) =>
      SafetySnapshotService(
        fileStore: store,
        encryptBytes: (bytes) async => fixtureEncrypt(bytes),
        decryptBytes: (bytes) async => fixtureDecrypt(bytes),
      );

  test('captures an encrypted byte-exact snapshot and verifies it', () async {
    final store = InMemorySafetySnapshotFileStore(<String, Uint8List>{
      'notes|n1': fixtureBytes('private-note-body'),
    });
    final service = serviceFor(store);

    final snapshot = await service.capture(
      snapshotId: 'snap_1',
      canonicalPaths: const <String>['notes|n1'],
    );
    final verification = await service.verify(snapshot);

    expect(verification.valid, isTrue);
    expect(verification.restoredEntryCount, 1);
    expect(snapshot.summary.entryCount, 1);
    expect(
      String.fromCharCodes(snapshot.encryptedPayload),
      isNot(contains('private-note-body')),
    );
    expect(snapshot.summary.toString(), isNot(contains('private-note-body')));
  });

  test('tampered snapshots fail verification and rollback', () async {
    final store = InMemorySafetySnapshotFileStore(<String, Uint8List>{
      'notes|n1': fixtureBytes('original'),
    });
    final service = serviceFor(store);
    final snapshot = await service.capture(
      snapshotId: 'snap_2',
      canonicalPaths: const <String>['notes|n1'],
    );
    await store.writeAll(<String, Uint8List>{
      'notes|n1': fixtureBytes('overwritten'),
    });

    final tampered = SafetySnapshot.forRecovery(
      snapshotId: snapshot.snapshotId,
      encryptedPayload: Uint8List.fromList(<int>[
        ...snapshot.encryptedPayload,
        0xff,
      ]),
      summary: snapshot.summary,
    );
    final verification = await service.verify(tampered);
    expect(verification.valid, isFalse);
    expect(verification.reasonCode, SyncErrorCodes.snapshotVerificationFailed);
    await expectLater(
      service.rollback(tampered),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.partialWrite,
        ),
      ),
    );
  });

  test('rollback restores exact bytes and is idempotent', () async {
    final store = InMemorySafetySnapshotFileStore(<String, Uint8List>{
      'tasks|t1': fixtureBytes('before'),
    });
    final service = serviceFor(store);
    final snapshot = await service.capture(
      snapshotId: 'snap_3',
      canonicalPaths: const <String>['tasks|t1'],
    );
    await store.writeAll(<String, Uint8List>{
      'tasks|t1': fixtureBytes('after'),
    });

    await service.rollback(snapshot);
    final first = store.files['tasks|t1']!;
    await service.rollback(snapshot);
    final second = store.files['tasks|t1']!;

    expect(String.fromCharCodes(first), 'before');
    expect(second, equals(first));
  });
}

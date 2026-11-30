import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/restore/restore_manager.dart';
import 'package:lifeos/core/sync/restore/restore_plan.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '../core/sync/restore/_restore_fakes.dart';

void main() {
  const secret = 'super-private-note-body';

  test('wrong confirmation phrase performs zero writes', () async {
    final harness = buildRestoreHarness();
    await harness.files.writeAll(<String, Uint8List>{
      'notes|n1': fixtureBytes(secret),
    });
    final plan = await harness.manager.preview(
      restoreId: 'rst_security',
      mode: RestoreMode.replace,
      selection: const <String>{},
    );

    await expectLater(
      harness.manager.apply(
        plan: plan,
        gate: const TypedRestoreKeyGate(),
        typedConfirmation: 'RESTORE ',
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
    expect(harness.journal.encoded, isNull);
    expect(String.fromCharCodes(harness.files.files['notes|n1']!), secret);
  });

  test(
    'safe representations never contain record bodies or key phrases',
    () async {
      final harness = buildRestoreHarness();
      await harness.files.writeAll(<String, Uint8List>{
        'notes|n1': fixtureBytes(secret),
      });
      final plan = await harness.manager.preview(
        restoreId: 'rst_safe_strings',
        mode: RestoreMode.merge,
        selection: const <String>{},
      );
      final result = await harness.manager.apply(
        plan: plan,
        gate: const TypedRestoreKeyGate(),
        typedConfirmation: '',
        previewAcknowledged: false,
      );

      final representations = <String>[
        plan.toString(),
        result.toString(),
        (await harness.journal.read()).toString(),
        harness.journal.encoded ?? '',
        const SyncException(
          SyncErrorCodes.invalidState,
          'safe message only',
        ).toString(),
      ];
      for (final text in representations) {
        expect(text, isNot(contains(secret)));
        expect(text, isNot(contains('passphrase')));
        expect(text, isNot(contains('recovery-key')));
      }
    },
  );

  test('media content hashes are reported without absolute paths', () async {
    final ref = RestoreMediaRef(
      module: 'notes',
      sha256: fixtureHash('media'),
      bytes: 10,
      ownerId: 'n1',
    );
    final source = FixtureRestoreSource(media: <RestoreMediaRef>[ref]);
    final harness = buildRestoreHarness(source: source);
    final plan = await harness.manager.preview(
      restoreId: 'rst_media',
      mode: RestoreMode.merge,
      selection: const <String>{},
    );
    final result = await harness.manager.apply(
      plan: plan,
      gate: const TypedRestoreKeyGate(),
      typedConfirmation: '',
      previewAcknowledged: false,
    );

    expect(result.missingMedia.single.sha256, ref.sha256);
    expect(plan.toString(), isNot(contains('C:\\')));
    expect(plan.toString(), isNot(contains('/Users/')));
  });
}

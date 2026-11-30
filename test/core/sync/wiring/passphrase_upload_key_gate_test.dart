import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/security/key_store.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/wiring/passphrase_upload_key_gate.dart';
import 'package:lifeos/core/sync/wiring/secure_keyring_store.dart';

import '../security/_fake_crypto.dart';
import '_wiring_fakes.dart';

void main() {
  late SecureKeyringStore keyringStore;
  late PassphraseUploadKeyGate gate;

  setUp(() {
    keyringStore = SecureKeyringStore(backend: MemorySecureStorageBackend());
    gate = PassphraseUploadKeyGate(
      keyStore: KeyStore(
        backend: FakeCryptoBackend(),
        probe: const FakeMemoryProbe(),
      ),
      keyringStore: keyringStore,
    );
  });

  Future<void> setupGate() => gate.setup(
    passphrase: fixturePassphrase,
    confirmation: fixturePassphrase,
    backupId: fixtureBackupId,
  );

  test('setup pins the chain id and installs transient key material', () async {
    await setupGate();

    expect(gate.isUnlocked, isTrue);
    expect(gate.current(), isNotNull);
    expect(gate.current()!.masterKey.length, 32);
    expect(gate.current()!.keyring.backupId, fixtureBackupId);
    expect(await gate.hasKeyring(), isTrue);
    expect(gate.toString(), isNot(contains(fixturePassphrase)));
  });

  test('setup fails closed when a keyring already exists', () async {
    await setupGate();
    await expectLater(
      setupGate(),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.invalidState,
        ),
      ),
    );
  });

  test('wrong passphrase leaves the gate locked', () async {
    await setupGate();
    gate.lock();
    expect(gate.current(), isNull);

    await expectLater(
      gate.unlock('not the right passphrase'),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.wrongPassphrase,
        ),
      ),
    );
    expect(gate.isUnlocked, isFalse);
  });

  test('correct passphrase unlocks the same chain after a lock', () async {
    await setupGate();
    final first = Uint8List.fromList(gate.current()!.masterKey);
    gate.lock();

    await gate.unlock(fixturePassphrase);
    expect(gate.current()!.keyring.backupId, fixtureBackupId);
    expect(gate.current()!.masterKey, first);
  });

  test('unlock before setup fails closed without creating a keyring', () async {
    await expectLater(
      gate.unlock(fixturePassphrase),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.notInitialized,
        ),
      ),
    );
    expect(await gate.hasKeyring(), isFalse);
  });
}

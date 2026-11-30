import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/security/key_store.dart';
import 'package:lifeos/core/sync/wiring/secure_keyring_store.dart';

import '../security/_fake_crypto.dart';
import '_wiring_fakes.dart';

void main() {
  late MemorySecureStorageBackend storage;
  late Keyring keyring;

  setUp(() async {
    storage = MemorySecureStorageBackend();
    final material =
        await KeyStore(
          backend: FakeCryptoBackend(),
          probe: const FakeMemoryProbe(),
        ).setup(
          passphrase: fixturePassphrase,
          confirmation: fixturePassphrase,
          backupId: fixtureBackupId,
        );
    keyring = material.keyring;
  });

  test('round trips wrapped keyring without plaintext passphrase', () async {
    final store = SecureKeyringStore(backend: storage);
    await store.write(keyring);

    final loaded = await store.read();
    expect(loaded, isNotNull);
    expect(loaded!.backupId, fixtureBackupId);
    expect(loaded.activeKeyId, keyring.activeKeyId);
    expect(loaded.keyCheck, keyring.keyCheck);
    expect(
      storage.values[kKeyringStorageKey],
      isNot(contains(fixturePassphrase)),
    );
  });

  test('corrupt, unsupported and cleared keyrings read as absent', () async {
    final store = SecureKeyringStore(backend: storage);

    await storage.write(kKeyringStorageKey, '{not json');
    expect(await store.read(), isNull);

    await storage.write(
      kKeyringStorageKey,
      jsonEncode(<String, Object?>{
        'alg': 'AES-256-GCM',
        'envelopeVersion': 99,
      }),
    );
    expect(await store.read(), isNull);

    await store.write(keyring);
    await store.clear();
    expect(await store.read(), isNull);
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/security/key_derivation.dart';
import 'package:lifeos/core/sync/security/key_store.dart';
import 'package:lifeos/core/sync/security/kdf_profiles.dart';
import 'package:lifeos/core/sync/security/recovery_key.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_fake_crypto.dart';

const String passphrase = 'correct horse battery staple';
final DateTime t0 = DateTime.utc(2026, 11, 29, 9, 0, 0);

Future<void> expectCode(Future<Object> Function() action, String code) async {
  try {
    await action();
    fail('expected SyncException($code)');
  } on SyncException catch (error) {
    expect(error.code, code);
  }
}

class AllocationFailureBackend extends FakeCryptoBackend {
  @override
  Future<List<int>> argon2id({
    required List<int> password,
    required KdfParams params,
  }) async {
    throw const CryptoAllocationException();
  }
}

void main() {
  late FakeCryptoBackend backend;
  late KeyStore store;

  setUp(() {
    backend = FakeCryptoBackend();
    store = KeyStore(backend: backend, probe: const FakeMemoryProbe());
  });

  Future<KeyMaterial> setupMaterial() =>
      store.setup(passphrase: passphrase, confirmation: passphrase, now: t0);

  test('setup writes pinned metadata and no plaintext secrets', () async {
    final material = await setupMaterial();
    final map = material.keyring.toMap();
    expect(map['alg'], 'AES-256-GCM');
    expect(map['envelopeVersion'], 1);
    expect(map['kdf'], 'argon2id');
    expect(map['kdfProfileId'], KdfProfile.defaultProfile.id);
    expect(map['kdfParamsPinned'], true);
    expect(map['keyId'], 'k1');
    expect((map['keyring'] as Map).keys, containsAll(<String>['k1', 'k1r']));

    final serialized = jsonEncode(map);
    expect(serialized, isNot(contains(passphrase)));
    expect(serialized, isNot(contains(material.recoveryKey.display)));
    expect(
      serialized,
      isNot(
        contains(material.masterKey.map((b) => b.toRadixString(16)).join()),
      ),
    );
    expect(material.toString(), isNot(contains(passphrase)));
    expect(material.toString(), contains('redacted'));
    expect(backend.argonCalls.single.m, KdfProfile.defaultProfile.m);
  });

  test(
    'serialized keyring round-trips and unlocks by passphrase and RK',
    () async {
      final material = await setupMaterial();
      final reparsed = Keyring.fromMap(material.keyring.toMap());
      expect(
        await store.unwrapWithPassphrase(
          keyring: reparsed,
          passphrase: passphrase,
        ),
        material.masterKey,
      );
      expect(
        await store.unwrapWithRecoveryKey(
          keyring: reparsed,
          recoveryKey: material.recoveryKey.bytes,
        ),
        material.masterKey,
      );
    },
  );

  test('wrong passphrase fails closed at the wrap check', () async {
    final material = await setupMaterial();
    final before = backend.argonCalls.length;
    await expectCode(
      () => store.unwrapWithPassphrase(
        keyring: material.keyring,
        passphrase: 'not the right passphrase',
      ),
      SyncErrorCodes.wrongPassphrase,
    );
    expect(backend.argonCalls.length, greaterThan(before));
  });

  test('corrupted wrap is not reported as a wrong passphrase', () async {
    final material = await setupMaterial();
    final map = material.keyring.toMap();
    final keyring = Map<String, Object?>.from(map['keyring'] as Map);
    final entry = Map<String, Object?>.from(keyring['k1'] as Map);
    entry['tagB64'] = base64.encode(Uint8List(16));
    keyring['k1'] = entry;
    map['keyring'] = keyring;
    final reparsed = Keyring.fromMap(map);
    await expectCode(
      () =>
          store.unwrapWithPassphrase(keyring: reparsed, passphrase: passphrase),
      SyncErrorCodes.encryptionKeyInvalid,
    );
  });

  test('wrong recovery key fails closed', () async {
    final material = await setupMaterial();
    final wrong = await RecoveryKey.generate(backend: backend);
    await expectCode(
      () => store.unwrapWithRecoveryKey(
        keyring: material.keyring,
        recoveryKey: wrong.bytes,
      ),
      SyncErrorCodes.recoveryKeyInvalid,
    );
  });

  test(
    'KDF memory probe failure aborts setup without lowering parameters',
    () async {
      final denied = KeyStore(
        backend: backend,
        probe: const FakeMemoryProbe(false),
      );
      await expectCode(
        () => denied.setup(passphrase: passphrase, confirmation: passphrase),
        SyncErrorCodes.kdfMemoryUnavailable,
      );
      expect(backend.argonCalls, isEmpty);
    },
  );

  test('backend allocation failure maps to kdf_memory_unavailable', () async {
    final failing = KeyStore(
      backend: AllocationFailureBackend(),
      probe: const FakeMemoryProbe(),
    );
    await expectCode(
      () => failing.setup(passphrase: passphrase, confirmation: passphrase),
      SyncErrorCodes.kdfMemoryUnavailable,
    );
  });

  test('profile id, params and pinning must agree on restore', () async {
    final material = await setupMaterial();
    final base = material.keyring.toMap();

    final drifted = Map<String, Object?>.from(base)
      ..['kdfParams'] = <String, Object?>{
        'm': KdfProfile.lowRam.m,
        't': KdfProfile.lowRam.t,
        'p': KdfProfile.lowRam.p,
        'saltB64': base64.encode(material.keyring.kdfParams.salt),
      };
    await expectCode(
      () async => Keyring.fromMap(drifted),
      SyncErrorCodes.kdfProfileMismatch,
    );

    final unknownId = Map<String, Object?>.from(base)
      ..['kdfProfileId'] = 'argon2id-8m-t1-p1';
    await expectCode(
      () async => Keyring.fromMap(unknownId),
      SyncErrorCodes.kdfProfileMismatch,
    );

    final unpinned = Map<String, Object?>.from(base)
      ..['kdfParamsPinned'] = false;
    await expectCode(
      () async => Keyring.fromMap(unpinned),
      SyncErrorCodes.kdfProfileMismatch,
    );
  });

  test('legacy manifest uses its exact params and stays readable', () async {
    final material = await setupMaterial();
    final legacy = Map<String, Object?>.from(material.keyring.toMap())
      ..remove('kdfProfileId')
      ..remove('kdfParamsPinned')
      ..['kdf'] = 'argon2id-legacy';
    // Entry metadata is kept verbatim: its exact kdfParams are authoritative
    // even if a legacy label from an older writer is still present.
    final reparsed = Keyring.fromMap(legacy);
    expect(reparsed.kdfParamsPinned, isNull);
    expect(reparsed.kdfProfileId, isNull);
    expect(reparsed.kdfParams, material.keyring.kdfParams);
    expect(
      await store.unwrapWithPassphrase(
        keyring: reparsed,
        passphrase: passphrase,
      ),
      material.masterKey,
    );
  });

  test('passphrase change keeps MK, RK path and old ciphertext key', () async {
    final material = await setupMaterial();
    const newPassphrase = 'a completely different passphrase';
    final rotated = await store.changePassphrase(
      keyring: material.keyring,
      oldPassphrase: passphrase,
      newPassphrase: newPassphrase,
      confirmation: newPassphrase,
      newProfile: KdfProfile.lowRam,
      now: t0.add(const Duration(minutes: 1)),
    );
    expect(rotated.masterKey, material.masterKey);
    expect(rotated.keyring.keyCheck, material.keyring.keyCheck);
    expect(rotated.keyring.activeEntry.kdfProfileId, KdfProfile.lowRam.id);
    expect(rotated.keyring.activeEntry.kdfParams.m, KdfProfile.lowRam.m);

    final reparsed = Keyring.fromMap(rotated.keyring.toMap());
    expect(
      await store.unwrapWithPassphrase(
        keyring: reparsed,
        passphrase: newPassphrase,
      ),
      rotated.masterKey,
    );
    expect(
      await store.unwrapWithRecoveryKey(
        keyring: reparsed,
        recoveryKey: material.recoveryKey.bytes,
      ),
      material.masterKey,
    );
    await expectCode(
      () =>
          store.unwrapWithPassphrase(keyring: reparsed, passphrase: passphrase),
      SyncErrorCodes.wrongPassphrase,
    );
  });

  test(
    'MK rotation writes and verifies both wraps before activation',
    () async {
      final material = await setupMaterial();
      final rotated = await store.rotateMasterKey(
        keyring: material.keyring,
        passphrase: passphrase,
        recoveryKey: material.recoveryKey.bytes,
        profile: KdfProfile.defaultProfile,
        now: t0.add(const Duration(minutes: 2)),
      );
      expect(rotated.masterKey, isNot(material.masterKey));
      expect(rotated.keyring.activeKeyId, 'k2');
      expect(
        rotated.keyring.entries.keys,
        containsAll(<String>['k1', 'k1r', 'k2', 'k2r']),
      );

      final reparsed = Keyring.fromMap(rotated.keyring.toMap());
      expect(
        await store.unwrapWithPassphrase(
          keyring: reparsed,
          passphrase: passphrase,
        ),
        rotated.masterKey,
      );
      expect(
        await store.unwrapWithRecoveryKey(
          keyring: reparsed,
          recoveryKey: material.recoveryKey.bytes,
        ),
        rotated.masterKey,
      );
    },
  );

  test('RK re-issue revokes the old wrap and verifies the new one', () async {
    final material = await setupMaterial();
    final newRk = backend.secureBytes(32);
    final next = await store.reissueRecoveryKey(
      keyring: material.keyring,
      masterKey: material.masterKey,
      newRecoveryKey: newRk,
      now: t0.add(const Duration(minutes: 3)),
    );
    expect(next.entries['k1r']!.isRevoked, isTrue);
    expect(
      await store.unwrapWithRecoveryKey(keyring: next, recoveryKey: newRk),
      material.masterKey,
    );
    await expectCode(
      () => store.unwrapWithRecoveryKey(
        keyring: next,
        recoveryKey: material.recoveryKey.bytes,
      ),
      SyncErrorCodes.recoveryKeyInvalid,
    );
  });

  test('security sources contain no logs, network, Hive or ambient config', () {
    final dir = Directory('lib/core/sync/security');
    expect(dir.existsSync(), isTrue);
    final files = dir
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);
    const forbidden = <String>[
      'print(',
      'debugPrint(',
      'developer.log',
      'dart:io',
      'package:http/http.dart',
      'package:hive/hive.dart',
      'shared_preferences',
      'String.fromEnvironment',
    ];
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final token in forbidden) {
        expect(
          source.contains(token),
          isFalse,
          reason: '${file.path} must not contain "$token"',
        );
      }
    }
  });
}

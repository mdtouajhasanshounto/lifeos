import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/security/encryption_service.dart';
import 'package:lifeos/core/sync/security/file_envelope.dart';
import 'package:lifeos/core/sync/security/key_store.dart';
import 'package:lifeos/core/sync/security/kdf_profiles.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_fake_crypto.dart';

const String passphrase = 'correct horse battery staple';
const String path = 'notes/n1.json';
const int formatVersion = 1;
final DateTime t0 = DateTime.utc(2026, 11, 29, 10, 0, 0);

Future<void> expectCode(Future<Object> Function() action, String code) async {
  try {
    await action();
    fail('expected SyncException($code)');
  } on SyncException catch (error) {
    expect(error.code, code);
  }
}

void main() {
  late FakeCryptoBackend backend;
  late KeyStore store;
  late EncryptionService service;
  late KeyMaterial material;
  final plaintext = utf8.encode('{"id":"n1","text":"private note"}');

  setUp(() async {
    backend = FakeCryptoBackend();
    store = KeyStore(backend: backend, probe: const FakeMemoryProbe());
    service = EncryptionService(backend: backend);
    material = await store.setup(
      passphrase: passphrase,
      confirmation: passphrase,
      now: t0,
    );
  });

  Future<Uint8List> encrypt([List<int>? bytes]) => service.encryptFile(
    plaintext: bytes ?? plaintext,
    keyring: material.keyring,
    masterKey: material.masterKey,
    canonicalPath: path,
    formatVersion: formatVersion,
  );

  test('encrypt/decrypt round-trip returns the original bytes', () async {
    final bytes = await encrypt();
    expect(FileEnvelopeCodec.parse(bytes).keyId, 'k1');
    expect(
      await service.decryptFile(
        bytes: bytes,
        keyring: material.keyring,
        masterKey: material.masterKey,
        canonicalPath: path,
        formatVersion: formatVersion,
      ),
      plaintext,
    );
  });

  test('re-encrypting identical bytes uses a fresh salt and nonce', () async {
    backend.hkdfCalls.clear();
    final first = await encrypt();
    final second = await encrypt();
    final a = FileEnvelopeCodec.parse(first);
    final b = FileEnvelopeCodec.parse(second);
    expect(a.fileSalt, isNot(b.fileSalt));
    expect(a.nonce, isNot(b.nonce));
    expect(first, isNot(second));
    expect(backend.hkdfCalls.length, 2);
  });

  test(
    'path, version, ciphertext and key substitution all fail closed',
    () async {
      final bytes = await encrypt();
      final tampered = Uint8List.fromList(bytes)..[60] ^= 0x01;
      final futures = <Future<List<int>>>[
        service.decryptFile(
          bytes: bytes,
          keyring: material.keyring,
          masterKey: material.masterKey,
          canonicalPath: 'tasks/n1.json',
          formatVersion: formatVersion,
        ),
        service.decryptFile(
          bytes: bytes,
          keyring: material.keyring,
          masterKey: material.masterKey,
          canonicalPath: path,
          formatVersion: formatVersion + 1,
        ),
        service.decryptFile(
          bytes: tampered,
          keyring: material.keyring,
          masterKey: material.masterKey,
          canonicalPath: path,
          formatVersion: formatVersion,
        ),
        service.decryptFile(
          bytes: bytes,
          keyring: material.keyring,
          masterKey: Uint8List.fromList(material.masterKey)..[0] ^= 0xff,
          canonicalPath: path,
          formatVersion: formatVersion,
        ),
      ];
      for (final future in futures) {
        await expectCode(() => future, SyncErrorCodes.integrityFailed);
      }
    },
  );

  test(
    'old shards stay readable after rotation via masterKeysByKeyId',
    () async {
      final oldBytes = await encrypt();
      final rotated = await store.rotateMasterKey(
        keyring: material.keyring,
        passphrase: passphrase,
        recoveryKey: material.recoveryKey.bytes,
        profile: KdfProfile.defaultProfile,
        now: t0.add(const Duration(minutes: 2)),
      );
      final reparsed = Keyring.fromMap(rotated.keyring.toMap());
      final newBytes = await service.encryptFile(
        plaintext: plaintext,
        keyring: reparsed,
        masterKey: rotated.masterKey,
        canonicalPath: path,
        formatVersion: formatVersion,
      );
      expect(FileEnvelopeCodec.parse(newBytes).keyId, 'k2');

      expect(
        await service.decryptFile(
          bytes: oldBytes,
          keyring: reparsed,
          masterKey: rotated.masterKey,
          masterKeysByKeyId: <String, List<int>>{'k1': material.masterKey},
          canonicalPath: path,
          formatVersion: formatVersion,
        ),
        plaintext,
      );
      expect(
        await service.decryptFile(
          bytes: newBytes,
          keyring: reparsed,
          masterKey: rotated.masterKey,
          canonicalPath: path,
          formatVersion: formatVersion,
        ),
        plaintext,
      );
      await expectCode(
        () => service.decryptFile(
          bytes: newBytes,
          keyring: reparsed,
          masterKey: material.masterKey,
          canonicalPath: path,
          formatVersion: formatVersion,
        ),
        SyncErrorCodes.integrityFailed,
      );
    },
  );

  test(
    'reencryptFile moves one shard to the new key without plaintext loss',
    () async {
      final oldBytes = await encrypt();
      final rotated = await store.rotateMasterKey(
        keyring: material.keyring,
        passphrase: passphrase,
        recoveryKey: material.recoveryKey.bytes,
        profile: KdfProfile.defaultProfile,
        now: t0.add(const Duration(minutes: 2)),
      );
      final reparsed = Keyring.fromMap(rotated.keyring.toMap());
      final reencrypted = await service.reencryptFile(
        bytes: oldBytes,
        keyring: reparsed,
        oldMasterKey: material.masterKey,
        newMasterKey: rotated.masterKey,
        canonicalPath: path,
        formatVersion: formatVersion,
      );
      expect(FileEnvelopeCodec.parse(reencrypted).keyId, 'k2');
      expect(
        await service.decryptFile(
          bytes: reencrypted,
          keyring: reparsed,
          masterKey: rotated.masterKey,
          canonicalPath: path,
          formatVersion: formatVersion,
        ),
        plaintext,
      );
    },
  );

  test('writing with a revoked keyId is rejected', () async {
    final rotated = await store.rotateMasterKey(
      keyring: material.keyring,
      passphrase: passphrase,
      recoveryKey: material.recoveryKey.bytes,
      profile: KdfProfile.defaultProfile,
      now: t0.add(const Duration(minutes: 2)),
    );
    final map = rotated.keyring.toMap();
    final entries = Map<String, Object?>.from(map['keyring'] as Map);
    entries['k1'] = Map<String, Object?>.from(entries['k1'] as Map)
      ..['revokedAt'] = DateTime.utc(2030).toIso8601String();
    map['keyring'] = entries;
    final withRevoked = Keyring.fromMap(map);
    expect(withRevoked.activeKeyId, 'k2');
    await expectCode(
      () => service.encryptFile(
        plaintext: plaintext,
        keyring: withRevoked,
        masterKey: rotated.masterKey,
        canonicalPath: path,
        formatVersion: formatVersion,
        keyId: 'k1',
      ),
      SyncErrorCodes.wrongBackupKey,
    );
  });

  test('invalid master key length is rejected before encryption', () async {
    await expectCode(
      () => service.encryptFile(
        plaintext: plaintext,
        keyring: material.keyring,
        masterKey: Uint8List(31),
        canonicalPath: path,
        formatVersion: formatVersion,
      ),
      SyncErrorCodes.encryptionKeyInvalid,
    );
  });
}

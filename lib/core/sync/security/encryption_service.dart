/// Phase 7 — file-level encryption service (no I/O, no transport).
///
/// Callers pass bytes already produced by Phase 5 and receive encrypted bytes
/// ready for a future transport. The service never reads Hive, writes files,
/// uploads, or decides when to apply a restore.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../sync_status.dart';
import 'file_envelope.dart';
import 'key_derivation.dart';
import 'key_store.dart';

class EncryptionService {
  EncryptionService({required this.backend})
    : codec = FileEnvelopeCodec(backend);

  final CryptoBackend backend;
  final FileEnvelopeCodec codec;

  /// Encrypts one canonical payload. A fresh 32-byte salt and 12-byte nonce
  /// are generated for every call, including re-encryption of the same bytes.
  Future<Uint8List> encryptFile({
    required List<int> plaintext,
    required Keyring keyring,
    required List<int> masterKey,
    required String canonicalPath,
    required int formatVersion,
    String? keyId,
  }) async {
    final selectedId = keyId ?? keyring.activeKeyId;
    _checkKeyId(keyring, selectedId);
    _checkMasterKey(masterKey);
    final salt = backend.secureBytes(FileEnvelopeFormat.saltLength);
    final nonce = backend.secureBytes(FileEnvelopeFormat.nonceLength);
    final subkey = await deriveFileKey(
      masterKey: masterKey,
      fileSalt: salt,
      canonicalPath: canonicalPath,
      formatVersion: formatVersion,
    );
    try {
      return await codec.encode(
        keyId: selectedId,
        fileSalt: salt,
        nonce: nonce,
        canonicalPath: canonicalPath,
        formatVersion: formatVersion,
        subkey: subkey,
        plaintext: plaintext,
      );
    } finally {
      tryZeroize(subkey);
    }
  }

  /// Verifies the whole envelope before returning plaintext. [masterKeysByKeyId]
  /// lets a rotation reader use an older MK for old shards; without it the
  /// single supplied [masterKey] is used.
  Future<List<int>> decryptFile({
    required Uint8List bytes,
    required Keyring keyring,
    required List<int> masterKey,
    required String canonicalPath,
    required int formatVersion,
    Map<String, List<int>>? masterKeysByKeyId,
  }) async {
    final header = FileEnvelopeCodec.parse(bytes);
    _checkKeyId(keyring, header.keyId, allowRevokedForRead: true);
    final chosen = masterKeysByKeyId?[header.keyId] ?? masterKey;
    _checkMasterKey(chosen);
    final subkey = await deriveFileKey(
      masterKey: chosen,
      fileSalt: header.fileSalt,
      canonicalPath: canonicalPath,
      formatVersion: formatVersion,
    );
    try {
      return await codec.decode(
        bytes: bytes,
        canonicalPath: canonicalPath,
        formatVersion: formatVersion,
        subkey: subkey,
      );
    } finally {
      tryZeroize(subkey);
    }
  }

  /// Moves one shard from an old keyId to the active one. Decryption must
  /// succeed completely before any new ciphertext is produced.
  Future<Uint8List> reencryptFile({
    required Uint8List bytes,
    required Keyring keyring,
    required List<int> oldMasterKey,
    required List<int> newMasterKey,
    required String canonicalPath,
    required int formatVersion,
  }) async {
    final plaintext = await decryptFile(
      bytes: bytes,
      keyring: keyring,
      masterKey: oldMasterKey,
      canonicalPath: canonicalPath,
      formatVersion: formatVersion,
    );
    try {
      return await encryptFile(
        plaintext: plaintext,
        keyring: keyring,
        masterKey: newMasterKey,
        canonicalPath: canonicalPath,
        formatVersion: formatVersion,
      );
    } finally {
      tryZeroize(plaintext);
    }
  }

  /// HKDF-SHA256(ikm=MK, salt=fileSalt, info=lifeos-file-v1|path|version).
  /// The same domain separator is used by [encryptFile] and [decryptFile].
  Future<List<int>> deriveFileKey({
    required List<int> masterKey,
    required List<int> fileSalt,
    required String canonicalPath,
    required int formatVersion,
  }) {
    final pathBytes = utf8.encode(canonicalPath);
    final versionBytes = Uint8List(4);
    versionBytes.buffer.asByteData().setUint32(0, formatVersion, Endian.little);
    final pathLength = Uint8List(4);
    pathLength.buffer.asByteData().setUint32(
      0,
      pathBytes.length,
      Endian.little,
    );
    final info = <int>[
      ...utf8.encode('lifeos-file-v1|'),
      ...pathLength,
      ...pathBytes,
      ...versionBytes,
    ];
    return backend.hkdfSha256(
      ikm: masterKey,
      salt: fileSalt,
      info: info,
      outputLength: 32,
    );
  }

  static void _checkMasterKey(List<int> key) {
    if (key.length != 32) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Master key must be 32 bytes.',
      );
    }
  }

  static void _checkKeyId(
    Keyring keyring,
    String keyId, {
    bool allowRevokedForRead = false,
  }) {
    final entry = keyring.entries[keyId];
    if (entry == null) {
      throw const SyncException(
        SyncErrorCodes.wrongBackupKey,
        'File keyId is not present in this keyring.',
      );
    }
    if (!allowRevokedForRead && entry.isRevoked) {
      throw const SyncException(
        SyncErrorCodes.wrongBackupKey,
        'File keyId has been revoked for writes.',
      );
    }
  }
}

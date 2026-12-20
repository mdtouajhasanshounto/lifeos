/// Phase 7 — MK/KEK/RK keyring, wrapping, rotation and fail-closed unwrapping.
///
/// Only public wrapped blobs, salts and 8-byte checks are ever serialized.
/// Passphrases, KEKs and raw Recovery Keys stay in transient memory and are
/// best-effort zeroized after use.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../serialization/canonical_json.dart';
import '../sync_status.dart';
import 'key_derivation.dart';
import 'kdf_profiles.dart';
import 'recovery_key.dart';

abstract final class WrappedBy {
  static const String passphrase = 'passphrase';
  static const String recoveryKey = 'recovery-key';

  static const Set<String> all = {passphrase, recoveryKey};
}

/// One public keyring entry. `kdfParams`/`kdfProfileId` are snapshotted per
/// entry so a passphrase change or profile pin update cannot invalidate an
/// already-wrapped Recovery Key path.
class KeyringEntry {
  const KeyringEntry({
    required this.keyId,
    required this.wrappedBy,
    required this.nonce,
    required this.wrappedKey,
    required this.tag,
    required this.wrapCheck,
    required this.kdfProfileId,
    required this.kdfParams,
    required this.createdAt,
    this.revokedAt,
  }) : assert(
         wrappedBy == WrappedBy.passphrase ||
             wrappedBy == WrappedBy.recoveryKey,
       );

  static const String wrap = 'aes-256-gcm';

  final String keyId;
  final String wrappedBy;
  final Uint8List nonce;
  final Uint8List wrappedKey;
  final Uint8List tag;
  final Uint8List wrapCheck;
  final String? kdfProfileId;
  final KdfParams kdfParams;
  final DateTime createdAt;
  final DateTime? revokedAt;

  bool get isRevoked => revokedAt != null;

  Map<String, Object?> toMap() => <String, Object?>{
    'wrap': wrap,
    'wrappedBy': wrappedBy,
    'keyId': keyId,
    'nonceB64': base64.encode(nonce),
    'wrappedKeyB64': base64.encode(wrappedKey),
    'tagB64': base64.encode(tag),
    'checkB64': base64.encode(wrapCheck),
    if (kdfProfileId != null) 'kdfProfileId': kdfProfileId,
    'kdfParams': kdfParams.toMap(),
    'createdAt': createdAt.toUtc().toIso8601String(),
    if (revokedAt != null) 'revokedAt': revokedAt!.toUtc().toIso8601String(),
  };

  /// Fail-closed parser: malformed entries are never partially accepted.
  factory KeyringEntry.fromMap(Object? raw) {
    if (raw is! Map) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Keyring entry is malformed.',
      );
    }
    if (raw['wrap'] != wrap) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Unsupported key wrap algorithm.',
      );
    }
    final wrappedBy = raw['wrappedBy'];
    if (wrappedBy is! String || !WrappedBy.all.contains(wrappedBy)) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Unsupported wrappedBy value.',
      );
    }
    final keyId = raw['keyId'];
    if (keyId is! String ||
        keyId.isEmpty ||
        keyId.length > 32 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(keyId)) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Invalid keyId.',
      );
    }
    final nonce = _decodeBytes(raw['nonceB64'], 12, 'nonceB64');
    final wrappedKey = _decodeBytes(raw['wrappedKeyB64'], 32, 'wrappedKeyB64');
    final tag = _decodeBytes(raw['tagB64'], 16, 'tagB64');
    final wrapCheck = _decodeBytes(raw['checkB64'], 8, 'checkB64');
    final profileId = raw['kdfProfileId'];
    if (profileId != null && profileId is! String) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'kdfProfileId is not a string.',
      );
    }
    final params = KdfParams.fromMap(raw['kdfParams']);
    final createdAt = DateTime.tryParse(raw['createdAt'] as String? ?? '');
    if (createdAt == null) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Keyring entry has no valid createdAt.',
      );
    }
    DateTime? revokedAt;
    final rawRevoked = raw['revokedAt'];
    if (rawRevoked != null) {
      if (rawRevoked is! String) {
        throw const SyncException(
          SyncErrorCodes.encryptionKeyInvalid,
          'revokedAt is not a string.',
        );
      }
      revokedAt = DateTime.tryParse(rawRevoked);
      if (revokedAt == null) {
        throw const SyncException(
          SyncErrorCodes.encryptionKeyInvalid,
          'revokedAt is not a valid timestamp.',
        );
      }
    }
    return KeyringEntry(
      keyId: keyId,
      wrappedBy: wrappedBy,
      nonce: nonce,
      wrappedKey: wrappedKey,
      tag: tag,
      wrapCheck: wrapCheck,
      kdfProfileId: profileId as String?,
      kdfParams: params,
      createdAt: createdAt.toUtc(),
      revokedAt: revokedAt?.toUtc(),
    );
  }

  static Uint8List _decodeBytes(Object? raw, int length, String field) {
    if (raw is! String) {
      throw SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        '$field is missing.',
      );
    }
    Uint8List bytes;
    try {
      bytes = Uint8List.fromList(base64.decode(raw));
    } on FormatException {
      throw SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        '$field is not valid base64.',
      );
    }
    if (bytes.length != length) {
      throw SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        '$field must be $length bytes.',
      );
    }
    return bytes;
  }

  @override
  String toString() =>
      'KeyringEntry($keyId, ${wrappedBy == WrappedBy.passphrase ? 'passphrase' : 'recovery-key'}, [redacted])';
}

/// The `manifest.encryption` public metadata. No plaintext secret lives here.
class Keyring {
  const Keyring({
    required this.alg,
    required this.envelopeVersion,
    required this.backupId,
    required this.kdfAlgorithm,
    required this.kdfProfileId,
    required this.kdfParams,
    required this.kdfParamsPinned,
    required this.activeKeyId,
    required this.keyCheck,
    required this.entries,
  });

  static const int currentEnvelopeVersion = 1;
  static const String currentAlg = 'AES-256-GCM';

  final String alg;
  final int envelopeVersion;

  /// Public chain identifier. A wrapped key from another chain fails the
  /// keyCheck even when the passphrase is correct.
  final String backupId;
  final String kdfAlgorithm;
  final String? kdfProfileId;
  final KdfParams kdfParams;
  final bool? kdfParamsPinned;
  final String activeKeyId;
  final Uint8List keyCheck;
  final Map<String, KeyringEntry> entries;

  Map<String, Object?> toMap() => <String, Object?>{
    'alg': alg,
    'envelopeVersion': envelopeVersion,
    'backupId': backupId,
    'kdf': kdfAlgorithm,
    if (kdfProfileId != null) 'kdfProfileId': kdfProfileId,
    'kdfParams': kdfParams.toMap(),
    if (kdfParamsPinned != null) 'kdfParamsPinned': kdfParamsPinned,
    'keyId': activeKeyId,
    'keyring': <String, Object?>{
      for (final entry in _sortedEntries()) entry.key: entry.value.toMap(),
    },
    'keyCheck': base64.encode(keyCheck),
  };

  /// Validates the whole manifest section before any key material is used.
  factory Keyring.fromMap(Object? raw) {
    if (raw is! Map) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'manifest.encryption is malformed.',
      );
    }
    if (raw['alg'] != currentAlg ||
        (raw['envelopeVersion'] as num?)?.toInt() != currentEnvelopeVersion) {
      throw const SyncException(
        SyncErrorCodes.unsupportedEnvelope,
        'Unsupported encryption algorithm or envelope version.',
      );
    }
    final kdf = raw['kdf'];
    if (kdf != KdfAlgorithmIds.argon2id && kdf != KdfAlgorithmIds.legacy) {
      throw const SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'Unsupported KDF algorithm.',
      );
    }
    final backupId = raw['backupId'];
    if (backupId is! String || backupId.length < 8 || backupId.length > 64) {
      throw const SyncException(
        SyncErrorCodes.wrongBackupKey,
        'manifest.encryption.backupId is missing or malformed.',
      );
    }
    final profileId = raw['kdfProfileId'];
    if (profileId != null && profileId is! String) {
      throw const SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'kdfProfileId is not a string.',
      );
    }
    final pinned = raw['kdfParamsPinned'];
    if (pinned != null && pinned is! bool) {
      throw const SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'kdfParamsPinned is not a boolean.',
      );
    }
    final params = KdfParams.fromMap(raw['kdfParams']);
    // Validate pinning consistency up front; restore uses the same resolver.
    resolveKdfProfile(
      profileId: profileId as String?,
      params: params,
      pinned: pinned as bool?,
    );

    final activeKeyId = raw['keyId'];
    if (activeKeyId is! String || activeKeyId.isEmpty) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'manifest.encryption.keyId is missing.',
      );
    }
    if (activeKeyId.length > 32 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(activeKeyId)) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'manifest.encryption.keyId is invalid.',
      );
    }
    final rawCheck = raw['keyCheck'];
    if (rawCheck is! String) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'keyCheck is missing.',
      );
    }
    Uint8List keyCheck;
    try {
      keyCheck = Uint8List.fromList(base64.decode(rawCheck));
    } on FormatException {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'keyCheck is not valid base64.',
      );
    }
    if (keyCheck.length != 8) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'keyCheck must be 8 bytes.',
      );
    }
    final rawEntries = raw['keyring'];
    if (rawEntries is! Map || rawEntries.isEmpty) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'keyring is empty or malformed.',
      );
    }
    final entries = <String, KeyringEntry>{};
    for (final entry in rawEntries.entries) {
      final key = entry.key.toString();
      final parsed = KeyringEntry.fromMap(entry.value);
      if (key != parsed.keyId) {
        throw const SyncException(
          SyncErrorCodes.encryptionKeyInvalid,
          'keyring map key does not match entry keyId.',
        );
      }
      entries[key] = parsed;
    }
    final active = entries[activeKeyId];
    if (active == null || active.isRevoked) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Active keyId is missing or revoked.',
      );
    }
    return Keyring(
      alg: currentAlg,
      envelopeVersion: currentEnvelopeVersion,
      backupId: backupId,
      kdfAlgorithm: kdf as String,
      kdfProfileId: profileId,
      kdfParams: params,
      kdfParamsPinned: pinned,
      activeKeyId: activeKeyId,
      keyCheck: keyCheck,
      entries: Map<String, KeyringEntry>.unmodifiable(entries),
    );
  }

  List<MapEntry<String, KeyringEntry>> _sortedEntries() {
    final list = entries.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return list;
  }

  KeyringEntry get activeEntry => entries[activeKeyId]!;

  @override
  String toString() =>
      'Keyring(backupId: $backupId, active: $activeKeyId, ${entries.length} entries, [redacted])';
}

/// Result of setup/rotation. [masterKey] and [recoveryKey] are secrets.
class KeyMaterial {
  const KeyMaterial({
    required this.keyring,
    required this.masterKey,
    required this.recoveryKey,
  });

  final Keyring keyring;
  final List<int> masterKey;
  final RecoveryKey recoveryKey;

  @override
  String toString() => 'KeyMaterial([redacted], active=${keyring.activeKeyId})';
}

class RotationResult {
  const RotationResult(this.keyring, this.masterKey);

  final Keyring keyring;
  final List<int> masterKey;

  @override
  String toString() =>
      'RotationResult([redacted], active=${keyring.activeKeyId})';
}

/// Key lifecycle operations. All failures throw typed [SyncException] codes.
class KeyStore {
  const KeyStore({
    required this.backend,
    this.probe = const DartKdfMemoryProbe(),
  });

  final CryptoBackend backend;
  final KdfMemoryProbe probe;

  /// First-time setup. Passphrase is user-created, confirmed, never stored.
  Future<KeyMaterial> setup({
    required String passphrase,
    required String confirmation,
    KdfProfile profile = KdfProfile.defaultProfile,
    DateTime? now,
    List<int>? masterKey,
    String? backupId,
  }) async {
    PassphrasePolicy.validate(passphrase, confirmation: confirmation);
    if (backupId != null && (backupId.length < 8 || backupId.length > 64)) {
      throw const SyncException(
        SyncErrorCodes.wrongBackupKey,
        'backupId must be 8–64 characters.',
      );
    }
    final timestamp = (now ?? DateTime.now()).toUtc();
    final params = KdfParams(
      m: profile.m,
      t: profile.t,
      p: profile.p,
      salt: backend.secureBytes(32),
    );
    // Callers that already own a stable chain id (the write path does) may pin
    // it so manifest.backupId and manifest.encryption.backupId agree. Leaving
    // it null keeps the original generated-id behaviour.
    final chainId = backupId ?? _newBackupId();
    final mk = masterKey == null
        ? backend.secureBytes(32)
        : Uint8List.fromList(masterKey);
    if (mk.length != 32) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Master key must be 32 bytes.',
      );
    }
    final passBytes = Uint8List.fromList(utf8.encode(passphrase));
    try {
      final kek = await _deriveKek(password: passBytes, params: params);
      try {
        final passEntry = await _wrapKey(
          key: kek,
          keyId: 'k1',
          wrappedBy: WrappedBy.passphrase,
          backupId: chainId,
          kdfProfileId: profile.id,
          params: params,
          plaintext: mk,
          now: timestamp,
        );
        final recoveryKey = await RecoveryKey.generate(backend: backend);
        final recoveryEntry = await _wrapRecoveryKey(
          masterKey: mk,
          recoveryKey: recoveryKey.bytes,
          keyId: 'k1r',
          backupId: chainId,
          kdfProfileId: profile.id,
          params: params,
          now: timestamp,
        );
        final keyCheck = await keyCheckBytes(
          backend: backend,
          key: mk,
          label: 'lifeos-keycheck',
        );
        final keyring = Keyring(
          alg: Keyring.currentAlg,
          envelopeVersion: Keyring.currentEnvelopeVersion,
          backupId: chainId,
          kdfAlgorithm: KdfAlgorithmIds.argon2id,
          kdfProfileId: profile.id,
          kdfParams: params,
          kdfParamsPinned: true,
          activeKeyId: 'k1',
          keyCheck: keyCheck,
          entries: <String, KeyringEntry>{
            'k1': passEntry,
            'k1r': recoveryEntry,
          },
        );
        return KeyMaterial(
          keyring: keyring,
          masterKey: Uint8List.fromList(mk),
          recoveryKey: recoveryKey,
        );
      } finally {
        tryZeroize(kek);
      }
    } finally {
      tryZeroize(passBytes);
    }
  }

  /// Unwraps the MK with a passphrase. Wrong passphrase fails at the 8-byte
  /// wrapCheck before any GCM unwrap is attempted.
  Future<List<int>> unwrapWithPassphrase({
    required Keyring keyring,
    required String passphrase,
  }) async {
    final passBytes = Uint8List.fromList(utf8.encode(passphrase));
    try {
      var sawWrongPassphrase = false;
      for (final entry in _passphraseEntries(keyring)) {
        // New backups validate each entry's profile label against its own
        // exact params. Legacy backups rely solely on those exact params; a
        // stale label must not invalidate an otherwise readable old wrap.
        final pinned = keyring.kdfParamsPinned == true;
        final profile = resolveKdfProfile(
          profileId: pinned ? entry.kdfProfileId : null,
          params: entry.kdfParams,
          pinned: pinned ? true : null,
        );
        await _ensureMemory(profile.m);
        final kek = await _deriveKek(
          password: passBytes,
          params: entry.kdfParams,
        );
        try {
          final check = await keyCheckBytes(
            backend: backend,
            key: kek,
            label: 'lifeos-wrapcheck',
          );
          if (!bytesEqual(check, entry.wrapCheck)) {
            sawWrongPassphrase = true;
            continue;
          }
          final mk = await _unwrapEntry(
            keyring: keyring,
            entry: entry,
            kek: kek,
          );
          if (bytesEqual(
            await keyCheckBytes(
              backend: backend,
              key: mk,
              label: 'lifeos-keycheck',
            ),
            keyring.keyCheck,
          )) {
            return mk;
          }
        } on CryptoAuthenticationException {
          // A corrupt wrap is not a wrong passphrase: the wrapCheck matched.
          throw const SyncException(
            SyncErrorCodes.encryptionKeyInvalid,
            'Authenticated key wrap failed.',
          );
        } finally {
          tryZeroize(kek);
        }
      }
      if (sawWrongPassphrase) {
        throw const SyncException(
          SyncErrorCodes.wrongPassphrase,
          'Passphrase does not unlock this backup.',
        );
      }
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'No usable passphrase keyring entry.',
      );
    } finally {
      tryZeroize(passBytes);
    }
  }

  /// True when [masterKey] is the key this [keyring] wraps (keyCheck match).
  /// Used by the opt-in "remember unlock on this phone" path: the stored
  /// master key is verified against the keyring before it is ever used, so
  /// a stale/foreign stored key fails closed instead of corrupting a backup.
  Future<bool> verifyMasterKey({
    required Keyring keyring,
    required List<int> masterKey,
  }) async {
    if (masterKey.length != 32) return false;
    return bytesEqual(
      await keyCheckBytes(
        backend: backend,
        key: masterKey,
        label: 'lifeos-keycheck',
      ),
      keyring.keyCheck,
    );
  }

  /// Recovery Key path uses HKDF-SHA256, not the memory-hard passphrase KDF.
  Future<List<int>> unwrapWithRecoveryKey({
    required Keyring keyring,
    required List<int> recoveryKey,
  }) async {
    for (final entry in _recoveryEntries(keyring)) {
      final rkek = await _deriveRecoveryKek(
        recoveryKey: recoveryKey,
        salt: entry.kdfParams.salt,
      );
      try {
        final check = await keyCheckBytes(
          backend: backend,
          key: rkek,
          label: 'lifeos-wrapcheck',
        );
        if (!bytesEqual(check, entry.wrapCheck)) continue;
        final mk = await _unwrapEntry(
          keyring: keyring,
          entry: entry,
          kek: rkek,
        );
        if (bytesEqual(
          await keyCheckBytes(
            backend: backend,
            key: mk,
            label: 'lifeos-keycheck',
          ),
          keyring.keyCheck,
        )) {
          return mk;
        }
      } on CryptoAuthenticationException {
        throw const SyncException(
          SyncErrorCodes.encryptionKeyInvalid,
          'Authenticated recovery wrap failed.',
        );
      } finally {
        tryZeroize(rkek);
      }
    }
    throw const SyncException(
      SyncErrorCodes.recoveryKeyInvalid,
      'Recovery Key does not unlock this backup.',
    );
  }

  /// Passphrase change: MK and all file ciphertext stay valid; only the
  /// passphrase entry and the global pin change. RK entries are untouched.
  Future<RotationResult> changePassphrase({
    required Keyring keyring,
    required String oldPassphrase,
    required String newPassphrase,
    required String confirmation,
    required KdfProfile newProfile,
    DateTime? now,
  }) async {
    final masterKey = await unwrapWithPassphrase(
      keyring: keyring,
      passphrase: oldPassphrase,
    );
    PassphrasePolicy.validate(newPassphrase, confirmation: confirmation);
    final timestamp = (now ?? DateTime.now()).toUtc();
    final params = KdfParams(
      m: newProfile.m,
      t: newProfile.t,
      p: newProfile.p,
      salt: backend.secureBytes(32),
    );
    final passBytes = Uint8List.fromList(utf8.encode(newPassphrase));
    try {
      final kek = await _deriveKek(password: passBytes, params: params);
      try {
        final oldEntry = keyring.activeEntry;
        final entry = await _wrapKey(
          key: kek,
          keyId: oldEntry.keyId,
          wrappedBy: WrappedBy.passphrase,
          backupId: keyring.backupId,
          kdfProfileId: newProfile.id,
          params: params,
          plaintext: masterKey,
          now: timestamp,
        );
        final entries = Map<String, KeyringEntry>.from(keyring.entries)
          ..[entry.keyId] = entry;
        final next = Keyring(
          alg: keyring.alg,
          envelopeVersion: keyring.envelopeVersion,
          backupId: keyring.backupId,
          kdfAlgorithm: keyring.kdfAlgorithm,
          kdfProfileId: newProfile.id,
          kdfParams: params,
          kdfParamsPinned: true,
          activeKeyId: entry.keyId,
          keyCheck: keyring.keyCheck,
          entries: Map<String, KeyringEntry>.unmodifiable(entries),
        );
        final verification = await unwrapWithPassphrase(
          keyring: next,
          passphrase: newPassphrase,
        );
        if (!bytesEqual(verification, masterKey)) {
          throw const SyncException(
            SyncErrorCodes.encryptionKeyInvalid,
            'New passphrase wrap failed verification.',
          );
        }
        return RotationResult(next, masterKey);
      } finally {
        tryZeroize(kek);
      }
    } finally {
      tryZeroize(passBytes);
    }
  }

  /// MK rotation: both passphrase and RK wraps are written and verified
  /// before the new keyId becomes active. Old entries remain readable.
  Future<RotationResult> rotateMasterKey({
    required Keyring keyring,
    required String passphrase,
    required List<int> recoveryKey,
    required KdfProfile profile,
    String? newKeyId,
    DateTime? now,
  }) async {
    final oldMasterKey = await unwrapWithPassphrase(
      keyring: keyring,
      passphrase: passphrase,
    );
    // Also prove the RK path is alive before writing new wraps.
    final recovered = await unwrapWithRecoveryKey(
      keyring: keyring,
      recoveryKey: recoveryKey,
    );
    if (!bytesEqual(recovered, oldMasterKey)) {
      throw const SyncException(
        SyncErrorCodes.wrongBackupKey,
        'Passphrase and Recovery Key unlock different master keys.',
      );
    }
    final timestamp = (now ?? DateTime.now()).toUtc();
    final params = KdfParams(
      m: profile.m,
      t: profile.t,
      p: profile.p,
      salt: backend.secureBytes(32),
    );
    final newMasterKey = backend.secureBytes(32);
    final keyId = newKeyId ?? _nextKeyId(keyring.entries.keys);
    final passBytes = Uint8List.fromList(utf8.encode(passphrase));
    try {
      final kek = await _deriveKek(password: passBytes, params: params);
      try {
        final passEntry = await _wrapKey(
          key: kek,
          keyId: keyId,
          wrappedBy: WrappedBy.passphrase,
          backupId: keyring.backupId,
          kdfProfileId: profile.id,
          params: params,
          plaintext: newMasterKey,
          now: timestamp,
        );
        final rkEntry = await _wrapRecoveryKey(
          masterKey: newMasterKey,
          recoveryKey: recoveryKey,
          keyId: '${keyId}r',
          backupId: keyring.backupId,
          kdfProfileId: profile.id,
          params: params,
          now: timestamp,
        );
        final entries = Map<String, KeyringEntry>.from(keyring.entries)
          ..[passEntry.keyId] = passEntry
          ..[rkEntry.keyId] = rkEntry;
        final keyCheck = await keyCheckBytes(
          backend: backend,
          key: newMasterKey,
          label: 'lifeos-keycheck',
        );
        final next = Keyring(
          alg: keyring.alg,
          envelopeVersion: keyring.envelopeVersion,
          backupId: keyring.backupId,
          kdfAlgorithm: keyring.kdfAlgorithm,
          kdfProfileId: profile.id,
          kdfParams: params,
          kdfParamsPinned: true,
          activeKeyId: keyId,
          keyCheck: keyCheck,
          entries: Map<String, KeyringEntry>.unmodifiable(entries),
        );
        if (!bytesEqual(
              await unwrapWithPassphrase(keyring: next, passphrase: passphrase),
              newMasterKey,
            ) ||
            !bytesEqual(
              await unwrapWithRecoveryKey(
                keyring: next,
                recoveryKey: recoveryKey,
              ),
              newMasterKey,
            )) {
          throw const SyncException(
            SyncErrorCodes.encryptionKeyInvalid,
            'Rotated wraps failed verification.',
          );
        }
        return RotationResult(next, newMasterKey);
      } finally {
        tryZeroize(kek);
      }
    } finally {
      tryZeroize(passBytes);
    }
  }

  /// Re-issues the Recovery Key: the old entry is revoked, not silently
  /// replaced, and the new wrap is verified before it becomes active.
  Future<Keyring> reissueRecoveryKey({
    required Keyring keyring,
    required List<int> masterKey,
    required List<int> newRecoveryKey,
    DateTime? now,
  }) async {
    final timestamp = (now ?? DateTime.now()).toUtc();
    final active = _recoveryEntries(keyring).first;
    final params = KdfParams(
      m: active.kdfParams.m,
      t: active.kdfParams.t,
      p: active.kdfParams.p,
      salt: backend.secureBytes(32),
    );
    final newId = _nextKeyId(keyring.entries.keys);
    final entry = await _wrapRecoveryKey(
      masterKey: masterKey,
      recoveryKey: newRecoveryKey,
      keyId: newId,
      backupId: keyring.backupId,
      kdfProfileId: active.kdfProfileId,
      params: params,
      now: timestamp,
    );
    final entries = <String, KeyringEntry>{
      for (final item in keyring.entries.entries)
        if (item.value == active)
          item.key: KeyringEntry(
            keyId: item.value.keyId,
            wrappedBy: item.value.wrappedBy,
            nonce: item.value.nonce,
            wrappedKey: item.value.wrappedKey,
            tag: item.value.tag,
            wrapCheck: item.value.wrapCheck,
            kdfProfileId: item.value.kdfProfileId,
            kdfParams: item.value.kdfParams,
            createdAt: item.value.createdAt,
            revokedAt: timestamp,
          )
        else
          item.key: item.value,
    };
    entries[entry.keyId] = entry;
    final next = Keyring(
      alg: keyring.alg,
      envelopeVersion: keyring.envelopeVersion,
      backupId: keyring.backupId,
      kdfAlgorithm: keyring.kdfAlgorithm,
      kdfProfileId: keyring.kdfProfileId,
      kdfParams: keyring.kdfParams,
      kdfParamsPinned: keyring.kdfParamsPinned,
      activeKeyId: keyring.activeKeyId,
      keyCheck: keyring.keyCheck,
      entries: Map<String, KeyringEntry>.unmodifiable(entries),
    );
    if (!bytesEqual(
      await unwrapWithRecoveryKey(keyring: next, recoveryKey: newRecoveryKey),
      masterKey,
    )) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Re-issued Recovery Key wrap failed verification.',
      );
    }
    return next;
  }

  Future<KeyringEntry> _wrapKey({
    required List<int> key,
    required String keyId,
    required String wrappedBy,
    required String backupId,
    required String? kdfProfileId,
    required KdfParams params,
    required List<int> plaintext,
    required DateTime now,
  }) async {
    final check = await keyCheckBytes(
      backend: backend,
      key: key,
      label: 'lifeos-wrapcheck',
    );
    final nonce = backend.secureBytes(12);
    final box = await backend.aesGcmEncrypt(
      key: key,
      nonce: nonce,
      plaintext: plaintext,
      aad: wrapAad(
        backupId: backupId,
        keyId: keyId,
        wrappedBy: wrappedBy,
        kdfProfileId: kdfProfileId,
        params: params,
      ),
    );
    return KeyringEntry(
      keyId: keyId,
      wrappedBy: wrappedBy,
      nonce: nonce,
      wrappedKey: box.cipherText,
      tag: box.tag,
      wrapCheck: check,
      kdfProfileId: kdfProfileId,
      kdfParams: params,
      createdAt: now,
    );
  }

  Future<KeyringEntry> _wrapRecoveryKey({
    required List<int> masterKey,
    required List<int> recoveryKey,
    required String keyId,
    required String backupId,
    required String? kdfProfileId,
    required KdfParams params,
    required DateTime now,
  }) async {
    final rkek = await _deriveRecoveryKek(
      recoveryKey: recoveryKey,
      salt: params.salt,
    );
    try {
      return await _wrapKey(
        key: rkek,
        keyId: keyId,
        wrappedBy: WrappedBy.recoveryKey,
        backupId: backupId,
        kdfProfileId: kdfProfileId,
        params: params,
        plaintext: masterKey,
        now: now,
      );
    } finally {
      tryZeroize(rkek);
    }
  }

  Future<List<int>> _unwrapEntry({
    required Keyring keyring,
    required KeyringEntry entry,
    required List<int> kek,
  }) => backend.aesGcmDecrypt(
    key: kek,
    nonce: entry.nonce,
    ciphertext: entry.wrappedKey,
    tag: entry.tag,
    aad: wrapAad(
      backupId: keyring.backupId,
      keyId: entry.keyId,
      wrappedBy: entry.wrappedBy,
      kdfProfileId: entry.kdfProfileId,
      params: entry.kdfParams,
    ),
  );

  Future<List<int>> _deriveKek({
    required List<int> password,
    required KdfParams params,
  }) async {
    await _ensureMemory(params.m);
    try {
      return await backend.argon2id(password: password, params: params);
    } on CryptoAllocationException {
      throw const SyncException(
        SyncErrorCodes.kdfMemoryUnavailable,
        'Argon2id memory allocation failed; parameters were not changed.',
      );
    }
  }

  Future<List<int>> _deriveRecoveryKek({
    required List<int> recoveryKey,
    required List<int> salt,
  }) => backend.hkdfSha256(
    ikm: recoveryKey,
    salt: salt,
    info: utf8.encode('lifeos-rk-v1|lifeos-keywrap'),
    outputLength: 32,
  );

  Future<void> _ensureMemory(int kib) async {
    if (!probe.canAllocate(kib)) {
      throw const SyncException(
        SyncErrorCodes.kdfMemoryUnavailable,
        'Required KDF memory is unavailable; no lower-memory fallback is used.',
      );
    }
  }

  List<KeyringEntry> _passphraseEntries(Keyring keyring) =>
      keyring.entries.values
          .where(
            (entry) =>
                !entry.isRevoked && entry.wrappedBy == WrappedBy.passphrase,
          )
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<KeyringEntry> _recoveryEntries(Keyring keyring) =>
      keyring.entries.values
          .where(
            (entry) =>
                !entry.isRevoked && entry.wrappedBy == WrappedBy.recoveryKey,
          )
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  String _newBackupId() {
    final bytes = backend.secureBytes(16);
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String _nextKeyId(Iterable<String> existing) {
    var index = 1;
    while (existing.contains('k$index')) {
      index++;
    }
    return 'k$index';
  }

  /// Canonical AAD for wrapped MK blobs. Each entry carries its own KDF
  /// snapshot, so rotation cannot invalidate another entry's AAD.
  static List<int> wrapAad({
    required String backupId,
    required String keyId,
    required String wrappedBy,
    required String? kdfProfileId,
    required KdfParams params,
  }) {
    final json = CanonicalJson.encode(<String, Object?>{
      'v': 1,
      'alg': 'AES-256-GCM',
      'backupId': backupId,
      'keyId': keyId,
      'wrappedBy': wrappedBy,
      'kdfProfileId': ?kdfProfileId,
      'kdfParams': params.toMap(),
    });
    return utf8.encode(json);
  }
}

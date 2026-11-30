/// Phase 7 — crypto backend boundary, passphrase policy, and KDF helpers.
///
/// Production uses `cryptography` 2.9.0. Tests inject a deterministic backend
/// so envelope/rotation behavior is fast; the pinned Argon2id vector test uses
/// the real backend. No secret-bearing object here has a revealing
/// `toString()`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' as crypto;
import 'package:cryptography/dart.dart' as crypto_dart;

import '../sync_status.dart';
import 'kdf_profiles.dart';

/// AES-GCM result split into ciphertext and tag, as used by the file envelope.
class AeadBox {
  const AeadBox(this.cipherText, this.tag);

  final Uint8List cipherText;
  final Uint8List tag;

  @override
  String toString() =>
      'AeadBox(${cipherText.length} B ct, ${tag.length} B tag)';
}

/// Authentication failure from the AEAD. Message never includes key material.
class CryptoAuthenticationException implements Exception {
  const CryptoAuthenticationException();

  @override
  String toString() => 'CryptoAuthenticationException';
}

/// KDF/wrap allocation failure; callers map this to `kdf_memory_unavailable`.
class CryptoAllocationException implements Exception {
  const CryptoAllocationException();

  @override
  String toString() => 'CryptoAllocationException';
}

/// The only crypto operations Phase 7 needs. Keep this narrow so tests can
/// exercise structure and fail-closed paths without slow real KDF runs.
abstract interface class CryptoBackend {
  Future<List<int>> argon2id({
    required List<int> password,
    required KdfParams params,
  });

  Future<List<int>> hkdfSha256({
    required List<int> ikm,
    required List<int> salt,
    required List<int> info,
    int outputLength = 32,
  });

  Future<List<int>> sha256(List<int> bytes);

  Future<AeadBox> aesGcmEncrypt({
    required List<int> key,
    required List<int> nonce,
    required List<int> plaintext,
    required List<int> aad,
  });

  Future<List<int>> aesGcmDecrypt({
    required List<int> key,
    required List<int> nonce,
    required List<int> ciphertext,
    required List<int> tag,
    required List<int> aad,
  });

  Uint8List secureBytes(int length);
}

/// Production backend: Argon2id (RFC 9106 v0x13), AES-256-GCM (12 B nonce,
/// 16 B tag), HKDF-SHA256, SHA-256, CSPRNG.
class CryptographyBackend implements CryptoBackend {
  const CryptographyBackend();

  static const int nonceLength = 12;
  static const int tagLength = 16;
  static const int keyLength = 32;

  @override
  Future<List<int>> argon2id({
    required List<int> password,
    required KdfParams params,
  }) async {
    // Single isolate: identical RFC 9106 output, but predictable peak memory
    // on low-RAM devices instead of the library default of up to 8 lanes.
    final algorithm = crypto_dart.DartArgon2id(
      parallelism: params.p,
      memory: params.m,
      iterations: params.t,
      hashLength: keyLength,
      maxIsolates: 1,
    );
    try {
      final key = await algorithm.deriveKey(
        secretKey: crypto.SecretKey(password),
        nonce: params.salt,
      );
      return await key.extractBytes();
    } on Object catch (error) {
      if (_isAllocationFailure(error)) throw const CryptoAllocationException();
      rethrow;
    }
  }

  @override
  Future<List<int>> hkdfSha256({
    required List<int> ikm,
    required List<int> salt,
    required List<int> info,
    int outputLength = 32,
  }) async {
    final algorithm = crypto.Hkdf(
      hmac: crypto.Hmac(crypto.Sha256()),
      outputLength: outputLength,
    );
    final key = await algorithm.deriveKey(
      secretKey: crypto.SecretKey(ikm),
      nonce: salt,
      info: info,
    );
    return key.extractBytes();
  }

  @override
  Future<List<int>> sha256(List<int> bytes) async {
    final hash = await crypto.Sha256().hash(bytes);
    return hash.bytes;
  }

  @override
  Future<AeadBox> aesGcmEncrypt({
    required List<int> key,
    required List<int> nonce,
    required List<int> plaintext,
    required List<int> aad,
  }) async {
    _checkKeyLength(key);
    _checkNonceLength(nonce);
    final algorithm = crypto.AesGcm.with256bits(nonceLength: nonceLength);
    final box = await algorithm.encrypt(
      plaintext,
      secretKey: crypto.SecretKey(key),
      nonce: nonce,
      aad: aad,
    );
    return AeadBox(
      Uint8List.fromList(box.cipherText),
      Uint8List.fromList(box.mac.bytes),
    );
  }

  @override
  Future<List<int>> aesGcmDecrypt({
    required List<int> key,
    required List<int> nonce,
    required List<int> ciphertext,
    required List<int> tag,
    required List<int> aad,
  }) async {
    _checkKeyLength(key);
    _checkNonceLength(nonce);
    if (tag.length != tagLength) {
      throw const CryptoAuthenticationException();
    }
    final algorithm = crypto.AesGcm.with256bits(nonceLength: nonceLength);
    try {
      return await algorithm.decrypt(
        crypto.SecretBox(ciphertext, nonce: nonce, mac: crypto.Mac(tag)),
        secretKey: crypto.SecretKey(key),
        aad: aad,
      );
    } on crypto.SecretBoxAuthenticationError {
      throw const CryptoAuthenticationException();
    }
  }

  @override
  Uint8List secureBytes(int length) {
    if (length < 1) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Secure byte length must be positive.',
      );
    }
    // `SecureRandom.defaultRandom` is the OS CSPRNG (equivalent to
    // Random.secure()); nextBytes is not available on the base Random type.
    final random = crypto.SecureRandom.defaultRandom;
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = random.nextInt(256);
    }
    return out;
  }

  static void _checkKeyLength(List<int> key) {
    if (key.length != keyLength) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'AES-256 requires a 32-byte key.',
      );
    }
  }

  static void _checkNonceLength(List<int> nonce) {
    if (nonce.length != nonceLength) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'AES-GCM requires a 12-byte nonce.',
      );
    }
  }

  static bool _isAllocationFailure(Object error) {
    final text = error.toString().toLowerCase();
    return error is OutOfMemoryError ||
        text.contains('out of memory') ||
        text.contains('allocation') ||
        text.contains('failed to allocate');
  }
}

/// Best-effort pre-flight memory check. A `false` result is binding: the
/// caller aborts with `kdf_memory_unavailable` and never lowers [m].
abstract interface class KdfMemoryProbe {
  bool canAllocate(int kib);
}

class DartKdfMemoryProbe implements KdfMemoryProbe {
  const DartKdfMemoryProbe();

  @override
  bool canAllocate(int kib) {
    if (kib < 1) return false;
    try {
      final buffer = Uint8List(kib * 1024);
      buffer[0] = 0;
      buffer[buffer.length - 1] = 0;
      return true;
    } on Object {
      return false;
    }
  }
}

/// User-created passphrase policy (Doc 07, Phase 7 decisions).
abstract final class PassphrasePolicy {
  static const int minLength = 12;

  /// Validates before any KDF or wrap. The confirmation is required on setup
  /// and rotation; `[confirmation] == null` is only for restore entry.
  static void validate(String passphrase, {String? confirmation}) {
    if (confirmation != null && passphrase != confirmation) {
      throw const SyncException(
        SyncErrorCodes.passphraseMismatch,
        'Passphrase confirmation does not match.',
      );
    }
    if (utf8.encode(passphrase).length < minLength) {
      throw const SyncException(
        SyncErrorCodes.passphraseTooShort,
        'Passphrase must be at least $minLength UTF-8 bytes.',
      );
    }
  }
}

/// Best-effort overwrite. Dart's GC/immutable String semantics mean this is
/// NOT a memory-forensic guarantee.
void tryZeroize(List<int> bytes) {
  for (var i = 0; i < bytes.length; i++) {
    try {
      bytes[i] = 0;
    } on Object {
      return; // Unmodifiable view; nothing else can be done safely.
    }
  }
}

/// Fixed-length constant-time comparison; returns false for unequal lengths.
bool bytesEqual(List<int> expected, List<int> actual) {
  if (expected.length != actual.length) return false;
  var diff = 0;
  for (var i = 0; i < expected.length; i++) {
    diff |= expected[i] ^ actual[i];
  }
  return diff == 0;
}

/// Derives `sha256(value || label)[0..8]` for key checks. The label keeps a
/// KEK check and an MK check in different domains; 8 bytes give no useful
/// brute-force shortcut because the KDF remains the bottleneck.
Future<Uint8List> keyCheckBytes({
  required CryptoBackend backend,
  required List<int> key,
  required String label,
}) async {
  final input = <int>[...key, ...utf8.encode(label)];
  final digest = await backend.sha256(input);
  tryZeroize(input);
  return Uint8List.fromList(digest.sublist(0, 8));
}

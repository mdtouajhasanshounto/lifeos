/// Phase 6 — secure token persistence behind an injectable backend.
///
/// The only production backend is the OS keystore (via
/// `flutter_secure_storage`). Nothing here writes to Hive, shared preferences,
/// files, logs or backups. A malformed stored payload is treated as *absent*
/// (fail closed), never repaired by guessing.
library;

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:lifeos/core/sync/auth/auth_session.dart';

/// Encrypted storage key. Deliberately does not contain the word "token" as a
/// separate value: the whole credential JSON is one encrypted blob.
const String kCredentialStorageKey = 'lifeos.sync.github.credential.v1';

/// Minimal backend contract so tests never touch a real keystore.
abstract interface class SecureStorageBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Production backend: Keystore / Keychain backed, no cloud sync, no backup
/// migration (Doc 07 §1, Doc 10 Phase 6).
class FlutterSecureStorageBackend implements SecureStorageBackend {
  const FlutterSecureStorageBackend({FlutterSecureStorage? storage})
    // ignore: prefer_initializing_formals — `storage` is the injected public parameter.
    : _storage = storage;

  final FlutterSecureStorage? _storage;

  FlutterSecureStorage get storage =>
      _storage ??
      const FlutterSecureStorage(
        aOptions: AndroidOptions(migrateWithBackup: false),
        iOptions: IOSOptions(
          accessibility: KeychainAccessibility.unlocked_this_device,
          synchronizable: false,
        ),
      );

  @override
  Future<String?> read(String key) => storage.read(key: key);

  @override
  Future<void> write(String key, String value) => storage.write(
    key: key,
    value: value,
    aOptions: const AndroidOptions(migrateWithBackup: false),
    iOptions: const IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
      synchronizable: false,
    ),
  );

  @override
  Future<void> delete(String key) => storage.delete(
    key: key,
    aOptions: const AndroidOptions(migrateWithBackup: false),
    iOptions: const IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
      synchronizable: false,
    ),
  );
}

/// Provider-facing contract. Implementations hold exactly one credential.
abstract interface class TokenStore {
  Future<AuthCredential?> read();
  Future<void> write(AuthCredential credential);
  Future<void> clear();
}

/// Test/injection store. Not used in production.
class InMemoryTokenStore implements TokenStore {
  AuthCredential? _credential;

  @override
  Future<AuthCredential?> read() async => _credential;

  @override
  Future<void> write(AuthCredential credential) async {
    _credential = credential;
  }

  @override
  Future<void> clear() async {
    _credential = null;
  }
}

/// Keystore-backed [TokenStore]. The raw secret is only ever held in memory
/// for the lifetime of the returned [AuthCredential].
class SecureTokenStore implements TokenStore {
  SecureTokenStore({
    SecureStorageBackend? backend,
    this.key = kCredentialStorageKey,
  }) : backend = backend ?? const FlutterSecureStorageBackend();

  final SecureStorageBackend backend;
  final String key;

  @override
  Future<AuthCredential?> read() async {
    final raw = await backend.read(key);
    if (raw == null || raw.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    return AuthCredential.fromStoredMap(decoded);
  }

  @override
  Future<void> write(AuthCredential credential) =>
      backend.write(key, jsonEncode(credential.toStoredMap()));

  @override
  Future<void> clear() => backend.delete(key);
}

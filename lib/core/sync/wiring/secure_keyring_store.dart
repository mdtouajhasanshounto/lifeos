/// Phase 9 — production keyring persistence, kept separate from encryption.
///
/// A [Keyring] contains only public chain metadata and *wrapped* key blobs; it
/// never contains a plaintext passphrase or master key. It is stored in the OS
/// keystore through the same backend used for the GitHub credential, never in
/// Hive, a file, a log or a backup. Anything unreadable/unsupported is treated
/// as absent (fail closed) rather than repaired by guessing.
library;

import 'dart:convert';

import '../auth/token_store.dart' show SecureStorageBackend;
import '../security/key_store.dart' show Keyring;
import '../sync_status.dart' show SyncException;

const String kKeyringStorageKey = 'lifeos.sync.keyring.v1';

class SecureKeyringStore {
  const SecureKeyringStore({
    required this.backend,
    this.key = kKeyringStorageKey,
  });

  final SecureStorageBackend backend;
  final String key;

  /// Returns `null` for absent, corrupt or unsupported keyrings.
  Future<Keyring?> read() async {
    final raw = await backend.read(key);
    if (raw == null || raw.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    try {
      return Keyring.fromMap(decoded);
    } on SyncException {
      return null;
    }
  }

  Future<void> write(Keyring keyring) =>
      backend.write(key, jsonEncode(keyring.toMap()));

  Future<void> clear() => backend.delete(key);
}

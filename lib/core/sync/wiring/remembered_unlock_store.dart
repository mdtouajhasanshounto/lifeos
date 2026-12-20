/// Opt-in "এই ফোনে unlock মনে রাখো" — remembered master key.
///
/// Background/auto sync cannot ask for the passphrase, so the user may
/// explicitly opt in to keeping the *master key* (never the passphrase) in
/// the OS keystore (Android Keystore / iOS Keychain via
/// flutter_secure_storage, no cloud backup migration). Presence of the
/// stored key IS the opt-in flag; deleting it (settings toggle off) turns
/// auto sync back to passphrase-only.
///
/// সতর্কতা (UI-তেও দেখানো হয়): ফোন আনলক অবস্থায় কেউ হাতে পেলে backup-এর
/// চাবিও তার হাতে যাবে। সুবিধা বনাম ঝুঁকি — সিদ্ধান্ত ব্যবহারকারীর।
library;

import 'dart:convert';
import 'dart:typed_data';

import '../auth/token_store.dart' show SecureStorageBackend;

const String kRememberedMasterKeyStorageKey =
    'lifeos.sync.remembered_master_key.v1';

class RememberedUnlockStore {
  const RememberedUnlockStore({
    required this.backend,
    this.key = kRememberedMasterKeyStorageKey,
  });

  final SecureStorageBackend backend;
  final String key;

  /// True when the user opted in on this device.
  Future<bool> get isRemembered async => (await read()) != null;

  /// The stored master key, or `null` when absent/corrupt (fail closed).
  Future<Uint8List?> read() async {
    final raw = await backend.read(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final bytes = base64.decode(raw);
      if (bytes.length != 32) return null;
      return Uint8List.fromList(bytes);
    } on FormatException {
      return null;
    }
  }

  Future<void> write(List<int> masterKey) async {
    if (masterKey.length != 32) {
      throw ArgumentError('master key must be 32 bytes');
    }
    await backend.write(key, base64.encode(masterKey));
  }

  /// Turns the opt-in off. Safe to call when nothing is stored.
  Future<void> clear() => backend.delete(key);

  @override
  String toString() => 'RememberedUnlockStore([redacted])';
}

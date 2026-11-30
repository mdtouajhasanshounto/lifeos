/// Phase 9 — production [UploadKeyGate] unlocked by a user passphrase.
///
/// The passphrase is used only for the duration of an unlock call: it is never
/// stored, logged, serialized or placed in an exception. The persisted keyring
/// holds wrapped blobs only. A wrong passphrase leaves the gate locked, and
/// `toString()` is always redacted.
library;

import '../security/key_derivation.dart' show tryZeroize;
import '../security/kdf_profiles.dart' show KdfProfile;
import '../security/key_store.dart' show KeyStore, Keyring;
import '../sync_engine.dart' show UploadKeyGate, UploadKeyMaterial;
import '../sync_status.dart' show SyncErrorCodes, SyncException;
import 'secure_keyring_store.dart' show SecureKeyringStore;

class PassphraseUploadKeyGate implements UploadKeyGate {
  PassphraseUploadKeyGate({
    required this.keyStore,
    required this.keyringStore,
    this.profile = KdfProfile.defaultProfile,
  });

  final KeyStore keyStore;
  final SecureKeyringStore keyringStore;

  /// Pinning is explicit: setup/unlock never silently lowers KDF parameters.
  final KdfProfile profile;

  UploadKeyMaterial? _material;

  @override
  UploadKeyMaterial? current() => _material;

  bool get isUnlocked => _material != null;

  Future<bool> hasKeyring() async => (await keyringStore.read()) != null;

  /// First-time setup. [backupId] pins the same chain id used by the manifest
  /// so `manifest.backupId` and `manifest.encryption.backupId` cannot drift.
  Future<void> setup({
    required String passphrase,
    required String confirmation,
    required String backupId,
    KdfProfile? profile,
    DateTime? now,
  }) async {
    if (await hasKeyring()) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Encryption is already set up; unlock with the passphrase instead.',
      );
    }
    final material = await keyStore.setup(
      passphrase: passphrase,
      confirmation: confirmation,
      backupId: backupId,
      profile: profile ?? this.profile,
      now: now,
    );
    await keyringStore.write(material.keyring);
    _install(material.keyring, material.masterKey);
  }

  /// Unlocks in-memory key material from the persisted keyring. A wrong
  /// passphrase throws a typed error and leaves the gate locked.
  Future<void> unlock(String passphrase) async {
    final keyring = await keyringStore.read();
    if (keyring == null) {
      throw const SyncException(
        SyncErrorCodes.notInitialized,
        'No local keyring. Set up encryption before unlocking.',
      );
    }
    final masterKey = await keyStore.unwrapWithPassphrase(
      keyring: keyring,
      passphrase: passphrase,
    );
    _install(keyring, masterKey);
  }

  /// Drops and best-effort clears transient key material. Callers must not
  /// lock while an upload is running.
  void lock() {
    final material = _material;
    _material = null;
    if (material != null) tryZeroize(material.masterKey);
  }

  void _install(Keyring keyring, List<int> masterKey) {
    _material = UploadKeyMaterial(keyring: keyring, masterKey: masterKey);
  }

  @override
  String toString() =>
      'PassphraseUploadKeyGate([redacted], unlocked=$isUnlocked)';
}

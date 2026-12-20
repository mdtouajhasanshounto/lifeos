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
import 'remembered_unlock_store.dart' show RememberedUnlockStore;
import 'secure_keyring_store.dart' show SecureKeyringStore;

class PassphraseUploadKeyGate implements UploadKeyGate {
  PassphraseUploadKeyGate({
    required this.keyStore,
    required this.keyringStore,
    this.rememberedStore,
    this.profile = KdfProfile.defaultProfile,
  });

  final KeyStore keyStore;
  final SecureKeyringStore keyringStore;

  /// Opt-in remembered master key (OS keystore). Null = feature unavailable.
  final RememberedUnlockStore? rememberedStore;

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

  /// True when the user opted in to remembered unlock on this phone.
  Future<bool> get isRemembered async =>
      rememberedStore != null && await rememberedStore!.isRemembered;

  /// Opt-in: keep the currently unlocked master key in the OS keystore so
  /// auto/background sync can run without the passphrase. The passphrase
  /// itself is never stored. Throws when locked.
  Future<void> rememberCurrentUnlock() async {
    final store = rememberedStore;
    final material = _material;
    if (store == null) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Remembered unlock is not available.',
      );
    }
    if (material == null) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Unlock with the passphrase before remembering it.',
      );
    }
    await store.write(material.masterKey);
  }

  /// Opt-out: forget the remembered master key. In-memory unlock (if any)
  /// is untouched; the next auto sync will need the passphrase again.
  Future<void> forgetRememberedUnlock() async {
    await rememberedStore?.clear();
  }

  /// Unlocks from the remembered master key, verified against the keyring
  /// keyCheck. Returns false (stays locked) when not opted in, absent, or
  /// the stored key does not belong to this keyring — never throws for a
  /// merely-missing opt-in, so auto sync can treat it as "needs passphrase".
  Future<bool> unlockRemembered() async {
    if (_material != null) return true;
    final store = rememberedStore;
    if (store == null) return false;
    final masterKey = await store.read();
    if (masterKey == null) return false;
    final keyring = await keyringStore.read();
    if (keyring == null) return false;
    final ok = await keyStore.verifyMasterKey(
      keyring: keyring,
      masterKey: masterKey,
    );
    if (!ok) {
      tryZeroize(masterKey);
      return false;
    }
    _install(keyring, masterKey);
    return true;
  }

  /// Restore on a new phone: adopt the keyring from the remote manifest
  /// after unwrapping it with [passphrase]. A wrong passphrase throws and
  /// nothing is persisted. On success the keyring is stored locally and the
  /// gate is unlocked, ready for download.
  Future<void> importKeyring({
    required Keyring keyring,
    required String passphrase,
  }) async {
    final masterKey = await keyStore.unwrapWithPassphrase(
      keyring: keyring,
      passphrase: passphrase,
    );
    await keyringStore.write(keyring);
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

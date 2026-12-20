/// Setup — first-time, explicit opt-in that assembles and enables real sync.
///
/// Nothing here is called at app startup. The controller is invoked only from
/// the onboarding screen after the user has typed a repo, a passphrase and a
/// credential. The credential goes straight to the OS keystore through
/// [PatAuthProvider.submitPat]; the passphrase is used only for the duration of
/// [PassphraseUploadKeyGate.setup]. No secret is stored by this file, logged,
/// serialized in [SyncSetupConfig], or placed in an exception.
library;

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../auth/auth_session.dart' show AuthMode;
import '../auth/pat_auth_provider.dart' show PatAuthProvider;
import '../auth/token_store.dart' show SecureStorageBackend, SecureTokenStore;
import '../security/key_derivation.dart' show CryptoBackend;
import '../security/kdf_profiles.dart' show KdfProfile;
import '../sync_boxes.dart' show SyncBoxes;
import '../sync_models.dart' show BootstrapReport;
import '../sync_repository.dart' show SyncRepository;
import '../sync_status.dart' show SyncException;
import 'production_sync.dart'
    show ProductionSyncBundle, ProductionSyncConfig, createProductionSync;
import 'sync_config_store.dart' show SyncConfigStore, SyncSetupConfig;
import 'sync_messages_bn.dart'
    show ConnectionTestResult, banglaSyncError, testGitHubConnection;

/// User-supplied setup values. Secrets live only in this transient object.
class SyncSetupInput {
  const SyncSetupInput({
    required this.owner,
    required this.repo,
    required this.branch,
    required this.passphrase,
    required this.confirmation,
    required this.pat,
    required this.privateRepo,
    this.deviceTag,
    this.backupId,
    this.kdfProfile = KdfProfile.defaultProfile,
    this.connectMode = AuthMode.pat,
    this.rememberUnlock = false,
  });

  final String owner;
  final String repo;
  final String branch;

  /// Kept in memory only; never persisted by this layer.
  final String passphrase;
  final String confirmation;
  final String pat;

  /// Non-secret Q5 decision: private repo needs the `repo` scope, public only
  /// needs `public_repo`. Recorded in [SyncSetupConfig], never in a log.
  final bool privateRepo;

  final String? deviceTag;
  final String? backupId;
  final KdfProfile kdfProfile;
  final AuthMode connectMode;

  /// Opt-in: keep the master key in the OS keystore for auto sync.
  final bool rememberUnlock;

  @override
  String toString() =>
      'SyncSetupInput(owner=$owner, repo=$repo, branch=$branch, '
      'privateRepo=$privateRepo, passphrase=[redacted], pat=[redacted])';
}

/// Injectable boundary so tests never construct a real HTTP client or keystore.
abstract interface class ProductionBundleFactory {
  ProductionSyncBundle create({
    required ProductionSyncConfig config,
    required SecureStorageBackend storage,
    required SyncRepository repository,
    http.Client? client,
    CryptoBackend? crypto,
    DateTime Function()? clock,
  });
}

class DefaultProductionBundleFactory implements ProductionBundleFactory {
  const DefaultProductionBundleFactory();

  @override
  ProductionSyncBundle create({
    required ProductionSyncConfig config,
    required SecureStorageBackend storage,
    required SyncRepository repository,
    http.Client? client,
    CryptoBackend? crypto,
    DateTime Function()? clock,
  }) => createProductionSync(
    config: config,
    storage: storage,
    repository: repository,
    client: client,
    crypto: crypto,
    clock: clock,
  );
}

/// Performs onboarding and returns the ready production bundle. A failure
/// restores the previous flag/config/credential/keyring state; a half-setup
/// can never leave sync enabled with missing key material.
class SyncSetupController {
  SyncSetupController({
    required this.configStore,
    required this.storage,
    required this.repository,
    required this.factory,
    this.baseDir,
    this.clock,
    this.client,
    this.crypto,
    Future<BootstrapReport> Function({Directory? baseDir})? bootstrap,
    bool Function()? sidecarsReady,
    String Function()? newDeviceTag,
    String Function()? newBackupId,
    Future<ConnectionTestResult> Function({
      required String owner,
      required String repo,
      required String branch,
      required String pat,
    })?
    connectionTester,
  }) : _connectionTester = connectionTester,
       _bootstrap = bootstrap ?? SyncRepository.bootstrap,
       _sidecarsReady =
           sidecarsReady ?? (() => SyncBoxes.isOpen && !SyncBoxes.isReadOnly),
       _newDeviceTag = newDeviceTag ?? _defaultDeviceTag,
       _newBackupId = newBackupId ?? _defaultBackupId;

  final SyncConfigStore configStore;
  final SecureStorageBackend storage;
  final SyncRepository repository;
  final ProductionBundleFactory factory;
  final Directory? baseDir;
  final DateTime Function()? clock;
  final http.Client? client;
  final CryptoBackend? crypto;

  final Future<BootstrapReport> Function({Directory? baseDir}) _bootstrap;
  final bool Function() _sidecarsReady;

  final Future<ConnectionTestResult> Function({
    required String owner,
    required String repo,
    required String branch,
    required String pat,
  })?
  _connectionTester;

  final String Function() _newDeviceTag;
  final String Function() _newBackupId;

  static final Uuid _uuid = const Uuid();

  static String _defaultDeviceTag() =>
      _uuid.v4().replaceAll(RegExp(r'-'), '').substring(0, 8).toUpperCase();

  static String _defaultBackupId() => _uuid.v4();

  Future<ProductionSyncBundle> setup(SyncSetupInput input) async {
    final config = SyncSetupConfig(
      owner: input.owner,
      repo: input.repo,
      branch: input.branch,
      deviceTag: input.deviceTag ?? _newDeviceTag(),
      backupId: input.backupId ?? _newBackupId(),
      privateRepo: input.privateRepo,
      connectMode: input.connectMode,
      kdfProfile: input.kdfProfile,
    );
    config.validate();

    final productionConfig = ProductionSyncConfig(
      owner: config.owner,
      repo: config.repo,
      branch: config.branch,
      deviceTag: config.deviceTag,
      backupId: config.backupId,
      appVersion: config.appVersion,
      kdfProfile: config.kdfProfile,
      connectMode: config.connectMode,
    );
    productionConfig.validate();

    final bundle = factory.create(
      config: productionConfig,
      storage: storage,
      repository: repository,
      client: client,
      crypto: crypto,
      clock: clock,
    );

    final previousConfig = await configStore.read();
    final wasEnabled = await SyncBoxes.readFlag(baseDir: baseDir);
    final hadCredential = (await bundle.auth.current()) != null;
    final hadKeyring = await bundle.keyGate.hasKeyring();

    try {
      await bundle.auth.submitPat(input.pat);
      await bundle.keyGate.setup(
        passphrase: input.passphrase,
        confirmation: input.confirmation,
        backupId: config.backupId,
        profile: config.kdfProfile,
        now: clock?.call(),
      );
      if (input.rememberUnlock) {
        await bundle.keyGate.rememberCurrentUnlock();
      }
      await configStore.write(config);
      await SyncBoxes.writeFlag(enabled: true, baseDir: baseDir);
      await _bootstrap(baseDir: baseDir);

      if (!_sidecarsReady()) {
        throw const SyncException(
          'sync_setup_sidecars_unavailable',
          'Sync sidecars could not be opened in writable mode.',
        );
      }
      return bundle;
    } catch (_) {
      // Best-effort rollback only of what this call created. Pre-existing
      // credentials/keyrings/config are never destroyed by a failed setup.
      if (!hadCredential) {
        try {
          await bundle.auth.disconnect();
        } catch (_) {}
      }
      if (!hadKeyring) {
        try {
          await bundle.keyringStore.clear();
          await bundle.keyGate.forgetRememberedUnlock();
        } catch (_) {}
      }
      if (previousConfig == null) {
        await configStore.clear();
      } else {
        await configStore.write(previousConfig);
      }
      await SyncBoxes.writeFlag(enabled: wasEnabled, baseDir: baseDir);
      await bundle.dispose();
      rethrow;
    }
  }
}

extension SyncRepoChange on SyncSetupController {
  /// সংরক্ষিত token দিয়েই নতুন repo-র সংযোগ পরীক্ষা — token আবার চাওয়া
  /// হয় না, কোথাও দেখানোও হয় না।
  Future<ConnectionTestResult> testStoredConnection({
    required String owner,
    required String repo,
    required String branch,
  }) async {
    final credential = await SecureTokenStore(backend: storage).read();
    if (credential == null) {
      return ConnectionTestResult(
        ok: false,
        code: 'auth_required',
        messageBn: banglaSyncError('auth_required'),
      );
    }
    final tester = _connectionTester;
    if (tester != null) {
      return tester(
        owner: owner.trim(),
        repo: repo.trim(),
        branch: branch.trim(),
        pat: credential.reveal(),
      );
    }
    return testGitHubConnection(
      owner: owner,
      repo: repo,
      branch: branch,
      pat: credential.reveal(),
      client: client,
    );
  }

  /// Repo বদলানো: সংযোগ পরীক্ষা পাস করলেই config বদলায়। Token,
  /// passphrase আর keyring একদম ছোঁয়া হয় না — backup-এর চাবি আগেরটাই
  /// থাকে, তাই নতুন repo-তেও একই passphrase-এ খুলবে।
  Future<ConnectionTestResult> changeRepoTarget({
    required String owner,
    required String repo,
    required String branch,
    required bool privateRepo,
  }) async {
    final current = await configStore.read();
    if (current == null) {
      return const ConnectionTestResult(
        ok: false,
        code: 'sync_not_initialized',
        messageBn: 'Backup এখনো চালু হয়নি। আগে setup শেষ করুন।',
      );
    }
    final updated = current.copyWith(
      owner: owner.trim(),
      repo: repo.trim(),
      branch: branch.trim(),
      privateRepo: privateRepo,
    );
    try {
      updated.validate();
    } on SyncException {
      return const ConnectionTestResult(
        ok: false,
        code: 'setup_repo_required',
        messageBn:
            'Owner, repository আর branch-এ শুধু ইংরেজি অক্ষর, সংখ্যা, '
            'ড্যাশ (-), ডট (.) আর আন্ডারস্কোর (_) থাকতে পারে।',
      );
    }
    final test = await testStoredConnection(
      owner: updated.owner,
      repo: updated.repo,
      branch: updated.branch,
    );
    if (!test.ok) return test;
    await configStore.write(updated);
    return ConnectionTestResult(
      ok: true,
      messageBn:
          'Repository বদলে গেছে ✓ এখন ${updated.owner}/${updated.repo} '
          '(${updated.branch})-তে backup যাবে। Token আর passphrase আগেরটাই আছে।',
    );
  }
}

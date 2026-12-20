/// নতুন ফোনে restore — setup → passphrase → অগ্রগতিসহ data নামানো।
///
/// The remote manifest carries the public keyring; the passphrase unwraps
/// it locally. A wrong passphrase fails before anything is persisted.
/// After the keyring is adopted, the download engine applies every record
/// into the real Hive boxes and the media service fetches note attachments.
library;

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../auth/auth_session.dart' show AuthMode;
import '../auth/token_store.dart' show SecureStorageBackend;
import '../download/download_models.dart' show DownloadProgress;
import '../integrity/integrity_validator.dart' show IntegrityValidator;
import '../security/key_derivation.dart' show CryptoBackend;
import '../security/key_store.dart' show Keyring;
import '../sync_boxes.dart' show SyncBoxes;
import '../sync_models.dart' show BootstrapReport;
import '../sync_repository.dart' show SyncRepository;
import '../sync_status.dart' show SyncErrorCodes, SyncException;
import '../transport/remote_transport.dart' show RemoteRequestPriority;
import 'production_sync.dart' show ProductionSyncBundle, ProductionSyncConfig;
import 'sync_config_store.dart' show SyncConfigStore, SyncSetupConfig;
import 'sync_setup_controller.dart' show ProductionBundleFactory;

/// ধাপভিত্তিক অগ্রগতি — UI বাংলায় দেখায়।
enum RestorePhase { connecting, unlocking, downloading, media, done }

class RestoreProgress {
  const RestoreProgress(this.phase, {this.fraction, this.detail});

  final RestorePhase phase;

  /// 0..1 যখন জানা যায়।
  final double? fraction;
  final String? detail;

  String get labelBn => switch (phase) {
    RestorePhase.connecting => 'GitHub-এ সংযোগ হচ্ছে…',
    RestorePhase.unlocking => 'Passphrase দিয়ে backup খোলা হচ্ছে…',
    RestorePhase.downloading => 'আপনার data নামছে…',
    RestorePhase.media => 'নোটের ছবি/ভয়েস নামছে…',
    RestorePhase.done => 'Restore শেষ ✓ সব data ফিরে এসেছে।',
  };
}

class SyncRestoreInput {
  const SyncRestoreInput({
    required this.owner,
    required this.repo,
    required this.branch,
    required this.passphrase,
    required this.pat,
    required this.privateRepo,
    this.rememberUnlock = false,
  });

  final String owner;
  final String repo;
  final String branch;
  final String passphrase;
  final String pat;
  final bool privateRepo;
  final bool rememberUnlock;

  @override
  String toString() =>
      'SyncRestoreInput(owner=$owner, repo=$repo, branch=$branch, '
      'passphrase=[redacted], pat=[redacted])';
}

class SyncRestoreController {
  SyncRestoreController({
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
  }) : _bootstrap = bootstrap ?? SyncRepository.bootstrap,
       _sidecarsReady =
           sidecarsReady ?? (() => SyncBoxes.isOpen && !SyncBoxes.isReadOnly),
       _newDeviceTag = newDeviceTag ?? _defaultDeviceTag;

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
  final String Function() _newDeviceTag;

  static String _defaultDeviceTag() => const Uuid()
      .v4()
      .replaceAll(RegExp(r'-'), '')
      .substring(0, 8)
      .toUpperCase();

  /// Restores into this phone and returns the ready (unlocked) bundle.
  /// [onProgress] receives Bangla-labelled phases for the UI.
  Future<ProductionSyncBundle> restore(
    SyncRestoreInput input, {
    void Function(RestoreProgress progress)? onProgress,
  }) async {
    void emit(RestorePhase phase, {double? fraction, String? detail}) =>
        onProgress?.call(
          RestoreProgress(phase, fraction: fraction, detail: detail),
        );

    // backupId is unknown until the manifest is read; a placeholder config
    // builds the bundle, then the real config replaces it. The placeholder
    // never reaches the network or disk.
    final placeholder = ProductionSyncConfig(
      owner: input.owner,
      repo: input.repo,
      branch: input.branch,
      deviceTag: _newDeviceTag(),
      backupId: 'restore-placeholder',
      connectMode: AuthMode.pat,
    );
    placeholder.validate();
    final bundle = factory.create(
      config: placeholder,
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
      emit(RestorePhase.connecting);
      await bundle.auth.submitPat(input.pat);
      final remote = await bundle.transport.readManifest(
        priority: RemoteRequestPriority.metadata,
      );
      final manifestBytes = remote.bytes;
      if (remote.notModified || manifestBytes == null) {
        throw const SyncException(
          SyncErrorCodes.transportNotFound,
          'No backup manifest in this repository yet.',
        );
      }
      final manifest = const IntegrityValidator().parse(manifestBytes);
      final keyring = Keyring.fromMap(manifest.encryption);

      emit(RestorePhase.unlocking);
      // Wrong passphrase throws here; nothing has been persisted yet
      // except the PAT, which rollback removes if it was new.
      await bundle.keyGate.importKeyring(
        keyring: keyring,
        passphrase: input.passphrase,
      );
      if (input.rememberUnlock) {
        await bundle.keyGate.rememberCurrentUnlock();
      }

      final config = SyncSetupConfig(
        owner: input.owner,
        repo: input.repo,
        branch: input.branch,
        deviceTag: placeholder.deviceTag,
        backupId: keyring.backupId,
        privateRepo: input.privateRepo,
        connectMode: AuthMode.pat,
      );
      config.validate();
      await configStore.write(config);
      await SyncBoxes.writeFlag(enabled: true, baseDir: baseDir);
      await _bootstrap(baseDir: baseDir);
      if (!_sidecarsReady()) {
        throw const SyncException(
          'sync_setup_sidecars_unavailable',
          'Sync sidecars could not be opened in writable mode.',
        );
      }

      emit(RestorePhase.downloading, fraction: 0);
      final media = await bundle.mediaService();
      final report = await bundle
          .downloadEngine(mediaPathForItem: media.pathForItem)
          .run(
            onProgress: (DownloadProgress progress) {
              final fraction = progress.total <= 0
                  ? null
                  : progress.completed / progress.total;
              emit(
                RestorePhase.downloading,
                fraction: fraction,
                detail: progress.detail,
              );
            },
          );
      if (!report.ok) {
        throw SyncException(
          report.errorCode ?? SyncErrorCodes.partialWrite,
          'Restore download did not complete.',
        );
      }

      emit(RestorePhase.media);
      await media.restoreReferenced();
      emit(RestorePhase.done, fraction: 1);
      return bundle;
    } catch (_) {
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

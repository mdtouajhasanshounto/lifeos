/// Phase 9 — assembles the write path from already-audited Phase 5–8 parts.
///
/// This factory is deliberately *not* called by app startup: production work
/// stays behind the existing sync flag and needs an explicit repo owner/name,
/// credential and passphrase that the app does not ship. The NEBULA page keeps
/// using the local-only preview controller until that opt-in exists.
///
/// No secret is accepted here. The PAT lives in the OS keystore through
/// [SecureTokenStore]; the passphrase is supplied only to
/// [PassphraseUploadKeyGate] at unlock time; nothing is logged or persisted by
/// this file.
library;

import 'package:http/http.dart' as http;

import '../auth/auth_session.dart' show AuthMode;
import '../download/download_models.dart' show DownloadProgress;
import '../download/record_applier.dart' show RecordApplier;
import '../download/sync_download_engine.dart' show SyncDownloadEngine;
import '../integrity/integrity_validator.dart' show IntegrityValidator;
import '../auth/pat_auth_provider.dart';
import '../auth/token_store.dart' show SecureStorageBackend, SecureTokenStore;
import '../security/encryption_service.dart';
import '../security/key_derivation.dart'
    show CryptoBackend, CryptographyBackend, DartKdfMemoryProbe;
import '../security/kdf_profiles.dart' show KdfProfile;
import '../security/key_store.dart' show KeyStore;
import '../sync_boxes.dart' show SyncBoxes;
import '../sync_diagnostics.dart';
import '../sync_coordinator.dart'
    show SyncCoordinator, SyncRepositoryMetadataPort;
import '../sync_engine.dart'
    show SyncUploadProgress, SyncWriteEngine, UploadCancelToken;
import '../sync_repository.dart' show SyncRepository;
import '../sync_status.dart' show SyncErrorCodes, SyncException;
import '../transport/github_transport.dart'
    show GitHubTransport, GitHubTransportLimits;
import '../ui/sync_ui_contract.dart' show SyncUiController;
import 'hive_backup_snapshot_source.dart' show HiveBackupSnapshotSource;
import 'hive_download_target.dart'
    show
        GateDownloadKeyGate,
        HiveDownloadMetadataPort,
        HiveDownloadTarget,
        InMemoryDownloadJournalPort,
        NoOpDownloadWatcherSuppression;
import 'production_media.dart' show ProductionMediaService;
import 'remembered_unlock_store.dart' show RememberedUnlockStore;
import 'passphrase_upload_key_gate.dart' show PassphraseUploadKeyGate;
import 'secure_keyring_store.dart' show SecureKeyringStore;

/// Non-secret configuration. No PAT, passphrase or key material belongs here.
class ProductionSyncConfig {
  const ProductionSyncConfig({
    required this.owner,
    required this.repo,
    required this.deviceTag,
    required this.backupId,
    this.branch = 'main',
    this.appVersion = '1.0.0+1',
    this.boxes,
    this.kdfProfile = KdfProfile.defaultProfile,
    this.apiBase,
    this.limits = GitHubTransportLimits.defaults,
    this.connectMode = AuthMode.pat,
  });

  final String owner;
  final String repo;
  final String branch;
  final String deviceTag;
  final String backupId;
  final String appVersion;
  final Set<String>? boxes;
  final KdfProfile kdfProfile;
  final Uri? apiBase;
  final GitHubTransportLimits limits;
  final AuthMode connectMode;

  static final RegExp _segment = RegExp(r'^[A-Za-z0-9_.-]+$');

  /// Fails closed before any object can reach the network or keystore.
  void validate() {
    if (!_segment.hasMatch(owner) || !_segment.hasMatch(repo)) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'GitHub owner/repo must be plain path segments.',
      );
    }
    if (!_segment.hasMatch(branch)) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'GitHub branch must be a plain path segment.',
      );
    }
    // Manifest integrity pins an exactly 8-character device tag.
    if (deviceTag.length != 8) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'deviceTag must be exactly 8 characters.',
      );
    }
    if (backupId.length < 8 || backupId.length > 64) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'backupId must be 8–64 characters.',
      );
    }
  }
}

/// Owns the assembled parts so callers can dispose every stream/client.
class ProductionSyncBundle {
  ProductionSyncBundle({
    required this.controller,
    required this.engine,
    required this.auth,
    required this.transport,
    required this.keyGate,
    required this.keyringStore,
    required this.config,
    required this.encryption,
    required this.repository,
  });

  final SyncUiController controller;
  final SyncWriteEngine engine;
  final PatAuthProvider auth;
  final GitHubTransport transport;
  final PassphraseUploadKeyGate keyGate;
  final SecureKeyringStore keyringStore;
  final ProductionSyncConfig config;
  final EncryptionService encryption;
  final SyncRepository repository;

  ProductionMediaService? _media;

  /// Enabled media manager (notes_media blobs, chunked + resumable).
  /// Built lazily because it needs the documents directory.
  Future<ProductionMediaService> mediaService() async =>
      _media ??= await ProductionMediaService.create(
        transport: transport,
        encryption: encryption,
        keyGate: keyGate,
      );

  /// Download/restore engine applying into the real Hive boxes. Media
  /// paths in notes_media resolve through the media service when present.
  SyncDownloadEngine downloadEngine({
    String Function(Map<String, Object?> item)? mediaPathForItem,
  }) {
    final target = HiveDownloadTarget(
      mediaPathForItem:
          mediaPathForItem ?? (item) => _media?.pathForItem(item) ?? '',
    );
    return SyncDownloadEngine(
      transport: transport,
      integrity: const IntegrityValidator(),
      encryption: encryption,
      keyGate: GateDownloadKeyGate(() {
        final material = keyGate.current();
        if (material == null) return null;
        return (
          keyId: material.keyring.activeKeyId,
          masterKey: material.masterKey,
        );
      }),
      metadata: HiveDownloadMetadataPort(),
      applier: RecordApplier(
        journal: InMemoryDownloadJournalPort(),
        target: target,
        metadata: HiveDownloadMetadataPort(),
        suppression: const NoOpDownloadWatcherSuppression(),
      ),
    );
  }

  /// One full two-way cycle: media up, records down, records up, media
  /// down. Used by auto sync and manual sync alike. The gate must already
  /// be unlocked (passphrase or remembered opt-in).
  Future<({bool ok, String? code, SyncDiagnostic? diagnostic})> runFullCycle({
    void Function(DownloadProgress progress)? onDownloadProgress,
  }) async {
    // প্রতিটা ধাপের আসল error code + ধাপ + exception ধরন ফেরত যায় ও
    // সংরক্ষণ হয় — আগে অজানা exception generic বার্তা হয়ে হারিয়ে যেত।
    Future<({bool ok, String? code, SyncDiagnostic? diagnostic})> fail(
      String stage,
      String? code,
      Object error,
    ) async {
      final diagnostic = SyncDiagnostics.record(
        stage: stage,
        code: code ?? SyncErrorCodes.unexpected,
        error: error,
      );
      await repository.saveLastDiagnostic(diagnostic);
      return (ok: false, code: diagnostic.code, diagnostic: diagnostic);
    }

    final ProductionMediaService media;
    try {
      media = await mediaService();
      await media.uploadAll();
    } on SyncException catch (error) {
      return fail('media_upload', error.code, error);
    } catch (error) {
      return fail('media_upload', SyncErrorCodes.mediaUploadFailed, error);
    }
    final download = await downloadEngine(mediaPathForItem: media.pathForItem)
        .run(onProgress: onDownloadProgress);
    if (!download.ok) {
      final diagnostic =
          SyncDiagnostics.last ??
          SyncDiagnostic(
            stage: 'download',
            code: download.errorCode ?? SyncErrorCodes.unexpected,
            causeType: 'SyncException',
            at: DateTime.now().toUtc(),
          );
      await repository.saveLastDiagnostic(diagnostic);
      return (ok: false, code: download.errorCode, diagnostic: diagnostic);
    }
    await controller.startBackup();
    final state = controller.current;
    if (state.phase.name == 'error' || state.phase.name == 'blocked') {
      final diagnostic = SyncDiagnostics.last;
      if (diagnostic != null) {
        await repository.saveLastDiagnostic(diagnostic);
      }
      return (ok: false, code: state.errorCode, diagnostic: diagnostic);
    }
    try {
      await media.restoreReferenced();
    } on SyncException catch (error) {
      return fail('media_restore', error.code, error);
    } catch (error) {
      return fail('media_restore', SyncErrorCodes.mediaRestoreFailed, error);
    }
    await repository.clearLastDiagnostic();
    return (ok: true, code: null, diagnostic: null);
  }

  Future<void> dispose() async {
    controller.dispose();
    transport.dispose();
    keyGate.lock();
    await auth.dispose();
  }
}

/// Builds the real write path without contacting GitHub or reading a secret.
///
/// [storage] is the OS keystore backend; [repository] supplies journaled
/// sidecar state. Tests inject a fake crypto backend, fake storage and a fake
/// `http.Client`, so no fixture ever reaches a real network.
ProductionSyncBundle createProductionSync({
  required ProductionSyncConfig config,
  required SecureStorageBackend storage,
  required SyncRepository repository,
  CryptoBackend? crypto,
  http.Client? client,
  DateTime Function()? clock,
}) {
  config.validate();

  final backend = crypto ?? const CryptographyBackend();
  final tokenStore = SecureTokenStore(backend: storage);
  final auth = PatAuthProvider(store: tokenStore, clock: clock);
  final transport = GitHubTransport(
    owner: config.owner,
    repo: config.repo,
    branch: config.branch,
    apiBase: config.apiBase,
    client: client,
    sessionProvider: auth.ensureFresh,
    clock: clock,
    limits: config.limits,
  );

  final keyringStore = SecureKeyringStore(backend: storage);
  final keyGate = PassphraseUploadKeyGate(
    keyStore: KeyStore(backend: backend, probe: const DartKdfMemoryProbe()),
    keyringStore: keyringStore,
    rememberedStore: RememberedUnlockStore(backend: storage),
    profile: config.kdfProfile,
  );
  final encryption = EncryptionService(backend: backend);

  final snapshots = HiveBackupSnapshotSource(
    deviceTag: config.deviceTag,
    boxes: config.boxes,
  );
  final metadata = SyncRepositoryMetadataPort(
    repository: repository,
    clock: clock,
  );
  final cancellation = UploadCancelToken();

  // The engine needs a progress callback; the coordinator owns the UI state.
  // A late-bound bridge avoids a constructor cycle without exposing secrets.
  SyncCoordinator? coordinator;
  final engine = SyncWriteEngine(
    snapshots: snapshots,
    transport: transport,
    encryption: encryption,
    keys: keyGate,
    metadata: metadata,
    deviceTag: config.deviceTag,
    backupId: config.backupId,
    appVersion: config.appVersion,
    limits: config.limits,
    cancellation: cancellation,
    clock: clock,
    onProgress: (SyncUploadProgress event) =>
        coordinator?.reportProgress(event),
  );
  coordinator = SyncCoordinator(
    engine: engine,
    auth: auth,
    // Sidecars only open when the flag file enables them; a newer schema puts
    // them in read-only mode, which must also block all write-path work.
    enabled: () => SyncBoxes.isOpen && !SyncBoxes.isReadOnly,
    cancellation: cancellation,
    connectMode: config.connectMode,
    clock: clock,
  );

  return ProductionSyncBundle(
    controller: coordinator,
    engine: engine,
    auth: auth,
    transport: transport,
    keyGate: keyGate,
    keyringStore: keyringStore,
    config: config,
    encryption: encryption,
    repository: repository,
  );
}

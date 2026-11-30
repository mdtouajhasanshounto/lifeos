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
import '../auth/pat_auth_provider.dart';
import '../auth/token_store.dart' show SecureStorageBackend, SecureTokenStore;
import '../security/encryption_service.dart';
import '../security/key_derivation.dart'
    show CryptoBackend, CryptographyBackend, DartKdfMemoryProbe;
import '../security/kdf_profiles.dart' show KdfProfile;
import '../security/key_store.dart' show KeyStore;
import '../sync_boxes.dart' show SyncBoxes;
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
  });

  final SyncUiController controller;
  final SyncWriteEngine engine;
  final PatAuthProvider auth;
  final GitHubTransport transport;
  final PassphraseUploadKeyGate keyGate;
  final SecureKeyringStore keyringStore;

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
    profile: config.kdfProfile,
  );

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
    encryption: EncryptionService(backend: backend),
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
  );
}

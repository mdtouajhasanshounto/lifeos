/// Setup — resolves which NEBULA controller the sync page should use.
///
/// The preview controller remains the default. Production is selected only
/// when the flag file is enabled, a valid non-secret config exists, sidecars
/// are writable, and both the keystore credential and wrapped keyring are
/// present. Any missing/invalid prerequisite fails closed back to preview with
/// a safe reason code — never an exception detail, secret or raw token.
library;

import 'dart:io';

import '../auth/token_store.dart' show SecureStorageBackend;
import '../sync_boxes.dart' show SyncBoxes;
import '../sync_models.dart' show BootstrapReport;
import '../sync_repository.dart' show SyncRepository;
import '../ui/preview_sync_controller.dart' show PreviewSyncController;
import '../ui/sync_ui_contract.dart' show SyncUiController;
import 'production_sync.dart' show ProductionSyncBundle, ProductionSyncConfig;
import 'sync_config_store.dart' show SyncConfigStore, SyncSetupConfig;
import 'sync_setup_controller.dart' show ProductionBundleFactory;

/// Safe reason codes for preview fallback. None carry a secret or exception.
abstract final class PreviewReason {
  static const String flagOff = 'preview_flag_off';
  static const String setupIncomplete = 'preview_setup_incomplete';
  static const String sidecarsUnavailable = 'preview_sidecars_unavailable';
  static const String sidecarsReadOnly = 'preview_sidecars_read_only';
  static const String credentialMissing = 'preview_credential_missing';
  static const String keyringMissing = 'preview_keyring_missing';
  static const String setupError = 'preview_setup_error';
}

class SyncControllerResolution {
  const SyncControllerResolution({
    required this.controller,
    required this.isPreview,
    required this.reason,
    this.bundle,
  });

  final SyncUiController controller;
  final bool isPreview;
  final String reason;
  final ProductionSyncBundle? bundle;
}

/// Called when the user opens the sync page, never by app startup.
class SyncControllerProvider {
  SyncControllerProvider({
    required this.configStore,
    required this.storage,
    required this.repository,
    required this.factory,
    this.baseDir,
    this.clock,
    Future<BootstrapReport> Function({Directory? baseDir})? bootstrap,
    bool Function()? sidecarsReady,
    bool Function()? sidecarsReadOnly,
  }) : _bootstrap = bootstrap ?? SyncRepository.bootstrap,
       _sidecarsReady = sidecarsReady ?? (() => SyncBoxes.isOpen),
       _sidecarsReadOnly = sidecarsReadOnly ?? (() => SyncBoxes.isReadOnly);

  final SyncConfigStore configStore;
  final SecureStorageBackend storage;
  final SyncRepository repository;
  final ProductionBundleFactory factory;
  final Directory? baseDir;
  final DateTime Function()? clock;

  final Future<BootstrapReport> Function({Directory? baseDir}) _bootstrap;
  final bool Function() _sidecarsReady;
  final bool Function() _sidecarsReadOnly;

  Future<SyncControllerResolution> resolve() async {
    try {
      if (!await SyncBoxes.readFlag(baseDir: baseDir)) {
        return _preview(PreviewReason.flagOff);
      }
      final config = await configStore.read();
      if (config == null) return _preview(PreviewReason.setupIncomplete);

      if (!_sidecarsReady()) {
        await _bootstrap(baseDir: baseDir);
      }
      if (!_sidecarsReady()) {
        return _preview(PreviewReason.sidecarsUnavailable);
      }
      if (_sidecarsReadOnly()) {
        return _preview(PreviewReason.sidecarsReadOnly);
      }

      final bundle = factory.create(
        config: _productionConfig(config),
        storage: storage,
        repository: repository,
        clock: clock,
      );
      final hasCredential = (await bundle.auth.current()) != null;
      final hasKeyring = await bundle.keyGate.hasKeyring();
      if (!hasCredential) {
        await bundle.dispose();
        return _preview(PreviewReason.credentialMissing);
      }
      if (!hasKeyring) {
        await bundle.dispose();
        return _preview(PreviewReason.keyringMissing);
      }
      return SyncControllerResolution(
        controller: bundle.controller,
        isPreview: false,
        reason: 'production',
        bundle: bundle,
      );
    } catch (_) {
      return _preview(PreviewReason.setupError);
    }
  }

  static ProductionSyncConfig _productionConfig(SyncSetupConfig config) =>
      ProductionSyncConfig(
        owner: config.owner,
        repo: config.repo,
        branch: config.branch,
        deviceTag: config.deviceTag,
        backupId: config.backupId,
        appVersion: config.appVersion,
        kdfProfile: config.kdfProfile,
        connectMode: config.connectMode,
      );

  static SyncControllerResolution _preview(String reason) =>
      SyncControllerResolution(
        controller: PreviewSyncController(),
        isPreview: true,
        reason: reason,
      );
}

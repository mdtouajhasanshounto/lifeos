/// Backup & Sync পর্দা খোলার একটাই পথ — More পর্দা আর home chip দুটোই
/// এটা ব্যবহার করে, যাতে setup/settings/restore আচরণ দুই জায়গায় এক থাকে।
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../auth/token_store.dart' show FlutterSecureStorageBackend;
import '../sync_repository.dart' show SyncRepository;
import '../wiring/auto_sync_service.dart' show AutoSyncService;
import '../wiring/production_sync.dart' show ProductionSyncBundle;
import '../wiring/restore_controller.dart' show SyncRestoreController;
import '../wiring/sync_config_store.dart' show SyncConfigStore, SyncSetupConfig;
import '../wiring/sync_controller_provider.dart' show SyncControllerProvider;
import '../wiring/sync_setup_controller.dart'
    show DefaultProductionBundleFactory, SyncRepoChange, SyncSetupController;
import 'preview_sync_controller.dart' show PreviewSyncController;
import 'sync_settings_screen.dart' show SyncSettingsScreen;
import 'sync_setup_screen.dart' show SyncSetupScreen;
import 'sync_ui_contract.dart' show SyncUiController;

SyncControllerProvider makeSyncProvider() => SyncControllerProvider(
  configStore: SyncConfigStore(),
  storage: const FlutterSecureStorageBackend(),
  repository: SyncRepository.instance,
  factory: const DefaultProductionBundleFactory(),
);

SyncSetupController makeSyncSetupController() => SyncSetupController(
  configStore: SyncConfigStore(),
  storage: const FlutterSecureStorageBackend(),
  repository: SyncRepository.instance,
  factory: const DefaultProductionBundleFactory(),
);

SyncRestoreController makeSyncRestoreController() => SyncRestoreController(
  configStore: SyncConfigStore(),
  storage: const FlutterSecureStorageBackend(),
  repository: SyncRepository.instance,
  factory: const DefaultProductionBundleFactory(),
);

/// Setup করা থাকলে settings পর্দা, নইলে setup পর্দা খোলে।
Future<void> openBackupSync(BuildContext context) async {
  final resolution = await makeSyncProvider().resolve();
  if (!context.mounted) return;

  if (!resolution.isPreview && resolution.bundle != null) {
    final config = await SyncConfigStore().read();
    if (!context.mounted) return;
    pushSyncSettings(
      context,
      resolution.controller,
      bundle: resolution.bundle,
      repoConfig: config,
    );
    return;
  }

  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (routeContext) => SyncSetupScreen(
        onSubmit: (input) async {
          final bundle = await makeSyncSetupController().setup(input);
          if (!routeContext.mounted) return;
          final config = await SyncConfigStore().read();
          if (!routeContext.mounted) return;
          Navigator.of(routeContext).pop();
          pushSyncSettings(
            context,
            bundle.controller,
            bundle: bundle,
            repoConfig: config,
          );
          unawaited(AutoSyncService.instance.syncNow());
        },
        onRestore: (input, onProgress) async {
          final bundle = await makeSyncRestoreController().restore(
            input,
            onProgress: onProgress,
          );
          if (!routeContext.mounted) return;
          final config = await SyncConfigStore().read();
          if (!routeContext.mounted) return;
          Navigator.of(routeContext).pop();
          pushSyncSettings(
            context,
            bundle.controller,
            bundle: bundle,
            repoConfig: config,
          );
        },
        onPreview: () => pushSyncSettings(context, PreviewSyncController()),
        onBack: () => Navigator.of(routeContext).pop(),
      ),
    ),
  );
}

void pushSyncSettings(
  BuildContext context,
  SyncUiController controller, {
  ProductionSyncBundle? bundle,
  SyncSetupConfig? repoConfig,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _SyncRouteScreen(
        controller: controller,
        bundle: bundle,
        repoConfig: repoConfig,
      ),
    ),
  );
}

/// Owns exactly one sync route so no controller/HTTP client leaks on pop.
/// Repository বদলালে পুরোনো bundle বন্ধ করে নতুন repo-র bundle বসায়।
class _SyncRouteScreen extends StatefulWidget {
  const _SyncRouteScreen({
    required this.controller,
    this.bundle,
    this.repoConfig,
  });

  final SyncUiController controller;
  final ProductionSyncBundle? bundle;
  final SyncSetupConfig? repoConfig;

  @override
  State<_SyncRouteScreen> createState() => _SyncRouteScreenState();
}

class _SyncRouteScreenState extends State<_SyncRouteScreen> {
  late SyncUiController _controller = widget.controller;
  ProductionSyncBundle? _bundle;
  SyncSetupConfig? _repoConfig;

  @override
  void initState() {
    super.initState();
    _bundle = widget.bundle;
    _repoConfig = widget.repoConfig;
  }

  @override
  void dispose() {
    final bundle = _bundle;
    if (bundle != null) {
      unawaited(bundle.dispose());
    } else {
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _changeRepo() async {
    final config = _repoConfig;
    if (config == null || _bundle == null) return;
    final setupController = makeSyncSetupController();
    var changed = false;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => SyncSetupScreen(
          repoEditMode: true,
          initialOwner: config.owner,
          initialRepo: config.repo,
          initialBranch: config.branch,
          initialPrivateRepo: config.privateRepo,
          onSubmit: (_) async {},
          onPreview: () {},
          onTestStoredConnection: setupController.testStoredConnection,
          onSubmitRepoChange:
              ({
                required String owner,
                required String repo,
                required String branch,
                required bool privateRepo,
              }) async {
                final result = await setupController.changeRepoTarget(
                  owner: owner,
                  repo: repo,
                  branch: branch,
                  privateRepo: privateRepo,
                );
                if (result.ok) changed = true;
                return result;
              },
          onBack: () => Navigator.of(routeContext).pop(),
        ),
      ),
    );
    if (!changed || !mounted) return;
    // নতুন repo-র জন্য নতুন bundle; token/keyring একই storage-এই আছে।
    final resolution = await makeSyncProvider().resolve();
    final newConfig = await SyncConfigStore().read();
    if (!mounted) {
      if (resolution.bundle != null) {
        unawaited(resolution.bundle!.dispose());
      }
      return;
    }
    final oldBundle = _bundle;
    setState(() {
      _bundle = resolution.bundle;
      _controller = resolution.controller;
      _repoConfig = newConfig;
    });
    if (oldBundle != null) unawaited(oldBundle.dispose());
    unawaited(AutoSyncService.instance.syncNow());
  }

  @override
  Widget build(BuildContext context) {
    return SyncSettingsScreen(
      controller: _controller,
      bundle: _bundle,
      repoConfig: _repoConfig,
      onChangeRepo: _bundle == null ? null : _changeRepo,
      onBack: () => Navigator.of(context).pop(),
    );
  }
}

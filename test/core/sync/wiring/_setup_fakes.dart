// Fixture-only doubles for onboarding/config wiring tests.
// No real keystore, no GitHub, no Hive, no ambient secret.

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:lifeos/core/sync/auth/token_store.dart';
import 'package:lifeos/core/sync/security/key_derivation.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/wiring/production_sync.dart';
import 'package:lifeos/core/sync/wiring/sync_setup_controller.dart';

import '../security/_fake_crypto.dart';
import '_wiring_fakes.dart';

/// Records every assembled config; never contacts a network or real keystore.
class FakeBundleFactory implements ProductionBundleFactory {
  FakeBundleFactory({required this.storage, this.client});

  final SecureStorageBackend storage;
  final http.Client? client;
  final List<ProductionSyncConfig> configs = <ProductionSyncConfig>[];
  ProductionSyncBundle? last;

  @override
  ProductionSyncBundle create({
    required ProductionSyncConfig config,
    required SecureStorageBackend storage,
    required SyncRepository repository,
    http.Client? client,
    CryptoBackend? crypto,
    DateTime Function()? clock,
  }) {
    configs.add(config);
    last = createProductionSync(
      config: config,
      storage: this.storage,
      repository: repository,
      client: this.client ?? client ?? NoNetworkClient(),
      crypto: crypto ?? FakeCryptoBackend(),
      clock: clock ?? () => DateTime.utc(2026, 11, 30, 12),
    );
    return last!;
  }
}

Future<BootstrapReport> fakeBootstrap({Directory? baseDir}) async =>
    const BootstrapReport(enabled: true, opened: true);

/// A fresh temp directory per test. Callers must call [dispose].
class TempSetupDir {
  TempSetupDir(this.dir);
  final Directory dir;

  static Future<TempSetupDir> create(String label) async {
    final root = Directory.systemTemp;
    final dir = await root.createTemp('lifeos_setup_${label}_');
    return TempSetupDir(dir);
  }

  Future<void> dispose() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

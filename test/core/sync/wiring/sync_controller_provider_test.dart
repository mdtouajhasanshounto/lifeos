import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/sync_boxes.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/ui/preview_sync_controller.dart';
import 'package:lifeos/core/sync/ui/sync_ui_contract.dart';
import 'package:lifeos/core/sync/wiring/sync_config_store.dart';
import 'package:lifeos/core/sync/wiring/sync_controller_provider.dart';
import 'package:lifeos/core/sync/wiring/sync_setup_controller.dart';

import '../security/_fake_crypto.dart';
import '_setup_fakes.dart';
import '_wiring_fakes.dart';

void main() {
  late TempSetupDir temp;
  late MemorySecureStorageBackend storage;
  late NoNetworkClient client;
  late FakeBundleFactory factory;
  late SyncConfigStore configStore;

  setUp(() async {
    temp = await TempSetupDir.create('provider');
    storage = MemorySecureStorageBackend();
    client = NoNetworkClient();
    factory = FakeBundleFactory(storage: storage, client: client);
    configStore = SyncConfigStore(baseDir: temp.dir);
  });

  tearDown(() async {
    await temp.dispose();
    SyncBoxes.resetStateForTesting();
  });

  SyncControllerProvider provider({bool readOnly = false}) =>
      SyncControllerProvider(
        configStore: configStore,
        storage: storage,
        repository: SyncRepository.instance,
        factory: factory,
        baseDir: temp.dir,
        bootstrap: fakeBootstrap,
        sidecarsReady: () => true,
        sidecarsReadOnly: () => readOnly,
      );

  Future<void> completeSetup() async {
    final controller = SyncSetupController(
      configStore: configStore,
      storage: storage,
      repository: SyncRepository.instance,
      factory: factory,
      baseDir: temp.dir,
      client: client,
      crypto: FakeCryptoBackend(),
      bootstrap: fakeBootstrap,
      sidecarsReady: () => true,
    );
    final bundle = await controller.setup(
      const SyncSetupInput(
        owner: 'lifeos-user',
        repo: 'lifeos-backup',
        branch: 'main',
        passphrase: 'correct horse battery staple',
        confirmation: 'correct horse battery staple',
        pat: 'fixture_pat_never_a_real_credential',
        privateRepo: true,
        connectMode: AuthMode.pat,
      ),
    );
    addTearDown(bundle.dispose);
  }

  test('flag off always resolves to preview', () async {
    final resolution = await provider().resolve();
    expect(resolution.isPreview, isTrue);
    expect(resolution.reason, PreviewReason.flagOff);
    expect(resolution.controller, isA<PreviewSyncController>());
  });

  test('enabled flag without config fails closed to preview', () async {
    await SyncBoxes.writeFlag(enabled: true, baseDir: temp.dir);
    final resolution = await provider().resolve();
    expect(resolution.reason, PreviewReason.setupIncomplete);
  });

  test('config without credential fails closed to preview', () async {
    await SyncBoxes.writeFlag(enabled: true, baseDir: temp.dir);
    await configStore.write(
      SyncSetupConfig(
        owner: 'lifeos-user',
        repo: 'lifeos-backup',
        branch: 'main',
        deviceTag: 'dev00001',
        backupId: 'bkp_12345678',
        privateRepo: true,
        connectMode: AuthMode.pat,
      ),
    );
    final resolution = await provider().resolve();
    expect(resolution.reason, PreviewReason.credentialMissing);
  });

  test('complete setup resolves to the production controller', () async {
    await completeSetup();
    final resolution = await provider().resolve();
    expect(resolution.isPreview, isFalse);
    expect(resolution.reason, 'production');
    expect(resolution.bundle, isNotNull);
    expect(resolution.controller.current.phase, SyncUiPhase.idle);
    addTearDown(resolution.bundle!.dispose);
  });

  test('read-only sidecars force preview even when fully configured', () async {
    await completeSetup();
    final resolution = await provider(readOnly: true).resolve();
    expect(resolution.reason, PreviewReason.sidecarsReadOnly);
    expect(resolution.isPreview, isTrue);
  });
}

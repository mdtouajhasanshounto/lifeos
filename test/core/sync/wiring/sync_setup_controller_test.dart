import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/sync_boxes.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/wiring/sync_config_store.dart';
import 'package:lifeos/core/sync/wiring/sync_setup_controller.dart';

import '../security/_fake_crypto.dart';
import '_setup_fakes.dart';
import '_wiring_fakes.dart';

const String _pat = 'fixture_pat_never_a_real_credential';
const String _passphrase = 'correct horse battery staple';

void main() {
  late TempSetupDir temp;
  late MemorySecureStorageBackend storage;
  late NoNetworkClient client;
  late FakeBundleFactory factory;
  late SyncConfigStore configStore;
  late SyncSetupController controller;

  setUp(() async {
    temp = await TempSetupDir.create('setup_controller');
    storage = MemorySecureStorageBackend();
    client = NoNetworkClient();
    factory = FakeBundleFactory(storage: storage, client: client);
    configStore = SyncConfigStore(baseDir: temp.dir);
    controller = SyncSetupController(
      configStore: configStore,
      storage: storage,
      repository: SyncRepository.instance,
      factory: factory,
      baseDir: temp.dir,
      client: client,
      crypto: FakeCryptoBackend(),
      bootstrap: fakeBootstrap,
      sidecarsReady: () => true,
      newDeviceTag: () => 'dev00042',
      newBackupId: () => 'bkp_fixture_12345678',
    );
  });

  tearDown(() async {
    await temp.dispose();
    SyncBoxes.resetStateForTesting();
  });

  SyncSetupInput input({
    String passphrase = _passphrase,
    String confirmation = _passphrase,
  }) => SyncSetupInput(
    owner: 'lifeos-user',
    repo: 'lifeos-backup',
    branch: 'main',
    passphrase: passphrase,
    confirmation: confirmation,
    pat: _pat,
    privateRepo: true,
  );

  test(
    'successful setup stores only keystore/keyring secrets and enables flag',
    () async {
      final bundle = await controller.setup(input());
      addTearDown(bundle.dispose);

      expect(await SyncBoxes.readFlag(baseDir: temp.dir), isTrue);
      final config = await configStore.read();
      expect(config, isNotNull);
      expect(config!.deviceTag, 'dev00042');
      expect(config.backupId, 'bkp_fixture_12345678');
      expect(await bundle.auth.current(), isNotNull);
      expect(await bundle.keyGate.hasKeyring(), isTrue);
      expect(bundle.keyGate.isUnlocked, isTrue);
      expect(client.calls, 0);

      final configFile = File(
        [
          temp.dir.path,
          '.lifeos_sync',
          'config.json',
        ].join(Platform.pathSeparator),
      );
      final raw = await configFile.readAsString();
      expect(raw, isNot(contains(_pat)));
      expect(raw, isNot(contains(_passphrase)));
    },
  );

  test(
    'wrong confirmation rolls back flag, config, credential and keyring',
    () async {
      await expectLater(
        controller.setup(input(confirmation: 'a different passphrase')),
        throwsA(isA<SyncException>()),
      );

      expect(await SyncBoxes.readFlag(baseDir: temp.dir), isFalse);
      expect(await configStore.read(), isNull);
      expect(storage.values, isEmpty);
      expect(client.calls, 0);
    },
  );

  test('invalid owner fails before any secret is stored', () async {
    final invalid = SyncSetupInput(
      owner: 'bad owner',
      repo: 'repo',
      branch: 'main',
      passphrase: _passphrase,
      confirmation: _passphrase,
      pat: _pat,
      privateRepo: true,
    );
    await expectLater(
      controller.setup(invalid),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.invalidState,
        ),
      ),
    );
    expect(storage.values, isEmpty);
    expect(await SyncBoxes.readFlag(baseDir: temp.dir), isFalse);
  });

  test('transient input never renders a secret', () {
    expect(input().toString(), isNot(contains(_pat)));
    expect(input().toString(), isNot(contains(_passphrase)));
  });
}

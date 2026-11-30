import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/sync_boxes.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/ui/sync_ui_contract.dart';
import 'package:lifeos/core/sync/wiring/production_sync.dart';

import '../security/_fake_crypto.dart';
import '_wiring_fakes.dart';

final DateTime fixedClock = DateTime.utc(2026, 11, 14, 12);

ProductionSyncConfig testConfig({
  String owner = 'lifeos-user',
  String repo = 'lifeos-backup',
  String branch = 'main',
  String deviceTag = fixtureDeviceTag,
  String backupId = fixtureBackupId,
}) => ProductionSyncConfig(
  owner: owner,
  repo: repo,
  branch: branch,
  deviceTag: deviceTag,
  backupId: backupId,
  appVersion: 'fixture+1',
  apiBase: Uri.parse('https://fixture.invalid/'),
);

void main() {
  late MemorySecureStorageBackend storage;
  late NoNetworkClient client;

  setUp(() {
    storage = MemorySecureStorageBackend();
    client = NoNetworkClient();
  });

  ProductionSyncBundle create([ProductionSyncConfig? config]) =>
      createProductionSync(
        config: config ?? testConfig(),
        storage: storage,
        repository: SyncRepository.instance,
        crypto: FakeCryptoBackend(),
        client: client,
        clock: () => fixedClock,
      );

  test('invalid config fails closed before keystore or network access', () {
    final invalid = <ProductionSyncConfig>[
      testConfig(owner: 'bad owner'),
      testConfig(repo: '../escape'),
      testConfig(branch: 'bad/branch'),
      testConfig(deviceTag: 'short'),
      testConfig(backupId: 'short'),
    ];

    for (final config in invalid) {
      expect(
        () => create(config),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.invalidState,
          ),
        ),
      );
    }
    expect(storage.values, isEmpty);
    expect(client.calls, 0);
  });

  test(
    'construction assembles parts without reading secrets or using network',
    () async {
      final bundle = create();
      addTearDown(bundle.dispose);

      expect(bundle.keyGate.isUnlocked, isFalse);
      expect(bundle.keyGate.current(), isNull);
      expect(bundle.controller.current.phase, SyncUiPhase.idle);
      expect(storage.values, isEmpty);
      expect(client.calls, 0);
      expect(await bundle.keyGate.hasKeyring(), isFalse);
    },
  );

  test(
    'disabled flag blocks connect and backup before auth or transport',
    () async {
      expect(SyncBoxes.isOpen, isFalse);
      final bundle = create();
      final states = <SyncUiState>[];
      final subscription = bundle.controller.states.listen(states.add);
      addTearDown(() async {
        await subscription.cancel();
        await bundle.dispose();
      });

      await bundle.controller.connect();

      expect(bundle.controller.current.phase, SyncUiPhase.blocked);
      expect(
        bundle.controller.current.errorCode,
        SyncErrorCodes.notInitialized,
      );

      await bundle.controller.startBackup();

      expect(bundle.controller.current.phase, SyncUiPhase.blocked);
      expect(storage.values, isEmpty);
      expect(client.calls, 0);
    },
  );

  test('disposal closes controller and never touches the network', () async {
    final bundle = create();
    var done = false;
    final subscription = bundle.controller.states.listen(
      (_) {},
      onDone: () => done = true,
    );

    await bundle.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(done, isTrue);

    await subscription.cancel();
    expect(client.calls, 0);
    expect(storage.values, isEmpty);
  });
}

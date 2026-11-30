import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/security/kdf_profiles.dart';
import 'package:lifeos/core/sync/wiring/sync_config_store.dart';

import '_setup_fakes.dart';

SyncSetupConfig fixtureConfig() => SyncSetupConfig(
  owner: 'lifeos-user',
  repo: 'lifeos-backup',
  branch: 'main',
  deviceTag: 'dev00001',
  backupId: 'bkp_12345678-a1b2-c3d4-e5f6',
  privateRepo: true,
  connectMode: AuthMode.pat,
  kdfProfile: KdfProfile.lowRam,
);

void main() {
  late TempSetupDir temp;
  late SyncConfigStore store;

  setUp(() async {
    temp = await TempSetupDir.create('config');
    store = SyncConfigStore(baseDir: temp.dir);
  });
  tearDown(() async => temp.dispose());

  test('round-trips public config without any secret field', () async {
    final config = fixtureConfig();
    await store.write(config);

    final restored = await store.read();
    expect(restored, isNotNull);
    expect(restored!.owner, config.owner);
    expect(restored.repo, config.repo);
    expect(restored.branch, config.branch);
    expect(restored.deviceTag, config.deviceTag);
    expect(restored.backupId, config.backupId);
    expect(restored.privateRepo, isTrue);
    expect(restored.connectMode, AuthMode.pat);
    expect(restored.kdfProfile.id, KdfProfile.lowRam.id);

    final file = File(
      [
        temp.dir.path,
        '.lifeos_sync',
        'config.json',
      ].join(Platform.pathSeparator),
    );
    final raw = await file.readAsString();
    final map = jsonDecode(raw) as Map;
    expect(map.keys, isNot(contains('pat')));
    expect(map.keys, isNot(contains('passphrase')));
    expect(map.keys, isNot(contains('token')));
    expect(raw, isNot(contains('ghp_')));
    expect(config.toString(), isNot(contains('ghp_')));
  });

  test('missing, corrupt, partial and future schemas read as absent', () async {
    expect(await store.read(), isNull);

    final file = File(
      [
        temp.dir.path,
        '.lifeos_sync',
        'config.json',
      ].join(Platform.pathSeparator),
    );
    await file.parent.create(recursive: true);

    await file.writeAsString('{not json');
    expect(await store.read(), isNull);

    await file.writeAsString(jsonEncode(<String, Object?>{'v': 999}));
    expect(await store.read(), isNull);

    await file.writeAsString(
      jsonEncode(<String, Object?>{
        'v': 1,
        'owner': 'owner with space',
        'repo': 'repo',
        'branch': 'main',
        'deviceTag': 'dev00001',
        'backupId': 'bkp_12345678',
        'privateRepo': true,
        'connectMode': 'pat',
        'kdfProfile': KdfProfile.defaultProfile.id,
        'appVersion': '1',
      }),
    );
    expect(await store.read(), isNull);
  });

  test('clear removes the config file only', () async {
    await store.write(fixtureConfig());
    await store.clear();
    expect(await store.read(), isNull);
    final flag = File(
      [
        temp.dir.path,
        '.lifeos_sync',
        'foundation.json',
      ].join(Platform.pathSeparator),
    );
    expect(await flag.exists(), isFalse);
  });
}

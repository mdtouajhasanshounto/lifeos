/// Backup & Sync completion tests: qr/nova round-trip, notes_media
/// metadata, settings AI keys, remembered unlock, offline→online auto
/// sync, media chunk resume, Bangla setup validation/connection test.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:lifeos/core/sync/download/download_models.dart';
import 'package:lifeos/core/sync/media/media_hasher.dart';
import 'package:lifeos/core/sync/media/media_index.dart';
import 'package:lifeos/core/sync/media/media_manager.dart';
import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/scheduling/connectivity_monitor.dart';
import 'package:lifeos/core/sync/scheduling/sync_scheduler.dart';
import 'package:lifeos/core/sync/security/key_store.dart';
import 'package:lifeos/core/sync/serialization/backup_serializer.dart';
import 'package:lifeos/core/sync/serialization/modules/history.dart';
import 'package:lifeos/core/sync/serialization/modules/notes.dart'
    show decodeNotesMediaRecord;
import 'package:lifeos/core/sync/sync_boxes.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/ui/sync_setup_screen.dart';
import 'package:lifeos/core/sync/ui/sync_theme_ui.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/core/sync/wiring/auto_sync_service.dart';
import 'package:lifeos/core/sync/wiring/hive_download_target.dart';
import 'package:lifeos/core/sync/wiring/passphrase_upload_key_gate.dart';
import 'package:lifeos/core/sync/wiring/remembered_unlock_store.dart';
import 'package:lifeos/core/sync/wiring/secure_keyring_store.dart';
import 'package:lifeos/core/sync/wiring/sync_messages_bn.dart';

import 'media/_media_fakes.dart';
import 'scheduling/_scheduling_fakes.dart';
import 'security/_fake_crypto.dart';
import 'wiring/_wiring_fakes.dart';

late Directory tempDir;

Future<void> initHive() async {
  tempDir = await Directory.systemTemp.createTemp('lifeos_backup_sync_');
  Hive.init(tempDir.path);
}

Future<void> closeAndDelete() async {
  await Hive.close();
  SyncBoxes.resetStateForTesting();
  try {
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  } catch (_) {}
}

RecordSnapshot snapshotOf({
  required String from,
  required String box,
  required Map<String, Object?> data,
  String hash = 'sha256:test',
  int rev = 1,
}) => RecordSnapshot(
  from: from,
  key: 'new|test',
  rev: rev,
  hash: hash,
  deleted: false,
  lastEditedAt: 0,
  dirty: false,
  exists: true,
  value: <String, Object?>{'box': box, 'data': data, 'media': const []},
);

void main() {
  group('qr/nova history + settings AI + notes_media metadata', () {
    setUp(initHive);
    tearDown(closeAndDelete);

    test('boxes are syncable, registered and not privacy-excluded', () {
      for (final box in ['qr_history', 'nova_history', 'notes_media']) {
        expect(SyncModules.syncableBoxes, contains(box));
        expect(SyncModules.localOnly, isNot(contains(box)));
        expect(PrivacyPolicy.excludedBoxes, isNot(contains(box)));
        expect(ModuleRegistry.specOf(box)?.isExportable, isTrue);
      }
      // clipboard/cache/learned fixes বাদই থাকে।
      for (final box in [
        'clipboard',
        'content_data',
        'content_meta',
        'learned_fixes',
      ]) {
        expect(PrivacyPolicy.excludedBoxes, contains(box));
      }
      expect(ModuleRegistry.unregisteredSyncableBoxes, isEmpty);
    });

    test('qr + nova + ai settings serialize with allowlists only', () async {
      final qr = await Hive.openBox<dynamic>('qr_history');
      final nova = await Hive.openBox<dynamic>('nova_history');
      final settings = await Hive.openBox<dynamic>('settings');
      await qr.add({
        'text': 'https://example.com/?token=secret',
        'time': '2026-12-01T10:00:00.000',
        'internal': 'must-not-leak',
      });
      await nova.add({
        'id': '1730000000000',
        'category': 'algebra',
        'expr': '2+2',
        'result': '4',
        'unit': null,
        'steps': ['2+2=4'],
        'at': '2026-12-01T11:00:00.000',
        'debug': 'must-not-leak',
      });
      await settings.put('ai_online_enabled', true);
      await settings.put('ai_provider', 'gemini');
      await settings.put('last_clipboard_text', 'secret clipboard');

      final snapshot = BackupSerializer(deviceTag: 'dev00001').serialize(
        boxes: const ['qr_history', 'nova_history', 'settings'],
        now: DateTime.utc(2026, 12, 18),
      );
      expect(snapshot.ok, isTrue);
      final json = snapshot.toCanonicalJson();
      expect(json.contains('must-not-leak'), isFalse);
      expect(json.contains('secret clipboard'), isFalse);
      expect(json.contains('ai_online_enabled'), isTrue);
      expect(json.contains('ai_provider'), isTrue);
      expect(json.contains('gemini'), isTrue);

      final envelopes = [
        for (final module in snapshot.modules.values)
          for (final shard in module.shards)
            for (final record in shard.records) record.envelope,
      ];
      final qrRecord = envelopes.singleWhere((e) => e.box == 'qr_history');
      expect(qrRecord.data.keys, unorderedEquals(['text', 'time']));
      expect(
        qrRecord.id,
        qrHistoryRecordId(
          text: 'https://example.com/?token=secret',
          time: '2026-12-01T10:00:00.000',
        ),
      );
      final novaRecord = envelopes.singleWhere((e) => e.box == 'nova_history');
      expect(
        novaRecord.data.keys,
        unorderedEquals(['id', 'category', 'expr', 'result', 'steps', 'at']),
      );
    });

    test('qr/nova round-trip through the Hive download target', () async {
      await Hive.openBox<dynamic>('qr_history');
      await Hive.openBox<dynamic>('nova_history');
      await Hive.openBox<dynamic>('settings');
      await SyncBoxes.openAll();
      final target = HiveDownloadTarget();

      final qrData = <String, Object?>{
        'text': 'WIFI:S:Home;;',
        'time': '2026-12-02T09:30:00.000',
      };
      final qrId = qrHistoryRecordId(
        text: qrData['text'] as String,
        time: qrData['time'] as String,
      );
      await target.put(
        'history',
        await target.nextKey('history'),
        snapshotOf(from: qrId, box: 'qr_history', data: qrData),
      );
      final novaData = <String, Object?>{
        'id': '42',
        'category': 'physics',
        'expr': 'v=u+at',
        'result': '10',
        'unit': 'm/s',
        'steps': ['u=0', 'at=10'],
        'at': '2026-12-02T10:00:00.000',
      };
      await target.put(
        'history',
        await target.nextKey('history'),
        snapshotOf(from: '42', box: 'nova_history', data: novaData),
      );
      await target.put(
        'settings',
        await target.nextKey('settings'),
        snapshotOf(
          from: 'settings:ai_provider',
          box: 'settings',
          data: {'key': 'ai_provider', 'value': 'openai'},
        ),
      );

      final qrBox = Hive.box<dynamic>('qr_history');
      expect(qrBox.length, 1);
      expect(decodeQrHistoryRecord(qrBox.values.single as Map), qrData);
      // একই record আবার এলে duplicate হয় না (identity index)।
      final againKey = await target.localKeyOf('history', qrId);
      expect(againKey, isNotNull);
      await target.put(
        'history',
        againKey!,
        snapshotOf(from: qrId, box: 'qr_history', data: qrData, rev: 2),
      );
      expect(qrBox.length, 1);

      final novaBox = Hive.box<dynamic>('nova_history');
      expect(novaBox.length, 1);
      final restored = decodeNovaHistoryRecord(novaBox.values.single as Map);
      expect(restored?['expr'], 'v=u+at');
      expect(restored?['steps'], ['u=0', 'at=10']);
      expect(Hive.box<dynamic>('settings').get('ai_provider'), 'openai');
    });

    test('notes_media metadata round-trips without local path', () async {
      final media = await Hive.openBox<dynamic>('notes_media');
      final sha = 'b' * 64;
      await media.put('n1', [
        {'type': 'image', 'path': '/data/user/0/app/photo.jpg', 'sha256': sha},
      ]);
      final snapshot = BackupSerializer(deviceTag: 'dev00001').serialize(
        boxes: const ['notes_media'],
        now: DateTime.utc(2026, 12, 18),
      );
      expect(snapshot.ok, isTrue);
      expect(snapshot.toCanonicalJson().contains('/data/user'), isFalse);
      final envelope =
          snapshot.modules['notes']!.shards.single.records.single.envelope;
      final decoded = decodeNotesMediaRecord(
        envelope.data,
        pathForItem: (item) => '/new/phone/${item['sha256']}.jpg',
      );
      expect(decoded.single['type'], 'image');
      expect(decoded.single['path'], '/new/phone/$sha.jpg');
      expect(decoded.single['sha256'], sha);
    });
  });

  group('remembered unlock (opt-in)', () {
    test(
      'remember → lock → unlockRemembered; forget → needs passphrase',
      () async {
        final backend = MemorySecureStorageBackend();
        final gate = PassphraseUploadKeyGate(
          keyStore: KeyStore(
            backend: FakeCryptoBackend(),
            probe: const FakeMemoryProbe(),
          ),
          keyringStore: SecureKeyringStore(backend: backend),
          rememberedStore: RememberedUnlockStore(backend: backend),
        );
        await gate.setup(
          passphrase: fixturePassphrase,
          confirmation: fixturePassphrase,
          backupId: fixtureBackupId,
        );
        expect(await gate.isRemembered, isFalse);
        gate.lock();
        expect(await gate.unlockRemembered(), isFalse);

        await gate.unlock(fixturePassphrase);
        await gate.rememberCurrentUnlock();
        expect(await gate.isRemembered, isTrue);
        gate.lock();
        expect(await gate.unlockRemembered(), isTrue);
        expect(gate.isUnlocked, isTrue);

        await gate.forgetRememberedUnlock();
        gate.lock();
        expect(await gate.isRemembered, isFalse);
        expect(await gate.unlockRemembered(), isFalse);
        expect(gate.isUnlocked, isFalse);
      },
    );

    test('foreign remembered key fails closed', () async {
      final backend = MemorySecureStorageBackend();
      final store = RememberedUnlockStore(backend: backend);
      final gate = PassphraseUploadKeyGate(
        keyStore: KeyStore(
          backend: FakeCryptoBackend(),
          probe: const FakeMemoryProbe(),
        ),
        keyringStore: SecureKeyringStore(backend: backend),
        rememberedStore: store,
      );
      await gate.setup(
        passphrase: fixturePassphrase,
        confirmation: fixturePassphrase,
        backupId: fixtureBackupId,
      );
      gate.lock();
      await store.write(List<int>.filled(32, 9));
      expect(await gate.unlockRemembered(), isFalse);
      expect(gate.isUnlocked, isFalse);
    });
  });

  group('offline queue → online auto sync', () {
    test('offline tick skips, connectivity restored runs the cycle', () async {
      final connectivity = FakeConnectivityProvider(offlineSnapshot());
      final cycle = RecordingCyclePort();
      final scheduler = SyncScheduler(
        cycle: cycle,
        connectivity: ConnectivityMonitor(
          provider: connectivity,
          clock: () => DateTime.utc(2026, 12, 18),
        ),
        readDeviceGuards: () async => healthyDevice(),
        policy: const DefaultSyncPolicy(),
        clock: FakeSchedulerClock(DateTime.utc(2026, 12, 18)),
        stateStore: InMemorySchedulerStateStore(),
      );

      final offline = await scheduler.tick();
      expect(offline.outcome, SyncCycleOutcome.skipped);
      expect(cycle.calls, 0);

      connectivity.emit(onlineSnapshot());
      final restored = await scheduler.onConnectivityRestored();
      expect(restored.outcome, SyncCycleOutcome.ran);
      expect(cycle.calls, 1);
      expect(cycle.triggers, [SyncTrigger.connectivityRestored]);
      connectivity.close();
    });

    test(
      'DNS connectivity provider reports offline/online via lookup',
      () async {
        var online = false;
        final provider = DnsConnectivityProvider(
          lookup: (host) async => online
              ? [InternetAddress('140.82.121.6')]
              : throw const SocketException('no dns'),
        );
        expect((await provider.sample()).isOnline, isFalse);
        online = true;
        expect((await provider.sample()).isOnline, isTrue);
        provider.dispose();
      },
    );
  });

  group('media chunk + resume', () {
    test('interrupted chunked upload resumes from missing parts', () async {
      final base = await Directory.systemTemp.createTemp('lifeos-chunk-');
      addTearDown(() async {
        try {
          await base.delete(recursive: true);
        } catch (_) {}
      });
      final root = '${base.path}/lifeos_media';
      final bytes = Uint8List.fromList(
        List<int>.generate(25, (i) => i * 7 % 256),
      );
      final digest = await const MediaHasher().hashBytes(bytes);
      final index = MediaIndex();
      const files = IoMediaFilePort();
      final durable = MediaPaths.durablePath(
        root,
        sha: digest.sha256,
        ext: 'mp4',
      );
      await files.writeBytes(durable, bytes);
      index.register(
        MediaIndexEntry(
          sha256: digest.sha256,
          bytes: bytes.length,
          mime: 'video/mp4',
          ext: 'mp4',
          durablePath: durable,
          remotePath: MediaPaths.remoteBlobPath(digest.sha256),
        ),
      );
      final remote = FakeRemotePort()..failAfterPublishes = 1;
      MediaManager build() => MediaManager(
        root: root,
        index: index,
        files: files,
        remote: remote,
        encrypt: (plaintext, path) async => fakeEncrypt(plaintext, path),
        decrypt: fakeDecrypt,
        enabled: true,
        chunkBytes: 10, // 25 bytes → 3 parts
      );

      final first = await build().upload();
      expect(first.failed, 1);
      expect(first.uploadedParts, 1);

      remote.failAfterPublishes = null;
      final second = await build().upload();
      expect(second.failed, 0);
      expect(second.uploaded, 1);
      expect(second.resumedParts, 1); // প্রথম part আবার পাঠায়নি
      expect(second.uploadedParts, 2);
      expect(index.bySha(digest.sha256)!.parts, 3);

      // Chunked restore: নতুন index, একই remote → পুরো ফাইল ফিরে আসে।
      final freshIndex = MediaIndex();
      final restoreRoot = '${base.path}/restore_media';
      final restorer = MediaManager(
        root: restoreRoot,
        index: freshIndex,
        files: files,
        remote: remote,
        encrypt: (plaintext, path) async => fakeEncrypt(plaintext, path),
        decrypt: fakeDecrypt,
        enabled: true,
        chunkBytes: 10,
      );
      final report = await restorer.restore([digest.sha256]);
      expect(report.downloaded, 1);
      final restoredPath = freshIndex.bySha(digest.sha256)!.durablePath;
      expect(await File(restoredPath).readAsBytes(), bytes);
    });
  });

  group('Bangla setup validation + connection test', () {
    test('validation messages are Bangla and specific', () {
      expect(
        validateSetupInputBn(
          owner: '',
          repo: 'r',
          branch: 'main',
          pat: 'x',
          passphrase: 'long-enough-pass',
          confirmation: 'long-enough-pass',
          understood: true,
        ),
        contains('GitHub username'),
      );
      expect(
        validateSetupInputBn(
          owner: 'me',
          repo: 'r',
          branch: 'main',
          pat: 'x',
          passphrase: 'short',
          confirmation: 'short',
          understood: true,
        ),
        contains('১২ অক্ষর'),
      );
      expect(
        validateSetupInputBn(
          owner: 'me',
          repo: 'r',
          branch: 'main',
          pat: 'x',
          passphrase: 'long-enough-pass',
          confirmation: 'different-pass-1',
          understood: true,
        ),
        contains('মিলছে না'),
      );
      expect(
        validateSetupInputBn(
          owner: 'me',
          repo: 'lifeos-backup',
          branch: 'main',
          pat: 'ghp_fixture',
          passphrase: 'long-enough-pass',
          confirmation: 'long-enough-pass',
          understood: true,
        ),
        isNull,
      );
      expect(banglaSyncError('wrong_passphrase'), contains('Passphrase'));
      expect(banglaSyncError('transport_network'), contains('ইন্টারনেট'));
    });

    test('connection test ok / not-found / bad token in Bangla', () async {
      http.Client fakeClient(int status) => http_testing.MockClient(
        (request) async => http.Response(
          jsonEncode({
            'ref': 'refs/heads/main',
            'object': {'sha': 'a' * 40, 'type': 'commit'},
            'private': true,
            'permissions': {'push': true, 'pull': true},
            'message': 'fixture',
          }),
          status,
          headers: {'content-type': 'application/json'},
        ),
      );

      final ok = await testGitHubConnection(
        owner: 'me',
        repo: 'lifeos-backup',
        branch: 'main',
        pat: 'ghp_fixture',
        client: fakeClient(200),
      );
      expect(ok.ok, isTrue);
      expect(ok.messageBn, contains('সংযোগ ঠিক আছে'));

      final missing = await testGitHubConnection(
        owner: 'me',
        repo: 'nope',
        branch: 'main',
        pat: 'ghp_fixture',
        client: fakeClient(404),
      );
      expect(missing.ok, isFalse);
      expect(missing.messageBn, contains('খুঁজে পাওয়া যাচ্ছে না'));

      final badToken = await testGitHubConnection(
        owner: 'me',
        repo: 'lifeos-backup',
        branch: 'main',
        pat: 'ghp_bad',
        client: fakeClient(401),
      );
      expect(badToken.ok, isFalse);
      expect(badToken.messageBn, contains('token'));
    });
  });

  group('setup screen (খাতা ধাপ)', () {
    testWidgets('steps, passphrase warning, test button, light radius', (
      tester,
    ) async {
      var tested = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AppColors.glass),
          home: SyncSetupScreen(
            onSubmit: (_) async {},
            onRestore: (_, _) async {},
            onPreview: () {},
            onTestConnection:
                ({
                  required owner,
                  required repo,
                  required branch,
                  required pat,
                }) async {
                  tested = true;
                  return const ConnectionTestResult(
                    ok: true,
                    messageBn: 'সংযোগ ঠিক আছে ✓',
                  );
                },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('ধাপ ১'), findsOneWidget);
      expect(find.textContaining('Private repository'), findsWidgets);
      expect(find.textContaining('Developer settings'), findsOneWidget);
      expect(find.textContaining('হারিয়ে গেলে'), findsOneWidget);
      expect(find.text('এই ফোনে unlock মনে রাখো'), findsOneWidget);

      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'GitHub username (owner)',
      );
      await tester.enterText(field, 'me');
      await tester.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Repository-র নাম',
        ),
        'lifeos-backup',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.labelText == 'GitHub token (PAT)',
        ),
        'ghp_fixture',
      );
      final testButton = find.widgetWithText(
        SyncButton,
        'সংযোগ পরীক্ষা করুন',
      );
      await tester.ensureVisible(testButton);
      await tester.pumpAndSettle();
      tester.widget<SyncButton>(testButton).onPressed?.call();
      await tester.pumpAndSettle();
      expect(tested, isTrue);
      expect(find.textContaining('সংযোগ ঠিক আছে'), findsOneWidget);
    });
  });
}

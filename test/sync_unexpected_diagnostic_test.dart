/// sync_unexpected নির্ণয়: আসল-ধাঁচের বড় data দিয়ে প্রথম backup,
/// shard byte-split, ধাপ+exception diagnostic, GitHub path blob পড়া।
/// আসল GitHub-এ কোনো অনুরোধ যায় না — সব mock।
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' show MockClient;
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/security/encryption_service.dart';
import 'package:lifeos/core/sync/serialization/backup_serializer.dart'
    show BackupSnapshot;
import 'package:lifeos/core/sync/security/key_store.dart';
import 'package:lifeos/core/sync/sync_boxes.dart';
import 'package:lifeos/core/sync/sync_coordinator.dart';
import 'package:lifeos/core/sync/sync_diagnostics.dart';
import 'package:lifeos/core/sync/sync_engine.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/transport/github_transport.dart';
import 'package:lifeos/core/sync/transport/remote_transport.dart';
import 'package:lifeos/core/sync/wiring/hive_backup_snapshot_source.dart';
import 'package:lifeos/core/sync/wiring/sync_messages_bn.dart';
import 'package:lifeos/models/note.dart';

import 'core/sync/security/_fake_crypto.dart';
import 'core/sync/upload/_upload_helpers.dart';

void main() {
  group('আসল-ধাঁচের বড় data প্রথম backup', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('lifeos_big_sync_');
      Hive.init(tempDir.path);
      if (!Hive.isAdapterRegistered(1)) {
        Hive.registerAdapter(NoteAdapter());
      }
      SyncBoxes.resetStateForTesting();
      SyncDiagnostics.clear();
    });

    tearDown(() async {
      await Hive.close();
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    test('বড় নোটের module byte ধরে shard ভাগ হয়ে generation 1 ওঠে', () async {
      // Production-এর মতো typed box।
      final notes = await Hive.openBox<Note>('notes');
      final noteMeta = await Hive.openBox<dynamic>('note_meta');
      final salah = await Hive.openBox<dynamic>('salah_log');
      final expenses = await Hive.openBox<dynamic>('expenses');
      final settings = await Hive.openBox<dynamic>('settings');
      await SyncBoxes.openAll();

      final bigContent = 'আলহামদুলিল্লাহ। ' * 700; // ~১৪KB করে
      for (var i = 0; i < 150; i++) {
        await notes.put(
          i,
          Note(
            id: 'note-$i',
            title: 'নোট $i',
            content: bigContent,
            createdAt: DateTime.utc(2026, 1, 1),
            updatedAt: DateTime.utc(2026, 12, 1),
            tags: const ['script'],
          ),
        );
        await noteMeta.put('note-$i', <String, Object?>{
          'scriptSerial': i + 1,
          'scriptDone': i.isEven,
        });
      }
      for (var i = 0; i < 400; i++) {
        await salah.put('2025-${(i % 12) + 1}-${(i % 28) + 1}-$i', {
          'fajr': true,
          'dhuhr': i.isEven,
          'asr': true,
          'maghrib': true,
          'isha': false,
        });
      }
      for (var i = 0; i < 600; i++) {
        await expenses.put(i, <String, Object?>{
          'id': 'exp-$i',
          'title': 'বাজার $i',
          'amount': 100.0 + i,
          'category': 'food',
          'date': '2026-12-01T00:00:00.000Z',
          'isIncome': false,
        });
      }
      await settings.put('user_name', 'SHANTO');
      await settings.put('design_pack', 'dot');

      final crypto = FakeCryptoBackend();
      final material =
          await KeyStore(backend: crypto, probe: const FakeMemoryProbe()).setup(
            passphrase: fixturePassphrase,
            confirmation: fixturePassphrase,
            now: fixtureNow,
          );
      final transport = MemoryRemoteTransport();
      // Repo-তে First.md commit আছে, manifest নেই।
      transport.refSha = 'a' * 40;
      transport.commits['a' * 40] = RemoteCommitSnapshot(
        sha: 'a' * 40,
        treeSha: 'b' * 40,
        parentShas: const <String>[],
        messageLength: 8,
      );
      final engine = SyncWriteEngine(
        snapshots: HiveBackupSnapshotSource(deviceTag: fixtureDeviceTag),
        transport: transport,
        encryption: EncryptionService(backend: crypto),
        keys: StaticUploadKeyGate(
          UploadKeyMaterial(
            keyring: material.keyring,
            masterKey: material.masterKey,
          ),
        ),
        metadata: SyncRepositoryMetadataPort(
          repository: SyncRepository.instance,
        ),
        deviceTag: fixtureDeviceTag,
        backupId: fixtureBackupId,
        clock: () => fixtureNow,
      );

      final report = await engine.run();
      expect(report.ok, isTrue);
      expect(report.generation, 1);
      expect(report.verified, isTrue);
      expect(report.records, greaterThan(1200));
      // Notes module একাধিক shard-এ ভাগ হয়েছে (আগে এক shard-এ
      // 512KB ছাড়িয়ে payload_too_large হতো)।
      final noteShards = transport.blobsByPath.keys
          .where((path) => path.contains('/notes/shard-'))
          .length;
      expect(noteShards, greaterThan(1), reason: 'byte-split shard');
      expect(
        transport.blobsByPath.keys.any(
          (path) => path.endsWith('/manifest.json'),
        ),
        isTrue,
      );

      // দ্বিতীয় run: পরিবর্তন নেই, আবার সব ওঠে না।
      final second = await engine.run();
      expect(second.changesDetected, 0);
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('diagnostic', () {
    test('অজানা exception ধাপ + ধরনসহ sync_unexpected হয়', () async {
      final snapshot = defaultSnapshot();
      final harness = await buildHarness(snapshot: snapshot);
      seedDefault(snapshot, harness.metadata);
      final broken = SyncWriteEngine(
        snapshots: _ThrowingSource(StateError('boom')),
        transport: harness.transport,
        encryption: EncryptionService(backend: harness.crypto),
        keys: StaticUploadKeyGate(harness.keys),
        metadata: harness.metadata,
        deviceTag: fixtureDeviceTag,
        backupId: fixtureBackupId,
        clock: () => fixtureNow,
      );
      await expectLater(
        broken.run(),
        throwsA(
          isA<SyncException>()
              .having((e) => e.code, 'code', SyncErrorCodes.unexpected)
              .having((e) => e.details?['stage'], 'stage', 'snapshot')
              .having((e) => e.details?['causeType'], 'cause', 'StateError'),
        ),
      );
      final message = banglaSyncError(SyncErrorCodes.unexpected);
      expect(message, contains('ফোনের data পড়া'));
      expect(message, contains('StateError'));
      expect(SyncDiagnostics.last?.copyText, contains('stage: snapshot'));
    });

    test('banglaSyncError অন্য code-এর diagnostic জোড়ে না', () {
      SyncDiagnostics.record(
        stage: 'verify',
        code: SyncErrorCodes.unexpected,
        error: StateError('x'),
      );
      expect(
        banglaSyncError(SyncErrorCodes.transportNetwork),
        isNot(contains('StateError')),
      );
    });
  });

  group('GitHub path blob', () {
    test('tree থেকে git SHA-1 ধরে blob পড়ে, sha256 দিয়ে নয়', () async {
      final gitSha = 'c' * 40;
      final treeSha = 'd' * 40;
      final commitSha = 'e' * 40;
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        http.Response json(Object body) => http.Response(
          jsonEncode(body),
          200,
          headers: const {'content-type': 'application/json'},
        );
        if (request.url.path.endsWith('/git/ref/heads/main')) {
          return json({
            'ref': 'refs/heads/main',
            'object': {'sha': commitSha, 'type': 'commit'},
          });
        }
        if (request.url.path.endsWith('/git/commits/$commitSha')) {
          return json({
            'sha': commitSha,
            'tree': {'sha': treeSha},
            'parents': <Object?>[],
            'message': 'lifeos',
          });
        }
        if (request.url.path.endsWith('/git/trees/$treeSha')) {
          return json({
            'sha': treeSha,
            'truncated': false,
            'tree': [
              {
                'path': 'lifeos/data/notes/shard-00.json.enc',
                'mode': '100644',
                'type': 'blob',
                'sha': gitSha,
                'size': 3,
              },
            ],
          });
        }
        if (request.url.path.endsWith('/git/blobs/$gitSha')) {
          return json({
            'sha': gitSha,
            'encoding': 'base64',
            'content': base64.encode([1, 2, 3]),
            'size': 3,
          });
        }
        return http.Response('{"message":"not found"}', 404);
      });
      final transport = GitHubTransport(
        owner: 'mdtouajhasanshounto',
        repo: 'Lifeos-backup',
        sessionProvider: () async => AuthSession(
          providerId: 'pat',
          credential: const AuthCredential(
            token: 'fixture_token_not_real',
            mode: AuthMode.pat,
            scopes: <String>{'repo', 'read:user'},
          ),
          connectedAt: DateTime.utc(2026, 12, 20),
        ),
        client: client,
        apiBase: Uri.parse('https://api.example.test/'),
      );
      final blob = await transport.readBlobByPath(
        'lifeos/data/notes/shard-00.json.enc',
        expectedSha256: 'f' * 64,
      );
      expect(blob.bytes, [1, 2, 3]);
      expect(blob.sha, gitSha);
      expect(paths.any((path) => path.contains('f' * 64)), isFalse);
      transport.dispose();
    });
  });
}

class _ThrowingSource implements BackupSnapshotSource {
  _ThrowingSource(this.error);
  final Object error;
  @override
  BackupSnapshot serialize({Iterable<String>? boxes, DateTime? now}) =>
      throw error;
}

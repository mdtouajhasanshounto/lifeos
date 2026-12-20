// Fixture-only Phase 10 tests. Nothing here opens Hive, Git, a network socket
// or a real credential store.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/download/download_models.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_download_helpers.dart';

void main() {
  group('SyncDownloadEngine', () {
    test('প্রথম sync: manifest না থাকলে খালি remote, ব্যর্থ নয়', () async {
      final fixture = await buildFixture(generation: 1, records: const []);
      final transport = FakeRemoteTransport(
        manifestBytes: fixture.transport.manifestBytes,
        blobs: const {},
        manifestMissing: true,
      );
      final h = harnessFor(
        DownloadFixture(
          transport: transport,
          encryption: fixture.encryption,
          keyMaterial: fixture.keyMaterial,
          manifest: fixture.manifest,
          records: const [],
        ),
      );

      final report = await h.engine.run();

      expect(report.ok, isTrue, reason: report.errorCode);
      expect(report.manifestGeneration, 0);
      expect(report.recordsInserted, 0);
      expect(transport.publishCalls, 0);
    });

    test('remote-only insert applies once and records shard hash', () async {
      final remote = fixtureEnvelope(
        id: 'note-1',
        rev: 1,
        data: <String, Object?>{'title': 'remote only'},
      );
      final fixture = await buildFixture(generation: 1, records: [remote]);
      final h = harnessFor(fixture);

      final report = await h.engine.run();

      expect(report.ok, isTrue, reason: report.errorCode);
      expect(report.recordsInserted, 1);
      expect(report.recordsUpdated, 0);
      expect(report.appliedGeneration, 1);
      expect(h.target.byId('note-1')?.rev, 1);
      expect(
        h.metadata.shardHashes[fixtureShardPath],
        fixture.manifest.modules[fixtureModule]!.shards.first.sha256,
      );
      expect(h.transport.publishCalls, 0);
    });

    test(
      'remote fast-forward update replaces a clean older local record',
      () async {
        final local = fixtureEnvelope(
          id: 'note-1',
          rev: 1,
          data: <String, Object?>{'title': 'old'},
        );
        final remote = fixtureEnvelope(
          id: 'note-1',
          rev: 2,
          data: <String, Object?>{'title': 'new'},
        );
        final fixture = await buildFixture(generation: 2, records: [remote]);
        final h = harnessFor(fixture);
        h.target.seed('note-1', fixtureLocalSnapshot(local));
        h.metadata.generationValue = 1;
        h.metadata.shardHashes = <String, String>{fixtureShardPath: '0' * 64};

        final report = await h.engine.run();

        expect(report.ok, isTrue, reason: report.errorCode);
        expect(report.recordsUpdated, 1);
        expect(h.target.byId('note-1')?.rev, 2);
        expect(
          (h.target.byId('note-1')?.value as Map)['data']?['title'],
          'new',
        );
      },
    );

    test('converged no-op downloads no blobs and writes nothing', () async {
      final record = fixtureEnvelope(
        id: 'note-1',
        rev: 2,
        data: <String, Object?>{'title': 'same'},
      );
      final fixture = await buildFixture(generation: 2, records: [record]);
      final h = harnessFor(fixture);
      h.target.seed('note-1', fixtureLocalSnapshot(record));
      h.metadata.generationValue = 2;
      h.metadata.shardHashes = <String, String>{
        fixtureShardPath:
            fixture.manifest.modules[fixtureModule]!.shards.first.sha256,
      };

      final report = await h.engine.run();

      expect(report.ok, isTrue, reason: report.errorCode);
      expect(report.appliedGeneration, 2);
      expect(h.transport.blobReads, 0);
      expect(h.target.writeCalls, 0);
      expect(h.journal.staged, 0);
    });

    test(
      'corrupt shard blocks the whole apply before any target write',
      () async {
        final record = fixtureEnvelope(
          id: 'note-1',
          rev: 1,
          data: <String, Object?>{'title': 'blocked'},
        );
        final fixture = await buildFixture(
          generation: 1,
          records: [record],
          corruptShardPath: fixtureShardPath,
        );
        final h = harnessFor(fixture);

        final report = await h.engine.run();

        expect(report.ok, isFalse);
        expect(report.errorCode, SyncErrorCodes.integrityFailed);
        expect(h.target.writeCalls, 0);
        expect(h.journal.staged, 0);
        expect(h.metadata.generationValue, 0);
      },
    );

    test('crash mid-apply rolls back every earlier write', () async {
      final locals = [
        fixtureEnvelope(
          id: 'note-1',
          rev: 1,
          data: <String, Object?>{'title': 'first'},
        ),
        fixtureEnvelope(
          id: 'note-2',
          rev: 1,
          data: <String, Object?>{'title': 'second'},
        ),
      ];
      final remotes = [
        fixtureEnvelope(
          id: 'note-1',
          rev: 2,
          data: <String, Object?>{'title': 'first v2'},
        ),
        fixtureEnvelope(
          id: 'note-2',
          rev: 2,
          data: <String, Object?>{'title': 'second v2'},
        ),
      ];
      final fixture = await buildFixture(generation: 2, records: remotes);
      final h = harnessFor(fixture, failAtWrite: 2);
      for (final local in locals) {
        h.target.seed(local.id, fixtureLocalSnapshot(local));
      }
      h.metadata.generationValue = 1;
      h.metadata.shardHashes = <String, String>{fixtureShardPath: '0' * 64};

      final report = await h.engine.run();

      expect(report.ok, isFalse);
      expect(report.errorCode, SyncErrorCodes.partialWrite);
      for (final local in locals) {
        final restored = h.target.byId(local.id);
        expect(restored?.rev, local.rev);
        expect(restored?.hash, local.hash);
      }
      expect(h.metadata.generationValue, 1);
      expect(h.journal.lastPhase, DownloadJournalPhase.aborted);
      expect(h.journal.current, isNull);
    });

    test('two devices converge after A edit, B pull, B edit, A pull', () async {
      final seed = fixtureEnvelope(
        id: 'note-1',
        rev: 1,
        data: <String, Object?>{'title': 'shared seed'},
      );
      final aEdit = fixtureEnvelope(
        id: 'note-1',
        rev: 2,
        data: <String, Object?>{'title': 'A edit'},
      );
      final bEdit = fixtureEnvelope(
        id: 'note-1',
        rev: 3,
        data: <String, Object?>{'title': 'B edit'},
        updatedAt: '2026-01-02T00:00:00.000Z',
      );

      final remoteAfterA = await buildFixture(generation: 2, records: [aEdit]);
      final deviceA = harnessFor(remoteAfterA);
      final deviceB = harnessFor(remoteAfterA);
      for (final h in [deviceA, deviceB]) {
        h.target.seed('note-1', fixtureLocalSnapshot(seed));
        h.metadata.generationValue = 1;
        h.metadata.shardHashes = <String, String>{fixtureShardPath: '0' * 64};
      }

      final bPull = await deviceB.engine.run();
      expect(bPull.ok, isTrue, reason: bPull.errorCode);
      expect(deviceB.target.byId('note-1')?.rev, 2);

      final bKey = deviceB.target.idMap['note-1']!;
      await deviceB.target.put(
        fixtureModule,
        bKey,
        fixtureLocalSnapshot(bEdit),
      );

      final remoteAfterB = await buildFixture(generation: 3, records: [bEdit]);
      final deviceAFinal = harnessWithPorts(
        remoteAfterB,
        target: deviceA.target,
        metadata: deviceA.metadata,
        journal: deviceA.journal,
        suppression: deviceA.suppression,
      );
      final aPull = await deviceAFinal.engine.run();

      expect(aPull.ok, isTrue, reason: aPull.errorCode);
      expect(aPull.recordsUpdated, 1);
      expect(deviceAFinal.target.byId('note-1')?.rev, 3);
      expect(deviceAFinal.target.byId('note-1')?.hash, bEdit.hash);
      expect(deviceB.target.byId('note-1')?.hash, bEdit.hash);
      expect(deviceAFinal.metadata.generationValue, 3);
    });

    test(
      'watcher suppression covers all writes and is always released',
      () async {
        final records = [
          fixtureEnvelope(
            id: 'note-1',
            rev: 1,
            data: <String, Object?>{'title': 'one'},
          ),
          fixtureEnvelope(
            id: 'note-2',
            rev: 1,
            data: <String, Object?>{'title': 'two'},
          ),
        ];
        final fixture = await buildFixture(generation: 1, records: records);
        final watcher = CountingSuppression();
        final h = harnessFor(fixture, suppression: watcher);

        final report = await h.engine.run();

        expect(report.ok, isTrue, reason: report.errorCode);
        expect(h.target.writeCalls, greaterThan(0));
        expect(h.target.writesWhileSuppressed, h.target.writeCalls);
        expect(watcher.acquisitions, greaterThan(0));
        expect(watcher.releases, watcher.acquisitions);
        expect(watcher.depth, 0);
      },
    );

    test(
      'reports, progress, keys and journals never expose plaintext secrets',
      () async {
        const secret = 'ghp_FIXTURE_LEAK_TOKEN_123456';
        final record = fixtureEnvelope(
          id: 'note-1',
          rev: 1,
          data: <String, Object?>{'title': secret, 'safe': 'ok'},
        );
        final fixture = await buildFixture(generation: 1, records: [record]);
        final h = harnessFor(fixture);
        final progress = <DownloadProgress>[];

        final report = await h.engine.run(onProgress: progress.add);

        expect(report.ok, isTrue, reason: report.errorCode);
        final rendered = <String>[
          report.toString(),
          '${report.toSafeMap()}',
          for (final event in progress) event.toString(),
          for (final event in progress) '${event.toSafeMap()}',
          h.keyMaterial.toString(),
          '${h.keyMaterial.toSafeMap()}',
          const JournalEntry(
            module: fixtureModule,
            from: 'note-1',
            key: 'notes-1',
            targetKey: 'notes-1',
            before: null,
            after: RecordSnapshot(
              from: 'note-1',
              key: 'notes-1',
              rev: 1,
              hash: 'sha256:abc',
              deleted: false,
              lastEditedAt: 1,
              dirty: false,
              exists: true,
              value: secret,
            ),
            afterRev: 1,
            afterHash: 'sha256:abc',
            afterDeleted: false,
            afterLastEditedAt: 1,
          ).toSafeMap().toString(),
        ].join('\n');
        expect(rendered.contains(secret), isFalse);
        expect(
          h.keyMaterial.toString().contains(DownloadSecrets.redacted),
          isTrue,
        );
        expect(h.transport.publishCalls, 0);
      },
    );

    test(
      'engine uses only injected fixture ports and never publishes',
      () async {
        final record = fixtureEnvelope(
          id: 'note-1',
          rev: 1,
          data: <String, Object?>{'title': 'offline'},
        );
        final fixture = await buildFixture(generation: 1, records: [record]);
        final h = harnessFor(fixture);

        final report = await h.engine.run();

        expect(report.ok, isTrue, reason: report.errorCode);
        expect(h.transport.manifestReads, 1);
        expect(h.transport.blobReads, 2);
        expect(h.transport.publishCalls, 0);
        expect(h.transport.isClosed, isFalse);
      },
    );
  });
}

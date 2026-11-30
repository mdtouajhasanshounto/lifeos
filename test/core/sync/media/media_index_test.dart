import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/media/media_index.dart';
import 'package:lifeos/core/sync/sync_status.dart';

void main() {
  const localRoot = r'C:\device\lifeos_media';

  String sha(int seed) => seed.toRadixString(16).padLeft(64, '0');

  MediaIndexEntry entry(
    int seed, {
    String refKey = 'ref',
    int bytes = 128,
    MediaUploadState state = MediaUploadState.pending,
    String? durablePath,
  }) {
    final digest = sha(seed);
    return MediaIndexEntry(
      sha256: digest,
      bytes: bytes,
      mime: 'image/jpeg',
      ext: 'jpg',
      durablePath:
          durablePath ??
          MediaPaths.durablePath(localRoot, sha: digest, ext: 'jpg'),
      remotePath: MediaPaths.remoteBlobPath(digest),
      refCount: 1,
      refs: <String>{refKey},
      createdAt: '2026-11-30T00:00:00Z',
      lastSeenAt: '2026-11-30T01:00:00Z',
      uploadState: state,
      width: 640,
      height: 480,
      durationMs: 900,
      sourceKind: MediaSourceKind.image,
    );
  }

  group('MediaIndex', () {
    test('registers identical content once and merges refs', () {
      final index = MediaIndex();
      final first = entry(
        1,
        refKey: 'note-a',
        state: MediaUploadState.uploaded,
      );
      index.register(first);
      final second = entry(
        1,
        refKey: 'note-b',
        durablePath: MediaPaths.durablePath(
          r'D:\other\lifeos_media',
          sha: sha(1),
          ext: 'jpeg',
        ),
      );
      final merged = index.register(second);

      expect(index.length, 1);
      expect(merged.refs, <String>{'note-a', 'note-b'});
      expect(merged.refCount, 2);
      expect(merged.durablePath, first.durablePath);
      expect(merged.remotePath, first.remotePath);
      expect(merged.createdAt, first.createdAt);
      expect(merged.uploadState, MediaUploadState.uploaded);
      expect(index.byLocalPath(first.durablePath)?.sha256, sha(1));
      expect(index.shaByLocalPath(), <String, String>{
        first.durablePath: sha(1),
      });
    });

    test('rejects conflicting byte counts for the same sha', () {
      final index = MediaIndex(entries: <MediaIndexEntry>[entry(2)]);

      expect(
        () => index.register(entry(2, bytes: 999)),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.corruptRecord,
          ),
        ),
      );
      expect(index.length, 1);
    });

    test('remote projection carries no device paths or record ids', () {
      final item = entry(3, refKey: 'private-note-id');
      final remote = item.toRemoteMap();

      expect(() => assertNoAbsolutePaths(remote), returnsNormally);
      expect(remote.containsKey('durablePath'), isFalse);
      expect(remote.containsKey('refs'), isTrue);
      expect(remote['refs'], isA<int>());
      expect(remote['path'], MediaPaths.remoteBlobPath(sha(3)));
      final encoded = jsonEncode(remote);
      expect(encoded, isNot(contains('device')));
      expect(encoded, isNot(contains('private-note-id')));
      expect(encoded, isNot(contains(r'C:')));
      expect(
        () => assertNoAbsolutePaths(<String, Object?>{
          'nested': <Object?>['ok', r'C:\device\secret.jpg'],
        }),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.privacyViolation,
          ),
        ),
      );
    });

    test('builds deterministic remote shards with a bounded item count', () {
      final index = MediaIndex();
      for (var i = 1; i <= 5; i++) {
        index.register(entry(i, refKey: 'ref-$i'));
      }

      final shards = index.buildRemoteShards(maxItems: 2, generation: 7);

      expect(shards.map((shard) => shard.shardId), <String>[
        'shard-000',
        'shard-001',
        'shard-002',
      ]);
      expect(shards.map((shard) => shard.itemCount), <int>[2, 2, 1]);
      expect(shards.map((shard) => shard.canonicalPath), <String>[
        MediaPaths.remoteIndexPath('shard-000'),
        MediaPaths.remoteIndexPath('shard-001'),
        MediaPaths.remoteIndexPath('shard-002'),
      ]);
      expect(shards.every((shard) => shard.generation == 7), isTrue);
      for (final shard in shards) {
        expect(() => assertNoAbsolutePaths(shard.payload), returnsNormally);
        expect(jsonEncode(shard.toMap()), isNot(contains('device')));
      }
      final again = index.buildRemoteShards(maxItems: 2, generation: 7);
      expect(
        again.map((shard) => jsonEncode(shard.payload)),
        shards.map((shard) => jsonEncode(shard.payload)),
      );
      expect(
        () => index.buildRemoteShards(maxItems: 0),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.invalidState,
          ),
        ),
      );
    });

    test('local snapshot round-trips paths, refs and upload state', () {
      final index = MediaIndex();
      index.register(entry(11, refKey: 'a', state: MediaUploadState.uploaded));
      index.register(entry(12, refKey: 'b', state: MediaUploadState.failed));
      index.addRef(sha(11), 'c');

      final snapshot = index.toLocalSnapshot();
      final restored = MediaIndex.fromLocalSnapshot(snapshot);

      expect(restored.length, 2);
      for (final original in index.entries) {
        final copy = restored.bySha(original.sha256);
        expect(copy, isNotNull);
        expect(copy!.durablePath, original.durablePath);
        expect(copy.remotePath, original.remotePath);
        expect(copy.bytes, original.bytes);
        expect(copy.refs, original.refs);
        expect(copy.refCount, original.refCount);
        expect(copy.uploadState, original.uploadState);
        expect(copy.sourceKind, original.sourceKind);
        expect(copy.width, original.width);
        expect(copy.height, original.height);
        expect(copy.durationMs, original.durationMs);
        expect(copy.toRemoteMap(), original.toRemoteMap());
      }
    });
  });
}

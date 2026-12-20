import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/media/media_hasher.dart';
import 'package:lifeos/core/sync/media/media_index.dart';
import 'package:lifeos/core/sync/media/media_manager.dart';

import '_media_fakes.dart';

String join(String base, String child) =>
    '$base${Platform.pathSeparator}$child';

void main() {
  const localRoot = r'C:\device\lifeos_media';

  String sha(int seed) => seed.toRadixString(16).padLeft(64, '0');

  Map<String, Object?> rawRecord(String digest, String oldPath) =>
      <String, Object?>{
        'title': 'note',
        'imagePath': oldPath,
        'imageSha256': digest,
        'mime': 'image/jpeg',
      };

  Future<Map<String, Object?>> decodeShard(MediaRemoteChange change) async {
    final plaintext = await fakeDecrypt(change.bytes, change.path);
    return (jsonDecode(utf8.decode(plaintext)) as Map).cast<String, Object?>();
  }

  group('Phase 13 media backup and restore', () {
    test(
      'upload encrypts once, dedupes by sha and emits relative paths only',
      () async {
        final h = ManagerHarness();
        try {
          final bytes = utf8.encode('upload-media-bytes');
          final digest = await const MediaHasher().hashBytes(bytes);
          final item = await h.addLocal(digest.sha256, bytes);

          final first = await h.build().upload();

          expect(first.enabled, isTrue);
          expect(first.uploaded, 1);
          expect(first.publishedChanges, 2);
          final blobs = h.remote.published
              .where((change) => change.path == item.remotePath)
              .toList();
          expect(blobs.length, 1);
          final shards = h.remote.published
              .where(
                (change) => change.priority == MediaRemotePriority.metadata,
              )
              .toList();
          expect(shards.length, 1);
          for (final change in h.remote.published) {
            expect(change.path.startsWith('lifeos/'), isTrue);
            expect(
              () =>
                  assertNoAbsolutePaths(<String, Object?>{'path': change.path}),
              returnsNormally,
            );
            expect(change.toString(), isNot(contains(localRoot)));
          }
          final payload = await decodeShard(shards.single);
          expect(() => assertNoAbsolutePaths(payload), returnsNormally);
          expect(jsonEncode(payload), isNot(contains('device')));
          expect(
            h.index.bySha(item.sha256)!.uploadState,
            MediaUploadState.uploaded,
          );

          h.remote.published.clear();
          h.seedRemoteIndex(<MediaIndexEntry>[item]);
          final second = await h.build().upload();

          expect(second.deduped, 1);
          expect(second.uploaded, 0);
          expect(
            h.remote.published.any((change) => change.path == item.remotePath),
            isFalse,
          );
          expect(h.remote.published.length, 1);
        } finally {
          await h.dispose();
        }
      },
    );

    test('oversize blobs are chunked, never deferred', () async {
      final h = ManagerHarness();
      try {
        final bytes = List<int>.filled(5, 7);
        final digest = await const MediaHasher().hashBytes(bytes);
        final item = await h.addLocal(digest.sha256, bytes);

        final report = await h.build(maxBlobBytes: 4).upload();

        expect(report.deferred, 0);
        expect(report.uploaded, 1);
        expect(report.uploadedParts, 2); // 4 + 1 bytes
        expect(
          h.remote.published.map((change) => change.path),
          containsAll(<String>[
            mediaPartPath(item.remotePath, 0),
            mediaPartPath(item.remotePath, 1),
          ]),
        );
        expect(h.index.bySha(item.sha256)!.parts, 2);
        expect(
          h.index.bySha(item.sha256)!.uploadState,
          MediaUploadState.uploaded,
        );
      } finally {
        await h.dispose();
      }
    });

    test(
      'restore verifies the blob and rewrites paths with a fake opener',
      () async {
        final h = ManagerHarness();
        try {
          final bytes = utf8.encode('restore-media-bytes');
          final digest = (await const MediaHasher().hashBytes(bytes)).sha256;
          final item = testEntry(
            sha: digest,
            localPath: join(localRoot, '$digest.jpg'),
            bytes: bytes.length,
          );
          h.seedRemoteIndex(<MediaIndexEntry>[item]);
          h.remote.blobs[item.remotePath] = fakeEncrypt(bytes, item.remotePath);
          final raw = rawRecord(digest, r'C:\old\note-image.jpg');

          final report = await h.build().restore(
            <String>[digest],
            raw: raw,
            refKey: 'note-3',
          );

          expect(report.ok, isTrue);
          expect(report.downloaded, 1);
          expect(report.rewritten, 1);
          expect(report.missing, 0);

          final applied = await applyRefs(
            raw,
            pathResolver: MediaIndexPathResolver(h.index),
            openProbe: h.files.openForProbe,
            refs: mediaRefsFrom(raw, refKey: 'note-3'),
          );
          final durable = MediaPaths.durablePath(
            h.root,
            sha: digest,
            ext: 'jpg',
          );
          expect((applied.value! as Map)['imagePath'], durable);
          expect(await File(durable).readAsBytes(), bytes);
          expect(h.files.probed, contains(durable));
          expect(raw['imagePath'], r'C:\old\note-image.jpg');
        } finally {
          await h.dispose();
        }
      },
    );

    test(
      'missing remote blob becomes a placeholder, never an empty file',
      () async {
        final h = ManagerHarness();
        try {
          final digest = sha(4);
          final item = testEntry(
            sha: digest,
            localPath: join(localRoot, '$digest.jpg'),
            bytes: 4,
          );
          h.seedRemoteIndex(<MediaIndexEntry>[item]);
          final raw = rawRecord(digest, r'C:\old\missing.jpg');

          final report = await h.build().restore(
            <String>[digest],
            raw: raw,
            refKey: 'note-4',
          );

          expect(report.downloaded, 0);
          expect(report.missing, 2);
          expect(report.missingShas, <String>{digest});

          final applied = await applyRefs(
            raw,
            pathResolver: const FixedResolver(<String, String>{}),
            openProbe: (_) async => false,
            refs: mediaRefsFrom(raw, refKey: 'note-4'),
          );
          expect(
            (applied.value! as Map)['imagePath'],
            '$mediaMissingPlaceholder/$digest',
          );
          expect(
            await File(MediaPaths.durablePath(h.root, sha: digest, ext: 'jpg'))
                .exists(),
            isFalse,
          );
        } finally {
          await h.dispose();
        }
      },
    );

    test('a failed open probe also yields a placeholder', () async {
      final h = ManagerHarness();
      try {
        final digest = sha(5);
        await h.addLocal(digest, utf8.encode('probe-fail'));
        h.files.probeResult = false;
        final raw = rawRecord(digest, r'C:\old\probe-fail.jpg');

        final applied = await applyRefs(
          raw,
          pathResolver: MediaIndexPathResolver(h.index),
          openProbe: h.files.openForProbe,
          refs: mediaRefsFrom(raw, refKey: 'note-5'),
        );

        expect(applied.report.failedOpen, 1);
        expect(
          (applied.value! as Map)['imagePath'],
          '$mediaMissingPlaceholder/$digest',
        );
      } finally {
        await h.dispose();
      }
    });

    test('bridge extraction emits sha refs with no device paths', () {
      final first = sha(6);
      final second = sha(7);
      final raw = <String, Object?>{
        'title': 'note',
        'attachments': <Object?>[
          <String, Object?>{
            'filePath': r'C:\old\a.jpg',
            'fileSha256': first,
            'bytes': 4,
            'mime': 'image/jpeg',
          },
          <String, Object?>{'imagePath': r'C:\old\b.jpg'},
        ],
      };

      final refs = mediaRefsFrom(
        raw,
        refKey: 'note-6',
        shaByPath: <String, String>{r'C:\old\b.jpg': second},
      );

      expect(refs.length, 2);
      expect(refs.first.fieldPath, 'attachments[0].filePath');
      expect(refs.first.sha256, first);
      expect(refs.last.fieldPath, 'attachments[1].imagePath');
      expect(refs.last.sha256, second);
      for (final ref in refs) {
        expect(jsonEncode(ref.toMap()), isNot(contains(r'C:')));
        expect(ref.toString(), isNot(contains(r'C:')));
      }
    });

    test('flag-off manager is inert for both upload and restore', () async {
      final h = ManagerHarness();
      try {
        final digest = sha(8);
        await h.addLocal(digest, utf8.encode('flag-off'));
        final raw = rawRecord(digest, r'C:\old\flag-off.jpg');
        final manager = h.build(enabled: false);

        final upload = await manager.upload();
        final restore = await manager.restore(<String>[digest], raw: raw);

        expect(upload.enabled, isFalse);
        expect(upload.uploaded, 0);
        expect(restore.enabled, isFalse);
        expect(restore.downloaded, 0);
        expect(h.remote.readIndexCalls, 0);
        expect(h.remote.published, isEmpty);
        expect(raw['imagePath'], r'C:\old\flag-off.jpg');
        expect(h.index.bySha(digest)!.uploadState, MediaUploadState.pending);
      } finally {
        await h.dispose();
      }
    });
  });
}

class ProbeFilePort extends IoMediaFilePort {
  bool probeResult = true;
  final List<String> probed = <String>[];

  @override
  Future<bool> openForProbe(String path) async {
    probed.add(path);
    return probeResult;
  }
}

class ManagerHarness {
  ManagerHarness()
    : base = Directory.systemTemp.createTempSync('lifeos-media-manager-'),
      files = ProbeFilePort(),
      index = MediaIndex(),
      remote = FakeRemotePort();

  final Directory base;
  final ProbeFilePort files;
  final MediaIndex index;
  final FakeRemotePort remote;

  String get root => join(base.path, 'lifeos_media');

  MediaManager build({
    bool enabled = true,
    MediaFilePort? files,
    MediaRemotePort? remote,
    MediaPathResolver? pathResolver,
    int? maxBlobBytes,
    int? chunkBytes,
    int maxShardItems = 100,
    int generation = 1,
  }) => MediaManager(
    root: root,
    index: index,
    files: files ?? this.files,
    remote: remote ?? this.remote,
    encrypt: (plaintext, canonicalPath) async =>
        fakeEncrypt(plaintext, canonicalPath),
    decrypt: fakeDecrypt,
    pathResolver: pathResolver,
    enabled: enabled,
    maxBlobBytes: maxBlobBytes ?? mediaUploadLimitBytes,
    chunkBytes: chunkBytes ?? mediaChunkBytes,
    maxShardItems: maxShardItems,
    generation: generation,
  );

  Future<MediaIndexEntry> addLocal(
    String digest,
    List<int> bytes, {
    MediaUploadState state = MediaUploadState.pending,
  }) async {
    final durable = MediaPaths.durablePath(root, sha: digest, ext: 'jpg');
    await files.writeBytes(durable, Uint8List.fromList(bytes));
    index.register(
      testEntry(
        sha: digest,
        localPath: durable,
        bytes: bytes.length,
        state: state,
      ),
    );
    return index.bySha(digest)!;
  }

  void seedRemoteIndex(Iterable<MediaIndexEntry> entries) {
    const shardId = 'shard-000';
    final canonicalPath = MediaPaths.remoteIndexPath(shardId);
    final payload = <String, Object?>{
      'kind': 'lifeos.media-index-shard',
      'v': 1,
      'generation': 1,
      'shardId': shardId,
      'count': entries.length,
      'items': <String, Object?>{
        for (final entry in entries) entry.sha256: entry.toRemoteMap(),
      },
    };
    final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    remote.indexBlobs.add(
      MediaRemoteIndexBlob(
        canonicalPath: canonicalPath,
        bytes: fakeEncrypt(plaintext, canonicalPath),
      ),
    );
  }

  Future<void> dispose() async {
    if (await base.exists()) await base.delete(recursive: true);
  }
}

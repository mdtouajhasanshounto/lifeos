// Fixture-only ports for Phase 12/13 media tests. No network, Hive or real
// credentials are touched; file I/O is confined to the caller's temp dirs.

import 'dart:typed_data';

import 'package:lifeos/core/sync/media/media_hasher.dart';
import 'package:lifeos/core/sync/media/media_index.dart';
import 'package:lifeos/core/sync/media/media_manager.dart';
import 'package:lifeos/core/sync/media/media_migrator.dart';

class FakeDeletion {
  const FakeDeletion(this.path, this.kind);

  final String path;
  final MediaDeletionKind kind;

  @override
  String toString() => 'FakeDeletion(${kind.name})';
}

class RecordingDeleter {
  final List<FakeDeletion> deletions = <FakeDeletion>[];

  Future<void> call(String path, MediaDeletionKind kind) async {
    // Fixture: records the intent, never unlinks a real file.
    deletions.add(FakeDeletion(path, kind));
  }

  int get originalCount =>
      deletions.where((item) => item.kind == MediaDeletionKind.original).length;

  int get partCount => deletions
      .where((item) => item.kind == MediaDeletionKind.stagedPart)
      .length;
}

class FakeRefPort implements MediaRefPort {
  final Map<String, Map<String, Object?>> records =
      <String, Map<String, Object?>>{};

  static String _key(String box, Object key) => '$box|$key';

  void put(String box, Object key, Map<String, Object?> value) =>
      records[_key(box, key)] = Map<String, Object?>.from(value);

  Map<String, Object?> record(String box, Object key) =>
      records[_key(box, key)]!;

  @override
  Future<String?> readPath(String box, Object key, String pathField) async {
    final value = records[_key(box, key)]?[pathField];
    return value?.toString();
  }

  @override
  Future<void> writePath({
    required String box,
    required Object key,
    required String pathField,
    required String path,
    String? shaField,
    String? sha256,
  }) async {
    final record = records.putIfAbsent(
      _key(box, key),
      () => <String, Object?>{},
    );
    record[pathField] = path;
    if (shaField != null && sha256 != null) record[shaField] = sha256;
  }
}

/// Real filesystem port with one fault injection point: hashing a staged part
/// can be made to disagree with the source digest.
class FaultyHashFilePort extends IoMediaFilePort {
  FaultyHashFilePort({this.corruptStagedCopy = false});

  final bool corruptStagedCopy;

  @override
  Future<MediaDigest> hash(String path) async {
    final digest = await super.hash(path);
    if (corruptStagedCopy && path.endsWith('.part')) {
      return MediaDigest(sha256: 'f' * 64, bytes: digest.bytes + 1);
    }
    return digest;
  }
}

class FakeRemotePort implements MediaRemotePort, MediaRemoteExistencePort {
  FakeRemotePort({
    List<MediaRemoteIndexBlob> index = const <MediaRemoteIndexBlob>[],
    Map<String, Uint8List> blobs = const <String, Uint8List>{},
  }) : indexBlobs = List<MediaRemoteIndexBlob>.from(index),
       blobs = Map<String, Uint8List>.from(blobs);

  final List<MediaRemoteIndexBlob> indexBlobs;
  final Map<String, Uint8List> blobs;
  final List<MediaRemoteChange> published = <MediaRemoteChange>[];
  int readBlobCalls = 0;
  int readIndexCalls = 0;

  @override
  Future<List<MediaRemoteIndexBlob>> readIndex() async {
    readIndexCalls++;
    return List<MediaRemoteIndexBlob>.from(indexBlobs);
  }

  @override
  Future<Uint8List?> readBlob(String remotePath) async {
    readBlobCalls++;
    return blobs[remotePath];
  }

  /// Fault injection: publish throws after this many successful publishes.
  int? failAfterPublishes;
  int publishCalls = 0;

  @override
  Future<bool> exists(String remotePath) async =>
      blobs.containsKey(remotePath);

  @override
  Future<void> publish(Iterable<MediaRemoteChange> changes) async {
    publishCalls++;
    if (failAfterPublishes != null && publishCalls > failAfterPublishes!) {
      throw StateError('simulated network failure');
    }
    published.addAll(changes);
    for (final change in changes) {
      blobs[change.path] = change.bytes;
      if (change.path.startsWith('lifeos/media/index/')) {
        indexBlobs.removeWhere(
          (blob) => blob.canonicalPath == change.path,
        );
        indexBlobs.add(
          MediaRemoteIndexBlob(
            canonicalPath: change.path,
            bytes: change.bytes,
          ),
        );
      }
    }
  }
}

/// Deterministic fixture codec. Not production crypto; the canonical path is
/// intentionally ignored so a wrong-path mistake cannot hide behind it.
Uint8List fakeEncrypt(List<int> plaintext, String canonicalPath) =>
    Uint8List.fromList(plaintext.map((byte) => byte ^ 0xA5).toList());

Future<List<int>> fakeDecrypt(Uint8List bytes, String canonicalPath) async =>
    bytes.map((byte) => byte ^ 0xA5).toList();

MediaIndexEntry testEntry({
  required String sha,
  required String localPath,
  int bytes = 4,
  MediaUploadState state = MediaUploadState.pending,
}) => MediaIndexEntry(
  sha256: sha,
  bytes: bytes,
  mime: 'image/jpeg',
  ext: 'jpg',
  durablePath: localPath,
  remotePath: MediaPaths.remoteBlobPath(sha),
  uploadState: state,
  createdAt: '2026-11-30T00:00:00Z',
);

class FixedResolver implements MediaPathResolver {
  const FixedResolver(this.paths);

  final Map<String, String> paths;

  @override
  String? resolve(String sha) => paths[sha];
}

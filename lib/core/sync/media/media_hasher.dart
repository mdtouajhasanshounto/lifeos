/// Phases 12/13 — bounded-memory SHA-256 for durable media.
///
/// Nothing here reads Hive, writes a file, or talks to a remote service. The
/// hashing sink is incremental: at most one [MediaHasher.chunkSize] byte chunk
/// is held at a time, including for files larger than RAM. The default port
/// ([IoMediaFilePort]) is the only place that touches the filesystem, so tests
/// can replace it with an in-memory fake.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/dart.dart' as crypto_dart;

import '../sync_status.dart';

/// 1 MiB, as specified in Doc 08 §3.1.
const int mediaHashChunkBytes = 1024 * 1024;

/// Digest plus verified byte count. Never carries a path or file name.
class MediaDigest {
  const MediaDigest({required this.sha256, required this.bytes});

  final String sha256;
  final int bytes;

  Map<String, Object?> toMap() => <String, Object?>{
    'sha256': sha256,
    'bytes': bytes,
  };

  @override
  String toString() =>
      'MediaDigest(sha256: ${_shortSha(sha256)}, bytes: $bytes)';

  static String _shortSha(String sha) =>
      sha.length <= 12 ? sha : '${sha.substring(0, 8)}…';
}

/// Incremental sink. Accepted chunks are never retained as a whole file.
class MediaHashSink {
  MediaHashSink._(this._sink) : byteCount = 0;

  final crypto_dart.DartHashSink _sink;
  int byteCount;

  void add(List<int> chunk) {
    if (chunk.isEmpty) return;
    _sink.add(chunk);
    byteCount += chunk.length;
  }

  MediaDigest close() {
    _sink.close();
    return MediaDigest(sha256: _hex(_sink.hashSync().bytes), bytes: byteCount);
  }

  static String _hex(List<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}

/// Streaming hasher with a bounded chunk size.
class MediaHasher {
  const MediaHasher({this.chunkSize = mediaHashChunkBytes})
    : assert(chunkSize > 0);

  final int chunkSize;

  MediaHashSink newSink() =>
      MediaHashSink._(const crypto_dart.DartSha256().newHashSink());

  Future<MediaDigest> hashStream(Stream<List<int>> chunks) async {
    final sink = newSink();
    await for (final chunk in chunks) {
      sink.add(chunk);
    }
    return sink.close();
  }

  Future<MediaDigest> hashBytes(List<int> bytes) =>
      hashStream(Stream<List<int>>.value(bytes));

  /// Reads a [RandomAccessFile] in bounded chunks; suitable for re-verifying a
  /// published file without loading it into memory.
  Future<MediaDigest> hashRandomAccessFile(
    RandomAccessFile file, {
    int? length,
  }) async {
    final sink = newSink();
    var remaining = length;
    while (remaining == null || remaining > 0) {
      final want = remaining == null
          ? chunkSize
          : (remaining < chunkSize ? remaining : chunkSize);
      final chunk = await file.read(want);
      if (chunk.isEmpty) break;
      sink.add(chunk);
      if (remaining != null) remaining -= chunk.length;
    }
    return sink.close();
  }
}

/// The filesystem operations Phase 12 needs. Kept narrow so a fixture can
/// simulate hash mismatch, rename failure and disk-full without real media.
abstract interface class MediaFilePort {
  Future<bool> exists(String path);

  Future<int> length(String path);

  Future<MediaDigest> hash(String path);

  /// Streams `from` to `to` while hashing the source. Returns the source digest.
  Future<MediaDigest> copyAndHash(String from, String to);

  /// Atomic within the same durable root (a rename, never a copy-then-delete).
  Future<void> rename(String from, String to);

  Future<Uint8List> readBytes(String path);

  Future<void> writeBytes(String path, Uint8List bytes);

  /// Opens and reads one chunk so a rewritten reference can be validated.
  Future<bool> openForProbe(String path);
}

/// Production port. Delete is deliberately **not** part of this interface:
/// original removal is a separate, explicitly injected callback in the
/// migrator.
class IoMediaFilePort implements MediaFilePort {
  const IoMediaFilePort({this.hasher = const MediaHasher()});

  final MediaHasher hasher;

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<int> length(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Media file is missing.',
      );
    }
    return file.length();
  }

  @override
  Future<MediaDigest> hash(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Media file is missing.',
      );
    }
    final raf = await file.open(mode: FileMode.read);
    try {
      return await hasher.hashRandomAccessFile(raf);
    } finally {
      await raf.close();
    }
  }

  @override
  Future<MediaDigest> copyAndHash(String from, String to) async {
    final source = File(from);
    if (!await source.exists()) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Media source is missing.',
      );
    }
    final sinkHash = hasher.newSink();
    final output = File(to).openWrite();
    try {
      await for (final chunk in source.openRead()) {
        sinkHash.add(chunk);
        output.add(chunk);
      }
      await output.flush();
    } finally {
      await output.close();
    }
    return sinkHash.close();
  }

  @override
  Future<void> rename(String from, String to) async {
    final target = File(to);
    await target.parent.create(recursive: true);
    await File(from).rename(to);
  }

  @override
  Future<Uint8List> readBytes(String path) => File(path).readAsBytes();

  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<bool> openForProbe(String path) async {
    try {
      final raf = await File(path).open(mode: FileMode.read);
      try {
        final chunk = await raf.read(1);
        return chunk.isNotEmpty;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }
}

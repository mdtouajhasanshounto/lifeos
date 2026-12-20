/// Phases 12/13 — local media index and remote-safe shard metadata.
///
/// The local entry is the only place an absolute device path may live. Its
/// remote projection ([MediaIndexEntry.toRemoteMap]) keeps sha, size, mime,
/// extension, dimensions and a **relative** blob path only. [MediaIndexShard]
/// is the payload that is encrypted before publication; it is deliberately
/// free of file names, record ids and absolute paths (Doc 08 §3.2).
library;

import 'dart:io';

import '../sync_status.dart';

enum MediaUploadState { pending, uploading, uploaded, failed }

String mediaUploadStateToWire(MediaUploadState state) => switch (state) {
  MediaUploadState.pending => 'pending',
  MediaUploadState.uploading => 'uploading',
  MediaUploadState.uploaded => 'uploaded',
  MediaUploadState.failed => 'failed',
};

MediaUploadState? mediaUploadStateFromWire(String? value) => switch (value) {
  'pending' => MediaUploadState.pending,
  'uploading' => MediaUploadState.uploading,
  'uploaded' => MediaUploadState.uploaded,
  'failed' => MediaUploadState.failed,
  _ => null,
};

enum MediaSourceKind { image, video, audio, file }

String mediaSourceKindToWire(MediaSourceKind kind) => switch (kind) {
  MediaSourceKind.image => 'image',
  MediaSourceKind.video => 'video',
  MediaSourceKind.audio => 'audio',
  MediaSourceKind.file => 'file',
};

MediaSourceKind? mediaSourceKindFromWire(String? value) => switch (value) {
  'image' => MediaSourceKind.image,
  'video' => MediaSourceKind.video,
  'audio' => MediaSourceKind.audio,
  'file' => MediaSourceKind.file,
  _ => null,
};

/// Stable path helpers. Local paths are derived from sha; remote paths never
/// contain a device-specific component.
abstract final class MediaPaths {
  static final RegExp _shaPattern = RegExp(r'^[0-9a-f]{64}$');
  static final RegExp _extPattern = RegExp(r'^[a-z0-9]{1,8}$');

  static String durableRoot(String documentsDir) =>
      _join(documentsDir, 'lifeos_media');

  static String durablePath(
    String root, {
    required String sha,
    required String ext,
  }) {
    validateSha(sha);
    return _join(root, '$sha.${safeExt(ext)}');
  }

  static String stagingPath(String root, String token) =>
      _join(_join(root, 'incoming'), '$token.part');

  static String incomingDir(String root) => _join(root, 'incoming');

  /// `lifeos/media/ab/cd/<sha>.enc` — no user data, no device id.
  static String remoteBlobPath(String sha256, {String ext = 'enc'}) {
    validateSha(sha256);
    return 'lifeos/media/${sha256.substring(0, 2)}/'
        '${sha256.substring(2, 4)}/$sha256.${safeExt(ext)}';
  }

  static String remoteIndexPath(String shardId) =>
      'lifeos/media/index/$shardId.json.enc';

  static void validateSha(String sha256) {
    if (!_shaPattern.hasMatch(sha256)) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Media sha256 must be 64 lowercase hex characters.',
      );
    }
  }

  static String safeExt(String ext) {
    final cleaned = ext.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    return _extPattern.hasMatch(cleaned) ? cleaned : 'bin';
  }

  static String extensionOf(String path) {
    final name = path.split(RegExp(r'[\\/]')).last;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return 'bin';
    return safeExt(name.substring(dot + 1));
  }

  static bool isAbsoluteLocal(String path) =>
      path.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);

  static String _join(String base, String child) =>
      '$base${Platform.pathSeparator}$child';
}

/// Fail-closed guard for anything crossing the remote boundary. Only reports
/// the offending structural key, never the value.
void assertNoAbsolutePaths(Object? value, [String path = r'$']) {
  if (value is String) {
    if (MediaPaths.isAbsoluteLocal(value)) {
      throw SyncException(
        SyncErrorCodes.privacyViolation,
        'Absolute local path in remote metadata at $path.',
        details: {'path': path},
      );
    }
    return;
  }
  if (value is Map) {
    for (final entry in value.entries) {
      assertNoAbsolutePaths(entry.value, '$path.${entry.key}');
    }
    return;
  }
  if (value is List) {
    for (var i = 0; i < value.length; i++) {
      assertNoAbsolutePaths(value[i], '$path[$i]');
    }
  }
}

class MediaIndexEntry {
  const MediaIndexEntry({
    required this.sha256,
    required this.bytes,
    required this.mime,
    required this.ext,
    required this.durablePath,
    required this.remotePath,
    this.refCount = 0,
    this.refs = const <String>{},
    this.createdAt,
    this.lastSeenAt,
    this.uploadState = MediaUploadState.pending,
    this.width,
    this.height,
    this.durationMs,
    this.sourceKind = MediaSourceKind.file,
    this.parts = 1,
    this.chunkBytes,
  });

  final String sha256;
  final int bytes;
  final String mime;
  final String ext;
  final String durablePath;

  /// Relative remote path. It is uploaded as metadata; the local path is not.
  final String remotePath;

  final int refCount;
  final Set<String> refs;
  final String? createdAt;
  final String? lastSeenAt;
  final MediaUploadState uploadState;
  final int? width;
  final int? height;
  final int? durationMs;
  final MediaSourceKind sourceKind;

  /// >1 when the blob was uploaded in chunks (large file). Each part is a
  /// separately encrypted blob at `<remotePath>.partNNNN`, published one by
  /// one so an interrupted upload resumes from the missing parts only.
  final int parts;
  final int? chunkBytes;

  MediaIndexEntry copyWith({
    int? bytes,
    String? mime,
    String? ext,
    String? durablePath,
    String? remotePath,
    int? refCount,
    Set<String>? refs,
    String? createdAt,
    String? lastSeenAt,
    MediaUploadState? uploadState,
    int? width,
    int? height,
    int? durationMs,
    MediaSourceKind? sourceKind,
    int? parts,
    int? chunkBytes,
  }) => MediaIndexEntry(
    sha256: sha256,
    bytes: bytes ?? this.bytes,
    mime: mime ?? this.mime,
    ext: ext ?? this.ext,
    durablePath: durablePath ?? this.durablePath,
    remotePath: remotePath ?? this.remotePath,
    refCount: refCount ?? this.refCount,
    refs: refs ?? this.refs,
    createdAt: createdAt ?? this.createdAt,
    lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    uploadState: uploadState ?? this.uploadState,
    width: width ?? this.width,
    height: height ?? this.height,
    durationMs: durationMs ?? this.durationMs,
    sourceKind: sourceKind ?? this.sourceKind,
    parts: parts ?? this.parts,
    chunkBytes: chunkBytes ?? this.chunkBytes,
  );

  /// Local-only projection (may contain an absolute path). Never serialized to
  /// the remote index.
  Map<String, Object?> toLocalMap() => <String, Object?>{
    'sha256': sha256,
    'bytes': bytes,
    'mime': mime,
    'ext': ext,
    'durablePath': durablePath,
    'remotePath': remotePath,
    'refCount': refCount,
    'refs': refs.toList()..sort(),
    if (createdAt != null) 'createdAt': createdAt,
    if (lastSeenAt != null) 'lastSeenAt': lastSeenAt,
    'uploadState': mediaUploadStateToWire(uploadState),
    if (width != null) 'width': width,
    if (height != null) 'height': height,
    if (durationMs != null) 'durationMs': durationMs,
    'sourceKind': mediaSourceKindToWire(sourceKind),
    if (parts > 1) 'parts': parts,
    if (parts > 1 && chunkBytes != null) 'chunkBytes': chunkBytes,
  };

  /// Doc 08 §3.2 remote item. [refs] is a count, not an id list.
  Map<String, Object?> toRemoteMap() {
    final map = <String, Object?>{
      'bytes': bytes,
      'mime': mime,
      'ext': ext,
      'path': remotePath,
      'createdAt': createdAt,
      'refs': refCount,
      'sourceKind': mediaSourceKindToWire(sourceKind),
      if (width != null) 'width': width,
      if (height != null) 'height': height,
      if (durationMs != null) 'durationMs': durationMs,
      if (parts > 1) 'parts': parts,
      if (parts > 1 && chunkBytes != null) 'chunkBytes': chunkBytes,
    };
    assertNoAbsolutePaths(map);
    return map;
  }

  @override
  String toString() =>
      'MediaIndexEntry(${sha256.substring(0, 8)}, '
      'bytes: $bytes, refs: $refCount, ${mediaUploadStateToWire(uploadState)})';

  static MediaIndexEntry fromLocalMap(Map<String, Object?> map) {
    final sha = map['sha256'];
    final durable = map['durablePath'];
    if (sha is! String || durable is! String) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Media index entry is missing sha256 or durablePath.',
      );
    }
    MediaPaths.validateSha(sha);
    final refs = <String>{
      for (final value in (map['refs'] as List?) ?? const <Object?>[])
        value.toString(),
    };
    final rawRefs = map['refCount'];
    final remote = map['remotePath'];
    return MediaIndexEntry(
      sha256: sha,
      bytes: (map['bytes'] as num?)?.toInt() ?? 0,
      mime: map['mime']?.toString() ?? 'application/octet-stream',
      ext: map['ext']?.toString() ?? 'bin',
      durablePath: durable,
      remotePath: remote is String ? remote : MediaPaths.remoteBlobPath(sha),
      refCount: rawRefs is int ? rawRefs : refs.length,
      refs: refs,
      createdAt: map['createdAt']?.toString(),
      lastSeenAt: map['lastSeenAt']?.toString(),
      uploadState:
          mediaUploadStateFromWire(map['uploadState']?.toString()) ??
          MediaUploadState.pending,
      width: (map['width'] as num?)?.toInt(),
      height: (map['height'] as num?)?.toInt(),
      durationMs: (map['durationMs'] as num?)?.toInt(),
      sourceKind:
          mediaSourceKindFromWire(map['sourceKind']?.toString()) ??
          MediaSourceKind.file,
      parts: (map['parts'] as num?)?.toInt() ?? 1,
      chunkBytes: (map['chunkBytes'] as num?)?.toInt(),
    );
  }
}

/// Encrypted remote index shard metadata. [payload] is JSON-safe and
/// remote-safe by construction; encryption happens in MediaManager.
class MediaIndexShard {
  const MediaIndexShard({
    required this.shardId,
    required this.canonicalPath,
    required this.generation,
    required this.payload,
  });

  final String shardId;
  final String canonicalPath;
  final int generation;
  final Map<String, Object?> payload;

  int get itemCount => (payload['items'] as Map?)?.length ?? 0;

  Map<String, Object?> toMap() => <String, Object?>{
    'shardId': shardId,
    'canonicalPath': canonicalPath,
    'generation': generation,
    'itemCount': itemCount,
    'payload': payload,
  };

  @override
  String toString() =>
      'MediaIndexShard($shardId, items: $itemCount, '
      'generation: $generation)';
}

/// In-memory index. Persistence is an injected concern (later wiring writes
/// `media|<sha>` into `sync_metadata`); this class never opens a Hive box.
class MediaIndex {
  final Map<String, MediaIndexEntry> _entries = <String, MediaIndexEntry>{};

  MediaIndex({Iterable<MediaIndexEntry> entries = const <MediaIndexEntry>[]}) {
    for (final entry in entries) {
      _entries[entry.sha256] = entry;
    }
  }

  Iterable<MediaIndexEntry> get entries => List<MediaIndexEntry>.unmodifiable(
    _entries.values.toList()..sort((a, b) => a.sha256.compareTo(b.sha256)),
  );

  int get length => _entries.length;

  MediaIndexEntry? bySha(String sha) => _entries[sha];

  /// Content-addressed lookup used by reference extraction and restore.
  MediaIndexEntry? byLocalPath(String path) {
    for (final entry in _entries.values) {
      if (entry.durablePath == path) return entry;
    }
    return null;
  }

  /// Idempotent by sha. A second registration with the same sha merges refs
  /// and never creates a second durable path or a second local entry.
  MediaIndexEntry register(MediaIndexEntry entry) {
    MediaPaths.validateSha(entry.sha256);
    final existing = _entries[entry.sha256];
    if (existing == null) {
      _entries[entry.sha256] = entry;
      return entry;
    }
    if (existing.bytes != entry.bytes) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Same media sha reported with two different byte counts.',
      );
    }
    final merged = <String>{...existing.refs, ...entry.refs};
    final updated = existing.copyWith(
      refs: merged,
      refCount: merged.length,
      durablePath: existing.durablePath,
      remotePath: existing.remotePath,
      uploadState:
          entry.uploadState == MediaUploadState.uploaded ||
              existing.uploadState == MediaUploadState.uploaded
          ? MediaUploadState.uploaded
          : existing.uploadState,
      createdAt: existing.createdAt ?? entry.createdAt,
      lastSeenAt: entry.lastSeenAt ?? existing.lastSeenAt,
    );
    _entries[entry.sha256] = updated;
    return updated;
  }

  MediaIndexEntry? addRef(String sha, String refKey) {
    final existing = _entries[sha];
    if (existing == null) return null;
    final refs = <String>{...existing.refs}..add(refKey);
    final updated = existing.copyWith(refs: refs, refCount: refs.length);
    _entries[sha] = updated;
    return updated;
  }

  MediaIndexEntry? removeRef(String sha, String refKey) {
    final existing = _entries[sha];
    if (existing == null) return null;
    final refs = <String>{...existing.refs}..remove(refKey);
    final updated = existing.copyWith(refs: refs, refCount: refs.length);
    _entries[sha] = updated;
    return updated;
  }

  MediaIndexEntry? markParts(String sha, int parts, int? chunkBytes) {
    final existing = _entries[sha];
    if (existing == null) return null;
    final updated = existing.copyWith(parts: parts, chunkBytes: chunkBytes);
    _entries[sha] = updated;
    return updated;
  }

  MediaIndexEntry? markUploadState(String sha, MediaUploadState state) {
    final existing = _entries[sha];
    if (existing == null) return null;
    final updated = existing.copyWith(uploadState: state);
    _entries[sha] = updated;
    return updated;
  }

  /// Deterministic shards, split by item count (Doc 08 §3.2, Doc 10 Phase 13).
  List<MediaIndexShard> buildRemoteShards({
    int maxItems = 100,
    int generation = 1,
    Iterable<MediaIndexEntry>? only,
  }) {
    if (maxItems <= 0) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Media index shard size must be positive.',
      );
    }
    final ordered = (only ?? entries).toList()
      ..sort((a, b) => a.sha256.compareTo(b.sha256));
    final shards = <MediaIndexShard>[];
    for (var start = 0; start < ordered.length; start += maxItems) {
      final slice = ordered.skip(start).take(maxItems).toList();
      final shardId = 'shard-${(start ~/ maxItems).toString().padLeft(3, '0')}';
      final payload = <String, Object?>{
        'kind': 'lifeos.media-index-shard',
        'v': 1,
        'generation': generation,
        'shardId': shardId,
        'count': slice.length,
        'items': <String, Object?>{
          for (final entry in slice) entry.sha256: entry.toRemoteMap(),
        },
      };
      assertNoAbsolutePaths(payload);
      shards.add(
        MediaIndexShard(
          shardId: shardId,
          canonicalPath: MediaPaths.remoteIndexPath(shardId),
          generation: generation,
          payload: payload,
        ),
      );
    }
    return shards;
  }

  /// Local snapshot for an injected store. May contain absolute paths; never
  /// hand this map to a transport.
  Map<String, Object?> toLocalSnapshot() => <String, Object?>{
    'kind': 'lifeos.media-index-local',
    'v': 1,
    'count': _entries.length,
    'items': <String, Object?>{
      for (final entry in entries) entry.sha256: entry.toLocalMap(),
    },
  };

  static MediaIndex fromLocalSnapshot(Map<String, Object?> snapshot) {
    final rawItems = snapshot['items'];
    if (rawItems is! Map) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Media index snapshot has no items map.',
      );
    }
    return MediaIndex(
      entries: [
        for (final entry in rawItems.entries)
          if (entry.value is Map)
            MediaIndexEntry.fromLocalMap(
              (entry.value as Map).cast<String, Object?>(),
            ),
      ],
    );
  }

  /// Convenience for reference extraction: device path -> sha.
  Map<String, String> shaByLocalPath() => <String, String>{
    for (final entry in _entries.values) entry.durablePath: entry.sha256,
  };
}

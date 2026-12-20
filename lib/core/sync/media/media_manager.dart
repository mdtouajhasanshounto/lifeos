/// Phase 13 — encrypted, content-addressed media backup and restore.
///
/// Every remote boundary is injected: [MediaRemotePort] replaces a
/// `RemoteTransport`, and [MediaEncryptor]/[MediaDecryptor] replace a live
/// `EncryptionService`. Nothing here opens Hive, makes a network call, or
/// changes an existing serializer. [mediaRefsFrom] and [applyRefs] are the
/// explicit bridge APIs for later wiring.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../sync_status.dart';
import 'media_hasher.dart';
import 'media_index.dart';

/// 50 MB GitHub per-blob threshold (Doc 08 §9). Larger files are chunked,
/// never deferred.
const int mediaUploadLimitBytes = 50 * 1024 * 1024;

/// Default chunk size for large media. Each chunk is encrypted and
/// published separately, so a failed/interrupted upload resumes from the
/// first missing chunk instead of restarting the whole file.
const int mediaChunkBytes = 8 * 1024 * 1024;

/// Remote path of chunk [index] of a chunked blob.
String mediaPartPath(String remotePath, int index) =>
    '$remotePath.part${index.toString().padLeft(4, '0')}';

/// How many chunks [bytes] splits into at [chunkBytes] (at least 1).
int mediaPartCount(int bytes, int chunkBytes) =>
    bytes <= 0 ? 1 : (bytes + chunkBytes - 1) ~/ chunkBytes;

enum MediaRemotePriority { metadata, media }

class MediaRemoteChange {
  const MediaRemoteChange({
    required this.path,
    required this.bytes,
    this.priority = MediaRemotePriority.media,
  });

  /// Relative remote path only (`lifeos/media/…`).
  final String path;
  final Uint8List bytes;
  final MediaRemotePriority priority;

  @override
  String toString() =>
      'MediaRemoteChange(${bytes.length} B, '
      '${priority.name}, path: ${path.startsWith('lifeos/') ? 'remote' : 'invalid'})';
}

class MediaRemoteIndexBlob {
  const MediaRemoteIndexBlob({
    required this.canonicalPath,
    required this.bytes,
  });

  final String canonicalPath;
  final Uint8List bytes;
}

/// RemoteTransport-like port: encrypted blobs in, encrypted blobs out. The
/// implementation decides how a publish becomes a commit; this layer never
/// sees a URL, token, branch, device path or plaintext payload.
abstract interface class MediaRemotePort {
  Future<List<MediaRemoteIndexBlob>> readIndex();

  Future<Uint8List?> readBlob(String remotePath);

  Future<void> publish(Iterable<MediaRemoteChange> changes);
}

/// Optional capability: cheap existence check used to resume a chunked
/// upload without re-publishing chunks that already landed. Ports without
/// it still work — chunks are simply re-published (idempotent overwrite).
abstract interface class MediaRemoteExistencePort {
  Future<bool> exists(String remotePath);
}

typedef MediaEncryptor = Future<Uint8List> Function(
  List<int> plaintext,
  String canonicalPath,
);

typedef MediaDecryptor = Future<List<int>> Function(
  Uint8List bytes,
  String canonicalPath,
);

typedef MediaOpenProbe = Future<bool> Function(String path);

/// A sha-based reference extracted from a record. [fieldPath] is structural
/// (`[0].path`), never a device path; [toMap] is safe to log or serialize.
class MediaRef {
  const MediaRef({
    required this.refKey,
    required this.fieldPath,
    required this.field,
    required this.sha256,
    this.bytes,
    this.mime,
  });

  final String refKey;
  final String fieldPath;
  final String field;
  final String sha256;
  final int? bytes;
  final String? mime;

  Map<String, Object?> toMap() => <String, Object?>{
    'refKey': refKey,
    'fieldPath': fieldPath,
    'field': field,
    'sha256': sha256,
    if (bytes != null) 'bytes': bytes,
    if (mime != null) 'mime': mime,
  };

  @override
  String toString() =>
      'MediaRef(${sha256.substring(0, 8)}, field: $field, path: $fieldPath)';
}

const Set<String> _pathFields = <String>{
  'path',
  'filePath',
  'imagePath',
  'backgroundImagePath',
  'coverImagePath',
  'attachmentPath',
};

const Set<String> _shaFields = <String>{
  'sha256',
  'imageSha256',
  'backgroundImageSha256',
  'coverImageSha256',
  'fileSha256',
  'attachmentSha256',
};

/// Placeholder marker for a missing blob. It is a URI, not a file path, and no
/// empty file is ever fabricated (Doc 08 §10).
const String mediaMissingPlaceholder = 'lifeos://media-missing';

bool _isSha(String value) {
  try {
    MediaPaths.validateSha(value);
    return true;
  } on SyncException {
    return false;
  }
}

String _childPath(String parent, String key) =>
    parent.isEmpty ? key : '$parent.$key';

String _indexedPath(String parent, int index) => '$parent[$index]';

void _walkMediaFields(
  Object? value,
  String path,
  void Function(
    String fieldPath,
    String field,
    String value,
    Map<String, Object?> siblings,
  )
  visit,
) {
  if (value is Map) {
    final siblings = <String, Object?>{
      for (final entry in value.entries) entry.key.toString(): entry.value,
    };
    for (final entry in value.entries) {
      final key = entry.key.toString();
      final child = _childPath(path, key);
      final fieldValue = entry.value;
      if (_pathFields.contains(key) && fieldValue is String) {
        visit(child, key, fieldValue, siblings);
      }
      _walkMediaFields(entry.value, child, visit);
    }
    return;
  }
  if (value is List) {
    for (var i = 0; i < value.length; i++) {
      _walkMediaFields(value[i], _indexedPath(path, i), visit);
    }
  }
}

String? _shaFromSiblings(Map<String, Object?> siblings) {
  for (final field in _shaFields) {
    final value = siblings[field];
    if (value is String && _isSha(value)) return value;
  }
  return null;
}

/// Explicit bridge API: walks a raw Hive-shaped value and returns sha refs.
/// Local paths are used only as lookup keys in [shaByPath]; they are never
/// copied into the emitted refs.
List<MediaRef> mediaRefsFrom(
  Object? raw, {
  required String refKey,
  Map<String, String> shaByPath = const <String, String>{},
}) {
  final out = <MediaRef>[];
  _walkMediaFields(raw, '', (fieldPath, field, value, siblings) {
    final sha =
        _shaFromSiblings(siblings) ??
        (_isSha(value) ? value : null) ??
        shaByPath[value];
    if (sha == null) return;
    out.add(
      MediaRef(
        refKey: refKey,
        fieldPath: fieldPath,
        field: field,
        sha256: sha,
        bytes: (siblings['bytes'] as num?)?.toInt(),
        mime: siblings['mime']?.toString(),
      ),
    );
  });
  return out;
}

abstract interface class MediaPathResolver {
  /// Returns a device-local durable path for [sha], or null when absent.
  String? resolve(String sha);
}

class MediaIndexPathResolver implements MediaPathResolver {
  const MediaIndexPathResolver(this.index);

  final MediaIndex index;

  @override
  String? resolve(String sha) => index.bySha(sha)?.durablePath;
}

class MediaApplyReport {
  MediaApplyReport({
    this.rewritten = 0,
    this.missing = 0,
    this.failedOpen = 0,
    Set<String>? missingShas,
  }) : missingShas = missingShas ?? <String>{};

  int rewritten;
  int missing;
  int failedOpen;
  Set<String> missingShas;

  Map<String, Object?> toMap() => <String, Object?>{
    'rewritten': rewritten,
    'missing': missing,
    'failedOpen': failedOpen,
    'missingShas': missingShas.toList()..sort(),
  };

  @override
  String toString() =>
      'MediaApplyReport(rewritten: $rewritten, '
      'missing: $missing, failedOpen: $failedOpen)';
}

class MediaApplyResult {
  const MediaApplyResult(this.value, this.report);

  /// Deep copy of the input with path fields rewritten; input is untouched.
  final Object? value;
  final MediaApplyReport report;
}

/// Explicit bridge API: rewrites path fields from sha refs using an injected
/// resolver and opener. Every candidate is opened before its ref is accepted;
/// unresolved shas become placeholders, never fabricated files.
Future<MediaApplyResult> applyRefs(
  Object? raw, {
  required MediaPathResolver pathResolver,
  required MediaOpenProbe openProbe,
  Iterable<MediaRef>? refs,
  bool placeholderOnMissing = true,
}) async {
  final allowed = refs == null
      ? null
      : <String>{for (final ref in refs) ref.fieldPath};
  final refByPath = <String, MediaRef>{
    for (final ref in refs ?? const <MediaRef>[]) ref.fieldPath: ref,
  };
  final report = MediaApplyReport();

  Future<Object?> visit(Object? value, String path) async {
    if (value is Map) {
      final siblings = <String, Object?>{
        for (final entry in value.entries) entry.key.toString(): entry.value,
      };
      final out = <dynamic, dynamic>{};
      for (final entry in value.entries) {
        final key = entry.key.toString();
        final child = _childPath(path, key);
        if (_pathFields.contains(key) &&
            entry.value is String &&
            (allowed == null || allowed.contains(child))) {
          final ref = refByPath[child];
          final sha =
              ref?.sha256 ??
              _shaFromSiblings(siblings) ??
              (_isSha(entry.value as String) ? entry.value as String : null);
          if (sha == null) {
            report.missing++;
            out[entry.key] = placeholderOnMissing
                ? mediaMissingPlaceholder
                : entry.value;
            continue;
          }
          final resolved = pathResolver.resolve(sha);
          if (resolved == null) {
            report.missing++;
            report.missingShas.add(sha);
            out[entry.key] = placeholderOnMissing
                ? '$mediaMissingPlaceholder/$sha'
                : entry.value;
            continue;
          }
          if (!await openProbe(resolved)) {
            report.failedOpen++;
            out[entry.key] = placeholderOnMissing
                ? '$mediaMissingPlaceholder/$sha'
                : entry.value;
            continue;
          }
          out[entry.key] = resolved;
          report.rewritten++;
          continue;
        }
        out[entry.key] = await visit(entry.value, child);
      }
      return out;
    }
    if (value is List) {
      return <Object?>[
        for (var i = 0; i < value.length; i++)
          await visit(value[i], _indexedPath(path, i)),
      ];
    }
    return value;
  }

  final rewritten = await visit(raw, '');
  return MediaApplyResult(rewritten, report);
}

class MediaRemoteItem {
  const MediaRemoteItem({
    required this.sha256,
    required this.path,
    required this.bytes,
    required this.ext,
    required this.mime,
    this.parts = 1,
    this.chunkBytes,
  });

  final String sha256;
  final String path;
  final int bytes;
  final String ext;
  final String mime;

  /// >1 for a chunked blob; chunks live at [mediaPartPath] paths.
  final int parts;
  final int? chunkBytes;
}

class MediaUploadReport {
  MediaUploadReport({
    required this.enabled,
    this.uploaded = 0,
    this.deduped = 0,
    this.deferred = 0,
    this.failed = 0,
    this.publishedChanges = 0,
    this.uploadedParts = 0,
    this.resumedParts = 0,
    Set<String>? deferredShas,
    Set<String>? failedShas,
  }) : deferredShas = deferredShas ?? <String>{},
       failedShas = failedShas ?? <String>{};

  final bool enabled;
  int uploaded;
  int deduped;
  int deferred;
  int failed;
  int publishedChanges;

  /// Chunks published in this run / skipped because a previous interrupted
  /// run had already published them (resume evidence).
  int uploadedParts;
  int resumedParts;
  final Set<String> deferredShas;
  final Set<String> failedShas;

  bool get ok => failed == 0;

  Map<String, Object?> toMap() => <String, Object?>{
    'enabled': enabled,
    'uploaded': uploaded,
    'deduped': deduped,
    'deferred': deferred,
    'failed': failed,
    'publishedChanges': publishedChanges,
    'uploadedParts': uploadedParts,
    'resumedParts': resumedParts,
    'deferredShas': deferredShas.toList()..sort(),
    'failedShas': failedShas.toList()..sort(),
  };

  @override
  String toString() =>
      'MediaUploadReport(uploaded: $uploaded, '
      'deduped: $deduped, deferred: $deferred, failed: $failed)';
}

class MediaRestoreReport {
  MediaRestoreReport({
    required this.enabled,
    this.downloaded = 0,
    this.skippedExisting = 0,
    this.rewritten = 0,
    this.missing = 0,
    this.failedVerify = 0,
    Set<String>? missingShas,
    Set<String>? failedShas,
  }) : missingShas = missingShas ?? <String>{},
       failedShas = failedShas ?? <String>{};

  final bool enabled;
  int downloaded;
  int skippedExisting;
  int rewritten;
  int missing;
  int failedVerify;
  Set<String> missingShas;
  Set<String> failedShas;

  bool get ok => failedVerify == 0;

  Map<String, Object?> toMap() => <String, Object?>{
    'enabled': enabled,
    'downloaded': downloaded,
    'skippedExisting': skippedExisting,
    'rewritten': rewritten,
    'missing': missing,
    'failedVerify': failedVerify,
    'missingShas': missingShas.toList()..sort(),
    'failedShas': failedShas.toList()..sort(),
  };

  @override
  String toString() =>
      'MediaRestoreReport(downloaded: $downloaded, '
      'skipped: $skippedExisting, rewritten: $rewritten, '
      'missing: $missing, failedVerify: $failedVerify)';
}

class MediaManager {
  MediaManager({
    required this.root,
    required this.index,
    required this.files,
    required this.remote,
    required this.encrypt,
    required this.decrypt,
    MediaPathResolver? pathResolver,
    MediaHasher? hasher,
    this.enabled = false,
    this.maxBlobBytes = mediaUploadLimitBytes,
    this.chunkBytes = mediaChunkBytes,
    this.maxShardItems = 100,
    this.generation = 1,
  }) : hasher = hasher ?? const MediaHasher(),
       pathResolver = pathResolver ?? MediaIndexPathResolver(index);

  final String root;
  final MediaIndex index;
  final MediaFilePort files;
  final MediaRemotePort remote;
  final MediaEncryptor encrypt;
  final MediaDecryptor decrypt;
  final MediaPathResolver pathResolver;
  final MediaHasher hasher;
  final bool enabled;
  final int maxBlobBytes;

  /// Chunk size for files larger than this (capped by [maxBlobBytes]).
  final int chunkBytes;
  final int maxShardItems;
  final int generation;

  /// Encrypts and uploads only missing shas. A second run publishes no media
  /// blob for a sha already present in the remote index.
  ///
  /// Large files are split into [chunkBytes] chunks; every chunk (and every
  /// single-blob file) is published immediately, one publish per chunk, so
  /// a network failure mid-file keeps the chunks that already landed. The
  /// next run sees them through [MediaRemoteExistencePort] (when the port
  /// supports it) and resumes from the first missing chunk. The encrypted
  /// index shards are published last, after all blobs they reference.
  Future<MediaUploadReport> upload() async {
    final report = MediaUploadReport(enabled: enabled);
    if (!enabled) return report;

    final remoteItems = await _readRemoteIndex();
    final effectiveChunk = chunkBytes < maxBlobBytes
        ? chunkBytes
        : maxBlobBytes;
    for (final entry in index.entries) {
      final sha = entry.sha256;
      if (remoteItems.containsKey(sha)) {
        report.deduped++;
        index.markUploadState(sha, MediaUploadState.uploaded);
        continue;
      }
      try {
        final plaintext = await files.readBytes(entry.durablePath);
        final digest = await hasher.hashBytes(plaintext);
        if (digest.sha256 != sha || digest.bytes != entry.bytes) {
          report.failed++;
          report.failedShas.add(sha);
          index.markUploadState(sha, MediaUploadState.failed);
          continue;
        }
        final parts = mediaPartCount(plaintext.length, effectiveChunk);
        index.markParts(sha, parts, parts > 1 ? effectiveChunk : null);
        index.markUploadState(sha, MediaUploadState.uploading);
        for (var part = 0; part < parts; part++) {
          final partPath = parts == 1
              ? entry.remotePath
              : mediaPartPath(entry.remotePath, part);
          if (parts > 1 && remote is MediaRemoteExistencePort) {
            if (await (remote as MediaRemoteExistencePort).exists(partPath)) {
              report.resumedParts++;
              continue;
            }
          }
          final from = part * effectiveChunk;
          final to = from + effectiveChunk > plaintext.length
              ? plaintext.length
              : from + effectiveChunk;
          final cipher = await encrypt(plaintext.sublist(from, to), partPath);
          final change = MediaRemoteChange(path: partPath, bytes: cipher);
          assertNoAbsolutePaths(<String, Object?>{'path': change.path});
          await remote.publish(<MediaRemoteChange>[change]);
          report.publishedChanges++;
          report.uploadedParts++;
        }
        index.markUploadState(sha, MediaUploadState.uploaded);
        report.uploaded++;
      } catch (_) {
        report.failed++;
        report.failedShas.add(sha);
        index.markUploadState(sha, MediaUploadState.failed);
      }
    }

    final uploadedShas = <String>{
      ...remoteItems.keys,
      for (final entry in index.entries)
        if (entry.uploadState == MediaUploadState.uploaded) entry.sha256,
    };
    final shards = index.buildRemoteShards(
      maxItems: maxShardItems,
      generation: generation,
      only: index.entries.where((entry) => uploadedShas.contains(entry.sha256)),
    );
    final changes = <MediaRemoteChange>[];
    for (final shard in shards) {
      final plaintext = Uint8List.fromList(
        utf8.encode(jsonEncode(shard.payload)),
      );
      final cipher = await encrypt(plaintext, shard.canonicalPath);
      changes.add(
        MediaRemoteChange(
          path: shard.canonicalPath,
          bytes: cipher,
          priority: MediaRemotePriority.metadata,
        ),
      );
    }
    for (final change in changes) {
      assertNoAbsolutePaths(<String, Object?>{'path': change.path});
    }
    if (changes.isNotEmpty) await remote.publish(changes);
    report.publishedChanges += changes.length;
    return report;
  }

  /// Downloads only the requested shas, verifies plaintext against the sha,
  /// then rewrites record path fields through [applyRefs].
  Future<MediaRestoreReport> restore(
    Iterable<String> requestedShas, {
    Object? raw,
    String refKey = 'restore',
    bool placeholderOnMissing = true,
  }) async {
    final report = MediaRestoreReport(enabled: enabled);
    if (!enabled) return report;

    final remoteItems = await _readRemoteIndex();
    for (final sha in requestedShas.toSet()) {
      try {
        MediaPaths.validateSha(sha);
      } on SyncException {
        report.failedVerify++;
        report.failedShas.add('invalid_sha');
        continue;
      }
      final local = index.bySha(sha);
      if (local != null &&
          await files.exists(local.durablePath) &&
          (await files.hash(local.durablePath)).sha256 == sha) {
        report.skippedExisting++;
        continue;
      }
      final item = remoteItems[sha];
      if (item == null) {
        report.missing++;
        report.missingShas.add(sha);
        continue;
      }
      // Chunked blobs: fetch + decrypt every part in order and join.
      // A missing part is reported as missing media, never fabricated.
      final plainParts = <List<int>>[];
      var missingPart = false;
      try {
        for (var part = 0; part < item.parts; part++) {
          final partPath = item.parts == 1
              ? item.path
              : mediaPartPath(item.path, part);
          final cipher = await remote.readBlob(partPath);
          if (cipher == null) {
            missingPart = true;
            break;
          }
          plainParts.add(await decrypt(cipher, partPath));
        }
      } catch (_) {
        report.failedVerify++;
        report.failedShas.add(sha);
        continue;
      }
      if (missingPart) {
        report.missing++;
        report.missingShas.add(sha);
        continue;
      }
      try {
        final plaintext = Uint8List.fromList(<int>[
          for (final part in plainParts) ...part,
        ]);
        final digest = await hasher.hashBytes(plaintext);
        if (digest.sha256 != sha || digest.bytes != item.bytes) {
          report.failedVerify++;
          report.failedShas.add(sha);
          continue;
        }
        final durable = MediaPaths.durablePath(root, sha: sha, ext: item.ext);
        final stage = MediaPaths.stagingPath(root, 'restore-$sha');
        await files.writeBytes(stage, plaintext);
        final staged = await files.hash(stage);
        if (staged.sha256 != sha) {
          report.failedVerify++;
          report.failedShas.add(sha);
          continue;
        }
        if (!await files.exists(durable)) await files.rename(stage, durable);
        index.register(
          MediaIndexEntry(
            sha256: sha,
            bytes: digest.bytes,
            mime: item.mime,
            ext: item.ext,
            durablePath: durable,
            remotePath: item.path,
            createdAt: DateTime.now().toUtc().toIso8601String(),
            lastSeenAt: DateTime.now().toUtc().toIso8601String(),
            uploadState: MediaUploadState.uploaded,
            parts: item.parts,
            chunkBytes: item.chunkBytes,
          ),
        );
        report.downloaded++;
      } catch (_) {
        report.failedVerify++;
        report.failedShas.add(sha);
      }
    }

    if (raw != null) {
      final applied = await applyRefs(
        raw,
        pathResolver: pathResolver,
        openProbe: files.openForProbe,
        refs: mediaRefsFrom(
          raw,
          refKey: refKey,
          shaByPath: index.shaByLocalPath(),
        ),
        placeholderOnMissing: placeholderOnMissing,
      );
      report.rewritten = applied.report.rewritten;
      report.missing += applied.report.missing;
      report.missingShas.addAll(applied.report.missingShas);
    }
    return report;
  }

  Future<Map<String, MediaRemoteItem>> _readRemoteIndex() async {
    final items = <String, MediaRemoteItem>{};
    for (final blob in await remote.readIndex()) {
      final plaintext = await decrypt(blob.bytes, blob.canonicalPath);
      final decoded = jsonDecode(utf8.decode(plaintext));
      if (decoded is! Map) {
        throw const SyncException(
          SyncErrorCodes.transportMalformedResponse,
          'Remote media index shard is not a map.',
        );
      }
      final rawItems = decoded['items'];
      if (rawItems is! Map) continue;
      for (final entry in rawItems.entries) {
        final sha = entry.key.toString();
        MediaPaths.validateSha(sha);
        if (entry.value is! Map) continue;
        final map = (entry.value as Map).cast<String, Object?>();
        final path = map['path'];
        if (path is! String || MediaPaths.isAbsoluteLocal(path)) {
          throw const SyncException(
            SyncErrorCodes.privacyViolation,
            'Remote media item has a malformed blob path.',
          );
        }
        items[sha] = MediaRemoteItem(
          sha256: sha,
          path: path,
          bytes: (map['bytes'] as num?)?.toInt() ?? 0,
          ext: map['ext']?.toString() ?? 'bin',
          mime: map['mime']?.toString() ?? 'application/octet-stream',
          parts: (map['parts'] as num?)?.toInt() ?? 1,
          chunkBytes: (map['chunkBytes'] as num?)?.toInt(),
        );
      }
    }
    return items;
  }
}

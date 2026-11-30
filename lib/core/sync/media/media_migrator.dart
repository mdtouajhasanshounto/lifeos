/// Phase 12 — Decision 4 verified media migration (Doc 08 §5).
///
/// Order is fixed: identify → copy → hash verify → publish → re-verify → ref
/// update → reopen validate → delete old. The migrator never deletes a real
/// file itself: both staged-part cleanup and original removal go through the
/// explicitly injected [MediaDeleter]. With the flag off nothing is read or
/// written. Failures leave the original byte-for-byte intact.
library;

import 'dart:convert';
import 'dart:io';

import '../sync_status.dart';
import 'media_hasher.dart';
import 'media_index.dart';

enum MediaDeletionKind { stagedPart, original }

/// Production wiring supplies a real deleter; tests supply a recorder. This is
/// the only way anything under a media path can be removed.
typedef MediaDeleter = Future<void> Function(
  String path,
  MediaDeletionKind kind,
);

/// Returns free bytes for the volume holding [path]. No dart:io API exposes
/// this portably, so the probe is injected and absent means "do not migrate".
typedef MediaFreeSpaceProbe = Future<int> Function(String path);

typedef MediaOpenProbe = Future<bool> Function(String path);

enum MediaMigrationStep {
  identified,
  copied,
  verified,
  published,
  refUpdated,
  refValidated,
  indexed,
  committed,
}

/// Injected interruption point. Throwing it stops the run at that exact step
/// and leaves all state as it was at that moment; rerunning is idempotent.
class MediaInterruptedException extends SyncException {
  MediaInterruptedException(MediaMigrationStep step)
    : super(
        SyncErrorCodes.invalidState,
        'Media migration interrupted at ${step.name}.',
        details: <String, Object?>{'step': step.name},
      );
}

/// A typed Hive record field that points at one media file.
class MediaRefTarget {
  const MediaRefTarget({
    required this.refKey,
    required this.box,
    required this.key,
    required this.pathField,
    this.shaField,
    this.ext,
    this.mime,
    this.sourceKind = MediaSourceKind.file,
    this.expectedSha,
    this.bytes,
    this.width,
    this.height,
    this.durationMs,
  });

  /// Stable logical key used by the journal and index; never a device path.
  final String refKey;
  final String box;
  final Object key;
  final String pathField;
  final String? shaField;
  final String? ext;
  final String? mime;
  final MediaSourceKind sourceKind;
  final String? expectedSha;
  final int? bytes;
  final int? width;
  final int? height;
  final int? durationMs;
}

/// Read/write port for user-record media fields. Future wiring implements this
/// on top of Hive without changing any existing serializer or model adapter.
abstract interface class MediaRefPort {
  Future<String?> readPath(String box, Object key, String pathField);

  Future<void> writePath({
    required String box,
    required Object key,
    required String pathField,
    required String path,
    String? shaField,
    String? sha256,
  });
}

enum MediaJournalState { intent, prepared, committed, aborted, failed }

class MediaJournalEntry {
  const MediaJournalEntry({
    required this.refKey,
    required this.sha256,
    required this.ext,
    required this.state,
    this.attempts = 0,
  });

  final String refKey;
  final String sha256;
  final String ext;
  final MediaJournalState state;
  final int attempts;

  MediaJournalEntry copyWith({MediaJournalState? state, int? attempts}) =>
      MediaJournalEntry(
        refKey: refKey,
        sha256: sha256,
        ext: ext,
        state: state ?? this.state,
        attempts: attempts ?? this.attempts,
      );

  /// No absolute paths, no record values — only logical identifiers.
  Map<String, Object?> toMap() => <String, Object?>{
    'refKey': refKey,
    'sha256': sha256,
    'ext': ext,
    'state': state.name,
    'attempts': attempts,
  };

  @override
  String toString() =>
      'MediaJournalEntry(${sha256.length <= 8 ? sha256 : sha256.substring(0, 8)}, '
      'state: ${state.name}, attempts: $attempts)';
}

abstract interface class MediaJournal {
  Future<void> put(MediaJournalEntry entry);

  Future<MediaJournalEntry?> findByRef(String refKey);

  Future<Iterable<MediaJournalEntry>> pending();
}

class InMemoryMediaJournal implements MediaJournal {
  final Map<String, MediaJournalEntry> _entries = <String, MediaJournalEntry>{};

  @override
  Future<void> put(MediaJournalEntry entry) async {
    _entries[entry.refKey] = entry;
  }

  @override
  Future<MediaJournalEntry?> findByRef(String refKey) async => _entries[refKey];

  @override
  Future<Iterable<MediaJournalEntry>> pending() async => _entries.values.where(
    (entry) =>
        entry.state == MediaJournalState.intent ||
        entry.state == MediaJournalState.prepared,
  );
}

enum MediaMigrationStatus {
  migrated,
  alreadyMigrated,
  missing,
  failed,
  disabled,
}

class MediaMigrationIssue {
  const MediaMigrationIssue(this.refKey, this.code);

  final String refKey;
  final String code;

  Map<String, Object?> toMap() => <String, Object?>{
    'refKey': refKey,
    'code': code,
  };

  @override
  String toString() => 'MediaMigrationIssue($code)';
}

class MediaMigrationResult {
  const MediaMigrationResult(
    this.status,
    this.refKey, {
    this.sha256,
    this.code,
  });

  final MediaMigrationStatus status;
  final String refKey;
  final String? sha256;
  final String? code;
}

class MediaMigrationReport {
  MediaMigrationReport({
    required this.enabled,
    this.migrated = 0,
    this.alreadyMigrated = 0,
    this.missing = 0,
    this.failed = 0,
    this.deletedOriginals = 0,
    List<MediaMigrationResult>? results,
    List<MediaMigrationIssue>? issues,
  }) : results = results ?? <MediaMigrationResult>[],
       issues = issues ?? <MediaMigrationIssue>[];

  final bool enabled;
  int migrated;
  int alreadyMigrated;
  int missing;
  int failed;
  int deletedOriginals;
  final List<MediaMigrationResult> results;
  final List<MediaMigrationIssue> issues;

  bool get ok => failed == 0;

  Map<String, Object?> toMap() => <String, Object?>{
    'enabled': enabled,
    'migrated': migrated,
    'alreadyMigrated': alreadyMigrated,
    'missing': missing,
    'failed': failed,
    'deletedOriginals': deletedOriginals,
    'issues': [for (final issue in issues) issue.toMap()],
  };

  @override
  String toString() =>
      'MediaMigrationReport(migrated: $migrated, '
      'already: $alreadyMigrated, missing: $missing, failed: $failed)';
}

class MediaMigrator {
  MediaMigrator({
    required this.root,
    required this.files,
    required this.refs,
    required this.index,
    required this.journal,
    required this.delete,
    this.freeSpace,
    this.isCachePath,
    this.hasOtherRefs,
    MediaOpenProbe? openProbe,
    this.stepHook,
    this.enabled = false,
    this.minFreeMarginBytes = 0,
  }) : openProbe = openProbe ?? files.openForProbe;

  /// Durable root, e.g. `<app-documents>/lifeos_media`.
  final String root;
  final MediaFilePort files;
  final MediaRefPort refs;
  final MediaIndex index;
  final MediaJournal journal;
  final MediaDeleter delete;
  final MediaFreeSpaceProbe? freeSpace;
  final bool Function(String oldPath)? isCachePath;
  final Future<bool> Function(String oldPath)? hasOtherRefs;
  final MediaOpenProbe openProbe;
  final Future<void> Function(
    MediaMigrationStep step,
    String refKey,
    String sha256,
  )?
  stepHook;
  final bool enabled;
  final int minFreeMarginBytes;

  Future<MediaMigrationReport> migrate(Iterable<MediaRefTarget> targets) async {
    final report = MediaMigrationReport(enabled: enabled);
    if (!enabled) {
      for (final target in targets) {
        report.results.add(
          MediaMigrationResult(MediaMigrationStatus.disabled, target.refKey),
        );
      }
      return report;
    }
    await Directory(MediaPaths.incomingDir(root)).create(recursive: true);
    for (final target in targets) {
      try {
        final result = await _migrateOne(target, report);
        report.results.add(result);
        switch (result.status) {
          case MediaMigrationStatus.migrated:
            report.migrated++;
          case MediaMigrationStatus.alreadyMigrated:
            report.alreadyMigrated++;
          case MediaMigrationStatus.missing:
            report.missing++;
            report.issues.add(
              MediaMigrationIssue(target.refKey, SyncErrorCodes.corruptRecord),
            );
          case MediaMigrationStatus.failed:
            report.failed++;
            report.issues.add(
              MediaMigrationIssue(
                target.refKey,
                result.code ?? SyncErrorCodes.invalidState,
              ),
            );
          case MediaMigrationStatus.disabled:
            break;
        }
      } on MediaInterruptedException {
        rethrow;
      } catch (error) {
        report.failed++;
        report.issues.add(
          MediaMigrationIssue(
            target.refKey,
            error is SyncException ? error.code : SyncErrorCodes.invalidState,
          ),
        );
      }
    }
    return report;
  }

  Future<MediaMigrationResult> _migrateOne(
    MediaRefTarget target,
    MediaMigrationReport report,
  ) async {
    final currentPath = await refs.readPath(
      target.box,
      target.key,
      target.pathField,
    );
    final pending = await journal.findByRef(target.refKey);
    if (currentPath == null || currentPath.isEmpty) {
      return MediaMigrationResult(
        MediaMigrationStatus.missing,
        target.refKey,
        code: SyncErrorCodes.corruptRecord,
      );
    }

    // Resume after a crash between publish and ref/index: an open journal plus
    // a verified published file is enough; never copy the source a second time.
    if (pending != null &&
        (pending.state == MediaJournalState.intent ||
            pending.state == MediaJournalState.prepared)) {
      try {
        final candidate = MediaPaths.durablePath(
          root,
          sha: pending.sha256,
          ext: pending.ext,
        );
        if (await files.exists(candidate) &&
            (await files.hash(candidate)).sha256 == pending.sha256) {
          return await _finishFromPublished(
            target,
            pending.sha256,
            candidate,
            report,
            oldPath: currentPath,
          );
        }
      } on SyncException {
        // Unverifiable journal candidate: fall through and re-plan from source.
      }
    }

    // A ref that already points into the durable root is resume/rechecked work:
    // never copy again, just rebuild the index and finish the journal.
    final currentSha = _shaFromDurablePath(currentPath);
    if (currentSha != null) {
      return _finishFromPublished(target, currentSha, currentPath, report);
    }

    final exists = await files.exists(currentPath);
    if (!exists) {
      // Crash after publish but before ref: the journal carries the sha so a
      // rerun can re-point the ref without needing the vanished source.
      if (pending != null) {
        final candidate = MediaPaths.durablePath(
          root,
          sha: pending.sha256,
          ext: pending.ext,
        );
        if (await files.exists(candidate)) {
          return await _finishFromPublished(
            target,
            pending.sha256,
            candidate,
            report,
            oldPath: currentPath,
          );
        }
      }
      return MediaMigrationResult(
        MediaMigrationStatus.missing,
        target.refKey,
        code: SyncErrorCodes.corruptRecord,
      );
    }

    final sourceBytes = await files.length(currentPath);
    final probe = freeSpace;
    if (probe != null) {
      final available = await probe(root);
      if (available < sourceBytes + minFreeMarginBytes) {
        await journal.put(
          (pending ?? _newJournalEntry(target, '')).copyWith(
            state: MediaJournalState.failed,
          ),
        );
        return MediaMigrationResult(
          MediaMigrationStatus.failed,
          target.refKey,
          code: SyncErrorCodes.payloadTooLarge,
        );
      }
    }

    final token = _digestOf(target.refKey);
    final partPath = MediaPaths.stagingPath(root, token);
    if (await files.exists(partPath)) {
      await delete(partPath, MediaDeletionKind.stagedPart);
    }
    await journal.put(
      (pending ?? _newJournalEntry(target, '')).copyWith(
        state: MediaJournalState.intent,
        attempts: (pending?.attempts ?? 0) + 1,
      ),
    );
    await _step(MediaMigrationStep.identified, target.refKey, '');

    final sourceDigest = await files.copyAndHash(currentPath, partPath);
    await _step(MediaMigrationStep.copied, target.refKey, sourceDigest.sha256);
    final stagedDigest = await files.hash(partPath);
    if (sourceDigest.sha256 != stagedDigest.sha256 ||
        sourceDigest.bytes != stagedDigest.bytes ||
        (target.expectedSha != null &&
            target.expectedSha != sourceDigest.sha256)) {
      await delete(partPath, MediaDeletionKind.stagedPart);
      await journal.put(
        (await journal.findByRef(target.refKey) ??
                _newJournalEntry(target, sourceDigest.sha256))
            .copyWith(state: MediaJournalState.failed),
      );
      return MediaMigrationResult(
        MediaMigrationStatus.failed,
        target.refKey,
        code: SyncErrorCodes.corruptRecord,
      );
    }
    await _step(
      MediaMigrationStep.verified,
      target.refKey,
      sourceDigest.sha256,
    );

    final sha = sourceDigest.sha256;
    final ext = target.ext ?? MediaPaths.extensionOf(currentPath);
    final finalPath = MediaPaths.durablePath(root, sha: sha, ext: ext);
    await journal.put(
      _newJournalEntry(
        target,
        sha,
        ext: ext,
      ).copyWith(state: MediaJournalState.prepared),
    );

    if (await files.exists(finalPath)) {
      final existing = await files.hash(finalPath);
      if (existing.sha256 != sha || existing.bytes != sourceDigest.bytes) {
        await delete(partPath, MediaDeletionKind.stagedPart);
        return MediaMigrationResult(
          MediaMigrationStatus.failed,
          target.refKey,
          sha256: sha,
          code: SyncErrorCodes.corruptRecord,
        );
      }
      // Same content, different path: hash dedupe, one durable file only.
      await delete(partPath, MediaDeletionKind.stagedPart);
    } else {
      await files.rename(partPath, finalPath);
    }
    await _step(MediaMigrationStep.published, target.refKey, sha);

    final published = await files.hash(finalPath);
    if (published.sha256 != sha || published.bytes != sourceDigest.bytes) {
      return MediaMigrationResult(
        MediaMigrationStatus.failed,
        target.refKey,
        sha256: sha,
        code: SyncErrorCodes.corruptRecord,
      );
    }

    await refs.writePath(
      box: target.box,
      key: target.key,
      pathField: target.pathField,
      path: finalPath,
      shaField: target.shaField,
      sha256: sha,
    );
    await _step(MediaMigrationStep.refUpdated, target.refKey, sha);

    if (!await openProbe(finalPath)) {
      // Reopen validation failed: put the old ref back, keep both files, do
      // not even consider deleting the original.
      await refs.writePath(
        box: target.box,
        key: target.key,
        pathField: target.pathField,
        path: currentPath,
      );
      await journal.put(
        _newJournalEntry(target, sha).copyWith(state: MediaJournalState.failed),
      );
      return MediaMigrationResult(
        MediaMigrationStatus.failed,
        target.refKey,
        sha256: sha,
        code: SyncErrorCodes.invalidState,
      );
    }
    await _step(MediaMigrationStep.refValidated, target.refKey, sha);

    await _register(target, sha, finalPath, published.bytes);
    await _step(MediaMigrationStep.indexed, target.refKey, sha);
    await journal.put(
      _newJournalEntry(
        target,
        sha,
        ext: MediaPaths.extensionOf(finalPath),
      ).copyWith(state: MediaJournalState.committed),
    );
    await _step(MediaMigrationStep.committed, target.refKey, sha);

    // Step 8, guarded three ways: verified, cache-origin, no other live ref.
    final cacheCheck = isCachePath;
    final refCheck = hasOtherRefs;
    if (cacheCheck != null && refCheck != null) {
      if (cacheCheck(currentPath) && !await refCheck(currentPath)) {
        await delete(currentPath, MediaDeletionKind.original);
        report.deletedOriginals++;
      }
    }
    return MediaMigrationResult(
      MediaMigrationStatus.migrated,
      target.refKey,
      sha256: sha,
    );
  }

  /// Resume path for "final exists but ref/index not finished".
  Future<MediaMigrationResult> _finishFromPublished(
    MediaRefTarget target,
    String sha,
    String publishedPath,
    MediaMigrationReport report, {
    String? oldPath,
  }) async {
    final published = await files.hash(publishedPath);
    if (published.sha256 != sha) {
      return MediaMigrationResult(
        MediaMigrationStatus.failed,
        target.refKey,
        sha256: sha,
        code: SyncErrorCodes.corruptRecord,
      );
    }
    final current = await refs.readPath(
      target.box,
      target.key,
      target.pathField,
    );
    if (current != publishedPath) {
      await refs.writePath(
        box: target.box,
        key: target.key,
        pathField: target.pathField,
        path: publishedPath,
        shaField: target.shaField,
        sha256: sha,
      );
      await _step(MediaMigrationStep.refUpdated, target.refKey, sha);
    }
    if (!await openProbe(publishedPath)) {
      return MediaMigrationResult(
        MediaMigrationStatus.failed,
        target.refKey,
        sha256: sha,
        code: SyncErrorCodes.invalidState,
      );
    }
    await _step(MediaMigrationStep.refValidated, target.refKey, sha);
    await _register(target, sha, publishedPath, published.bytes);
    await _step(MediaMigrationStep.indexed, target.refKey, sha);
    await journal.put(
      _newJournalEntry(
        target,
        sha,
        ext: MediaPaths.extensionOf(publishedPath),
      ).copyWith(state: MediaJournalState.committed),
    );
    await _step(MediaMigrationStep.committed, target.refKey, sha);

    // Only delete an original when a previous run actually left one behind and
    // all safety guards agree.
    final source = oldPath ?? current;
    final cacheCheck = isCachePath;
    final refCheck = hasOtherRefs;
    if (source != null &&
        source != publishedPath &&
        await files.exists(source) &&
        cacheCheck != null &&
        refCheck != null &&
        cacheCheck(source) &&
        !await refCheck(source)) {
      await delete(source, MediaDeletionKind.original);
      report.deletedOriginals++;
    }
    return MediaMigrationResult(
      MediaMigrationStatus.alreadyMigrated,
      target.refKey,
      sha256: sha,
    );
  }

  Future<void> _register(
    MediaRefTarget target,
    String sha,
    String durablePath,
    int bytes,
  ) async {
    final now = DateTime.now().toUtc().toIso8601String();
    index.register(
      MediaIndexEntry(
        sha256: sha,
        bytes: target.bytes ?? bytes,
        mime: target.mime ?? 'application/octet-stream',
        ext: MediaPaths.extensionOf(durablePath),
        durablePath: durablePath,
        remotePath: MediaPaths.remoteBlobPath(sha),
        refs: {target.refKey},
        refCount: 1,
        createdAt: now,
        lastSeenAt: now,
        uploadState: MediaUploadState.pending,
        sourceKind: target.sourceKind,
        width: target.width,
        height: target.height,
        durationMs: target.durationMs,
      ),
    );
    index.addRef(sha, target.refKey);
  }

  Future<void> _step(MediaMigrationStep step, String refKey, String sha) async {
    final hook = stepHook;
    if (hook == null) return;
    await hook(step, refKey, sha);
  }

  MediaJournalEntry _newJournalEntry(
    MediaRefTarget target,
    String sha, {
    String? ext,
  }) => MediaJournalEntry(
    refKey: target.refKey,
    sha256: sha,
    ext: ext ?? target.ext ?? 'bin',
    state: MediaJournalState.intent,
  );

  String? _shaFromDurablePath(String path) {
    final name = path.split(RegExp(r'[\\/]')).last;
    final dot = name.lastIndexOf('.');
    if (dot != 64) return null;
    final sha = name.substring(0, 64);
    try {
      MediaPaths.validateSha(sha);
    } on SyncException {
      return null;
    }
    final expected = MediaPaths.durablePath(
      root,
      sha: sha,
      ext: MediaPaths.extensionOf(name),
    );
    return path == expected ? sha : null;
  }

  /// Deterministic staging token; no path or record value is leaked.
  String _digestOf(String value) {
    final hex = utf8
        .encode(value)
        .fold<int>(0, (hash, byte) => (hash * 31 + byte) & 0x7fffffff)
        .toRadixString(16)
        .padLeft(8, '0');
    return '$hex${value.length.toRadixString(16).padLeft(4, '0')}';
  }
}

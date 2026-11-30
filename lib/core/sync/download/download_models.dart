/// Phase 10 — public, secret-free value types and explicit ports for the
/// download/apply side of two-way sync.
///
/// No type in this file contains record payloads, a PAT, a passphrase or raw
/// key bytes. Encryption material is injected through [DownloadKeyMaterial] and
/// always renders redacted; progress and reports only carry counts, states,
/// hashes, durations and error codes.
library;

import 'dart:typed_data';

import '../sync_status.dart';

/// Stable, user-visible download phases. The enum never carries payload data.
enum DownloadStage {
  recovering,
  manifest,
  moduleIndex,
  shard,
  applying,
  committing,
  done,
  failed,
}

/// Progress event safe to log or expose to a UI. [detail] is a fixed identifier
/// (for example a module name or `shard-00`), never record data or a secret.
class DownloadProgress {
  const DownloadProgress({
    required this.stage,
    required this.completed,
    required this.total,
    this.detail,
    this.errorCode,
  }) : assert(completed >= 0 && total >= 0 && completed <= total);

  final DownloadStage stage;
  final int completed;
  final int total;
  final String? detail;
  final String? errorCode;

  String get invariant =>
      'stage=${stage.name} completed=$completed total=$total';

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'stage': stage.name,
    'completed': completed,
    'total': total,
    'detail': detail,
    'errorCode': errorCode,
  };

  @override
  String toString() => 'DownloadProgress($invariant)';
}

/// Secret-bearing material is intentionally opaque to reports and logs.
abstract final class DownloadSecrets {
  static const String redacted = '<redacted>';
}

/// Decryption key/decryptor pair supplied by the caller. The [decryptor] is
/// used only by the engine and is never included in diagnostics.
class DownloadKeyMaterial {
  const DownloadKeyMaterial({required this.keyId, required this.decryptor});

  final String keyId;
  final Uint8List decryptor;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'keyId': keyId,
    'decryptor': DownloadSecrets.redacted,
  };

  @override
  String toString() =>
      'DownloadKeyMaterial(keyId: $keyId, '
      'decryptor: ${DownloadSecrets.redacted})';
}

/// Gates key availability without exposing the key itself.
abstract class DownloadKeyGate {
  Future<DownloadKeyMaterial> require();
}

/// Result of one download run. Only aggregate counters are retained.
class SyncDownloadReport {
  const SyncDownloadReport({
    required this.ok,
    required this.startedGeneration,
    required this.appliedGeneration,
    required this.manifestGeneration,
    required this.manifestHash,
    required this.modulesScanned,
    required this.shardsScanned,
    required this.shardsDownloaded,
    required this.recordsInserted,
    required this.recordsUpdated,
    required this.recordsTombstoned,
    required this.recordsUnchanged,
    required this.recordsSkippedConflict,
    required this.recordsSkippedTombstone,
    required this.recordsSkippedDirty,
    required this.journalsRecovered,
    required this.retries,
    required this.durationMs,
    this.errorCode,
    this.message,
  });

  factory SyncDownloadReport.empty() => const SyncDownloadReport(
    ok: true,
    startedGeneration: 0,
    appliedGeneration: 0,
    manifestGeneration: 0,
    manifestHash: '',
    modulesScanned: 0,
    shardsScanned: 0,
    shardsDownloaded: 0,
    recordsInserted: 0,
    recordsUpdated: 0,
    recordsTombstoned: 0,
    recordsUnchanged: 0,
    recordsSkippedConflict: 0,
    recordsSkippedTombstone: 0,
    recordsSkippedDirty: 0,
    journalsRecovered: 0,
    retries: 0,
    durationMs: 0,
  );

  final bool ok;
  final int startedGeneration;
  final int appliedGeneration;
  final int manifestGeneration;
  final String manifestHash;
  final int modulesScanned;
  final int shardsScanned;
  final int shardsDownloaded;
  final int recordsInserted;
  final int recordsUpdated;
  final int recordsTombstoned;
  final int recordsUnchanged;
  final int recordsSkippedConflict;
  final int recordsSkippedTombstone;
  final int recordsSkippedDirty;
  final int journalsRecovered;
  final int retries;
  final int durationMs;
  final String? errorCode;
  final String? message;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'ok': ok,
    'startedGeneration': startedGeneration,
    'appliedGeneration': appliedGeneration,
    'manifestGeneration': manifestGeneration,
    'manifestHash': manifestHash,
    'modulesScanned': modulesScanned,
    'shardsScanned': shardsScanned,
    'shardsDownloaded': shardsDownloaded,
    'recordsInserted': recordsInserted,
    'recordsUpdated': recordsUpdated,
    'recordsTombstoned': recordsTombstoned,
    'recordsUnchanged': recordsUnchanged,
    'recordsSkippedConflict': recordsSkippedConflict,
    'recordsSkippedTombstone': recordsSkippedTombstone,
    'recordsSkippedDirty': recordsSkippedDirty,
    'journalsRecovered': journalsRecovered,
    'retries': retries,
    'durationMs': durationMs,
    'errorCode': errorCode,
    'message': message,
  };

  @override
  String toString() => 'SyncDownloadReport(${toSafeMap()})';
}

/// Persisted per-shard state used to skip already applied hashes.
class AppliedRecordMeta {
  const AppliedRecordMeta({
    required this.shardHashes,
    required this.lastAppliedGeneration,
  });

  final Map<String, String> shardHashes;
  final int lastAppliedGeneration;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'shardHashes': Map<String, Object?>.from(shardHashes),
    'lastAppliedGeneration': lastAppliedGeneration,
  };
}

/// Reads the local sync metadata required for safe replay.
abstract class DownloadMetadataPort {
  Future<int> generation();
  Future<AppliedRecordMeta?> getMeta();
  Future<void> saveApplied({
    required int generation,
    required Map<String, String> shardHashes,
  });
}

/// One record's local state as seen by the applier. Values are payload-bearing
/// and are only handed to [DownloadTargetPort] inside the engine.
class RecordSnapshot {
  const RecordSnapshot({
    required this.from,
    required this.key,
    required this.rev,
    required this.hash,
    required this.deleted,
    required this.lastEditedAt,
    required this.dirty,
    required this.exists,
    required this.value,
  });

  final String from;
  final String key;
  final int rev;
  final String hash;
  final bool deleted;
  final int lastEditedAt;
  final bool dirty;
  final bool exists;
  final Object? value;
}

/// A single undo entry captured before a target write.
class JournalEntry {
  const JournalEntry({
    required this.module,
    required this.from,
    required this.key,
    required this.targetKey,
    required this.before,
    required this.after,
    required this.afterRev,
    required this.afterHash,
    required this.afterDeleted,
    required this.afterLastEditedAt,
  });

  final String module;
  final String from;
  final String key;
  final String targetKey;
  final RecordSnapshot? before;
  final RecordSnapshot? after;
  final int afterRev;
  final String afterHash;
  final bool afterDeleted;
  final int afterLastEditedAt;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'module': module,
    'from': from,
    'key': key,
    'targetKey': targetKey,
    'hadBefore': before != null,
    'afterRev': afterRev,
    'afterHash': afterHash,
    'afterDeleted': afterDeleted,
    'afterLastEditedAt': afterLastEditedAt,
  };
}

/// Journal phases are the only durable state exposed for a pending apply.
enum DownloadJournalPhase { staged, applying, committed, aborted }

/// Immutable journal snapshot passed to recovery and tests.
class DownloadJournal {
  const DownloadJournal({
    required this.batchId,
    required this.generation,
    required this.manifestHash,
    required this.phase,
    required this.appliedShardHashes,
    required this.entries,
  });

  final String batchId;
  final int generation;
  final String manifestHash;
  final DownloadJournalPhase phase;
  final Map<String, String> appliedShardHashes;
  final List<JournalEntry> entries;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'batchId': batchId,
    'generation': generation,
    'manifestHash': manifestHash,
    'phase': phase.name,
    'appliedShardHashes': Map<String, Object?>.from(appliedShardHashes),
    'entries': [for (final entry in entries) entry.toSafeMap()],
  };
}

/// Durable write-ahead journal for a single apply batch.
abstract class DownloadJournalPort {
  Future<DownloadJournal?> pending();
  Future<void> stage(DownloadJournal journal);
  Future<void> setPhase(DownloadJournalPhase phase);
  Future<void> addEntry(JournalEntry entry);
  Future<void> markApplied();
  Future<void> discard();
}

/// Local record/media target. The engine never imports or opens Hive itself.
abstract class DownloadTargetPort {
  Future<String?> localKeyOf(String module, String from);
  Future<String> nextKey(String module);
  Future<RecordSnapshot?> read(String module, String key);
  Future<void> put(String module, String key, RecordSnapshot value);
  Future<void> delete(String module, String key);
}

/// Prevents locally originated watcher events from being re-uploaded while the
/// engine applies downloaded records. Implementations must be reentrant.
abstract class DownloadWatcherSuppression {
  Future<void> acquire();
  Future<void> release();
}

/// Cooperative cancellation checked between bounded units of work.
abstract class DownloadCancelToken {
  bool get isCancelled;
}

class DownloadCancelledException extends SyncException {
  const DownloadCancelledException()
    : super(SyncErrorCodes.invalidState, 'Download cancelled.');
}

/// Thrown when a remote record conflicts with a clean local record.
class DownloadConflictException extends SyncException {
  const DownloadConflictException(this.module, this.key)
    : super(
        SyncErrorCodes.identityConflict,
        'Remote record conflicts with a local record.',
      );

  final String module;
  final String key;

  @override
  String toString() =>
      'DownloadConflictException(code: $code, '
      'module: $module, key: $key)';
}

/// Wrapper used internally to turn unexpected failures into SyncException with
/// the existing error code set. No underlying secret is interpolated.
class DownloadOperationException extends SyncException {
  const DownloadOperationException(this.operation)
    : super(SyncErrorCodes.partialWrite, 'Download operation failed.');

  final String operation;

  @override
  String toString() =>
      'DownloadOperationException(code: $code, '
      'operation: $operation)';
}

/// Constants for the encrypted JSON payload envelope. They mirror the upload
/// serializer and are kept here so the engine never needs serializer internals.
abstract final class DownloadBlobFormat {
  static const String indexFormat = 'lifeos.index';
  static const String shardFormat = 'lifeos.shard';
  static const int formatVersion = 1;
  static const String canonicalPathPrefix = 'lifeos/';
  static const int maxRecordsPerShard = 500;
}

/// Error codes used by download failures, all drawn from [SyncErrorCodes].
abstract final class DownloadErrorCodes {
  static const String integrity = SyncErrorCodes.integrityFailed;
  static const String crypto = SyncErrorCodes.encryptionKeyInvalid;
  static const String transport = SyncErrorCodes.transportNetwork;
  static const String storage = SyncErrorCodes.partialWrite;
  static const String cancelled = SyncErrorCodes.invalidState;
  static const String conflict = SyncErrorCodes.identityConflict;
  static const String invalidState = SyncErrorCodes.invalidState;
}

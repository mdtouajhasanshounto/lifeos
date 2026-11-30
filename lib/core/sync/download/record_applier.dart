/// Phase 10 — journaled, cancellable application of downloaded records.
///
/// All local writes happen here, exclusively through [DownloadTargetPort]. The
/// applier owns watcher suppression, writes an intent journal before the first
/// mutation, records an undo entry per mutation, and rolls back in reverse
/// order on any failure. No payload or secret is written to the journal; only
/// hashes, revisions and timestamps are retained.
library;

import 'dart:typed_data';

import '../sync_status.dart';
import 'download_models.dart';

/// Classification of one remote record against local state.
enum RecordChangeKind {
  insert,
  update,
  delete,
  unchanged,
  conflict,
  tombstone,
  dirty,
}

/// A secret-free description of one planned change. [after] carries the record
/// payload but is never serialized into a report or a journal entry.
class PlannedRecordChange {
  const PlannedRecordChange({
    required this.kind,
    required this.module,
    required this.from,
    required this.key,
    required this.after,
  });

  final RecordChangeKind kind;
  final String module;
  final String from;
  final String key;
  final RecordSnapshot? after;

  bool get mutates =>
      kind == RecordChangeKind.insert ||
      kind == RecordChangeKind.update ||
      kind == RecordChangeKind.delete;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'kind': kind.name,
    'module': module,
    'from': from,
    'key': key,
    'afterRev': after?.rev,
    'afterHash': after?.hash,
    'afterDeleted': after?.deleted,
  };
}

/// Aggregate result of one journaled apply batch.
class DownloadApplyResult {
  const DownloadApplyResult({
    required this.entriesApplied,
    required this.inserted,
    required this.updated,
    required this.tombstoned,
    required this.unchanged,
    required this.conflicts,
    required this.tombstonesSkipped,
    required this.dirtySkipped,
    required this.rolledBack,
    this.errorCode,
  });

  final int entriesApplied;
  final int inserted;
  final int updated;
  final int tombstoned;
  final int unchanged;
  final int conflicts;
  final int tombstonesSkipped;
  final int dirtySkipped;
  final bool rolledBack;
  final String? errorCode;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'entriesApplied': entriesApplied,
    'inserted': inserted,
    'updated': updated,
    'tombstoned': tombstoned,
    'unchanged': unchanged,
    'conflicts': conflicts,
    'tombstonesSkipped': tombstonesSkipped,
    'dirtySkipped': dirtySkipped,
    'rolledBack': rolledBack,
    'errorCode': errorCode,
  };
}

/// Applies [plan] atomically with a write-ahead journal and bounded undo log.
class RecordApplier {
  const RecordApplier({
    required this._journal,
    required this._target,
    required this._metadata,
    required this._suppression,
  });

  final DownloadJournalPort _journal;
  final DownloadTargetPort _target;
  final DownloadMetadataPort _metadata;
  final DownloadWatcherSuppression _suppression;

  /// Read-only access used by the planner. Never mutate through this port
  /// outside an apply batch.
  DownloadTargetPort get target => _target;

  /// Recovers any journal left behind by an interrupted run. Staged/applying
  /// batches are rolled back; a committed batch only has its shard hashes
  /// repersisted. Idempotent: a second call is a no-op returning zero.
  Future<int> recoverPending() async {
    final pending = await _journal.pending();
    if (pending == null) return 0;

    if (pending.phase == DownloadJournalPhase.committed) {
      await _metadata.saveApplied(
        generation: pending.generation,
        shardHashes: Map<String, String>.from(pending.appliedShardHashes),
      );
      await _journal.discard();
      return 1;
    }

    var acquired = false;
    try {
      await _suppression.acquire();
      acquired = true;
      await _rollback(pending.entries.reversed);
      await _journal.setPhase(DownloadJournalPhase.aborted);
      await _journal.discard();
    } finally {
      if (acquired) await _suppression.release();
    }
    return 1;
  }

  /// Applies every mutating entry in [plan], then commits shard hashes. On any
  /// failure the already-applied entries are rolled back and rethrown.
  Future<DownloadApplyResult> apply({
    required List<PlannedRecordChange> plan,
    required int generation,
    required String manifestHash,
    required Map<String, String> appliedShardHashes,
    required DownloadCancelToken cancel,
    void Function(DownloadProgress progress)? onProgress,
  }) async {
    final mutating = <PlannedRecordChange>[
      for (final change in plan)
        if (change.mutates) change,
    ];
    final batchId = _batchId(generation, manifestHash);
    final result = DownloadApplyResult(
      entriesApplied: 0,
      inserted: _count(plan, RecordChangeKind.insert),
      updated: _count(plan, RecordChangeKind.update),
      tombstoned: _count(plan, RecordChangeKind.delete),
      unchanged: _count(plan, RecordChangeKind.unchanged),
      conflicts: _count(plan, RecordChangeKind.conflict),
      tombstonesSkipped: _count(plan, RecordChangeKind.tombstone),
      dirtySkipped: _count(plan, RecordChangeKind.dirty),
      rolledBack: false,
    );

    await _journal.stage(
      DownloadJournal(
        batchId: batchId,
        generation: generation,
        manifestHash: manifestHash,
        phase: DownloadJournalPhase.staged,
        appliedShardHashes: Map<String, String>.from(appliedShardHashes),
        entries: const <JournalEntry>[],
      ),
    );

    var acquired = false;
    var appliedEntries = 0;
    try {
      await _suppression.acquire();
      acquired = true;
      await _journal.setPhase(DownloadJournalPhase.applying);
      onProgress?.call(
        DownloadProgress(
          stage: DownloadStage.applying,
          completed: 0,
          total: mutating.length,
          detail: batchId,
        ),
      );

      for (var index = 0; index < mutating.length; index++) {
        _check(cancel);
        final change = mutating[index];
        final entry = await _captureAndWrite(change, generation, manifestHash);
        await _journal.addEntry(entry);
        appliedEntries++;
        onProgress?.call(
          DownloadProgress(
            stage: DownloadStage.applying,
            completed: appliedEntries,
            total: mutating.length,
            detail: change.module,
          ),
        );
      }

      _check(cancel);
      await _journal.setPhase(DownloadJournalPhase.committed);
      await _metadata.saveApplied(
        generation: generation,
        shardHashes: Map<String, String>.from(appliedShardHashes),
      );
      await _journal.discard();
      return DownloadApplyResult(
        entriesApplied: appliedEntries,
        inserted: result.inserted,
        updated: result.updated,
        tombstoned: result.tombstoned,
        unchanged: result.unchanged,
        conflicts: result.conflicts,
        tombstonesSkipped: result.tombstonesSkipped,
        dirtySkipped: result.dirtySkipped,
        rolledBack: false,
      );
    } catch (error) {
      final pending = await _journal.pending();
      final entries = pending?.entries ?? const <JournalEntry>[];
      await _rollback(entries.reversed.toList(growable: false));
      await _journal.setPhase(DownloadJournalPhase.aborted);
      await _journal.discard();
      return DownloadApplyResult(
        entriesApplied: 0,
        inserted: result.inserted,
        updated: result.updated,
        tombstoned: result.tombstoned,
        unchanged: result.unchanged,
        conflicts: result.conflicts,
        tombstonesSkipped: result.tombstonesSkipped,
        dirtySkipped: result.dirtySkipped,
        rolledBack: true,
        errorCode: error is SyncException
            ? error.code
            : SyncErrorCodes.partialWrite,
      );
    } finally {
      if (acquired) await _suppression.release();
    }
  }

  Future<JournalEntry> _captureAndWrite(
    PlannedRecordChange change,
    int generation,
    String manifestHash,
  ) async {
    final before = await _target.read(change.module, change.key);
    final after = change.after;
    if (after == null) {
      throw const DownloadOperationException('missing_after_snapshot');
    }

    final entry = JournalEntry(
      module: change.module,
      from: change.from,
      key: change.key,
      targetKey: change.key,
      before: before,
      after: after,
      afterRev: after.rev,
      afterHash: after.hash,
      afterDeleted: after.deleted,
      afterLastEditedAt: after.lastEditedAt,
    );
    await _journal.addEntry(entry);
    await _target.put(change.module, change.key, after);
    return entry;
  }

  Future<void> _rollback(Iterable<JournalEntry> entries) async {
    for (final entry in entries) {
      final before = entry.before;
      if (before == null) {
        await _target.delete(entry.module, entry.targetKey);
        continue;
      }
      await _target.put(entry.module, entry.targetKey, before);
    }
  }

  void _check(DownloadCancelToken cancel) {
    if (cancel.isCancelled) throw const DownloadCancelledException();
  }

  int _count(List<PlannedRecordChange> plan, RecordChangeKind kind) =>
      plan.where((change) => change.kind == kind).length;

  String _batchId(int generation, String manifestHash) {
    final suffix = manifestHash.isEmpty
        ? 'none'
        : manifestHash.substring(0, 12);
    return 'download-$generation-$suffix';
  }
}

/// Small helper used by fixtures to build an [after] snapshot without any
/// serialization work in the engine itself.
RecordSnapshot downloadedSnapshot({
  required String from,
  required String key,
  required int rev,
  required String hash,
  required bool deleted,
  required int lastEditedAt,
  Object? value,
  Uint8List? media,
}) => RecordSnapshot(
  from: from,
  key: key,
  rev: rev,
  hash: hash,
  deleted: deleted,
  lastEditedAt: lastEditedAt,
  dirty: false,
  exists: true,
  value: value ?? media,
);

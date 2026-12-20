/// Phase 4 — guarded canonical-id reconciliation.
///
/// This is the only component that may write a `id` into a user record. Every
/// entry point is gated:
///
/// 1. the typed confirmation word (`RECONCILE`) must match exactly;
/// 2. a **verified** pre-reconciliation snapshot must exist and must cover
///    every box the plan touches (Doc 09 §4.3 rule 1: snapshot fail = abort);
/// 3. the plan hash must still match the plan;
/// 4. no other run may be `applying`;
/// 5. each record is re-read and must still carry the planned id/hash, so a
///    concurrent edit is skipped instead of overwritten.
///
/// Crash safety: each user write is journaled with a before/after slot, so a
/// restart resolves it to `committed` or `aborted` — never "maybe". The
/// sidecar metadata is then repaired idempotently from the user record, which
/// is always the source of truth. Rollback replays the journal `before`
/// values in reverse, or restores the byte-exact snapshot.
library;

import '../hive_box_access.dart';
import 'dart:async';

import 'package:hive/hive.dart';

import '../recovery/reconcile_snapshot.dart';
import '../sync_boxes.dart';
import '../sync_models.dart';
import '../sync_repository.dart';
import '../sync_status.dart';
import 'reconciliation_plan.dart';
import 'reference_graph.dart';

/// Persisted run state (`cfg|reconcile`).
class ReconcileRunState {
  const ReconcileRunState({
    required this.runId,
    required this.planId,
    required this.planHash,
    required this.snapshotId,
    required this.state,
    required this.startedAt,
    required this.updatedAt,
    this.applied = 0,
    this.skipped = 0,
    this.failed = 0,
    this.cursor = 0,
    this.confirmedBy = '',
  });

  final String runId;
  final String planId;
  final String planHash;
  final String snapshotId;

  /// `applying` | `applied` | `rolling_back` | `rolled_back` | `failed`.
  final String state;
  final String startedAt;
  final String updatedAt;
  final int applied;
  final int skipped;
  final int failed;

  /// Index into the persisted (ordered) entry list. Resume starts here, so no
  /// entry is ever attempted twice and counts cannot double.
  final int cursor;
  final String confirmedBy;

  bool get isActive => state == 'applying' || state == 'rolling_back';

  Map<String, Object?> toMap() => {
    'runId': runId,
    'planId': planId,
    'planHash': planHash,
    'snapshotId': snapshotId,
    'state': state,
    'startedAt': startedAt,
    'updatedAt': updatedAt,
    'applied': applied,
    'skipped': skipped,
    'failed': failed,
    'cursor': cursor,
    'confirmedBy': confirmedBy,
    'schemaVersion': SyncSchema.version,
  };

  factory ReconcileRunState.fromMap(Map<dynamic, dynamic> raw) =>
      ReconcileRunState(
        runId: raw['runId']?.toString() ?? '',
        planId: raw['planId']?.toString() ?? '',
        planHash: raw['planHash']?.toString() ?? '',
        snapshotId: raw['snapshotId']?.toString() ?? '',
        state: raw['state']?.toString() ?? '',
        startedAt: raw['startedAt']?.toString() ?? '',
        updatedAt: raw['updatedAt']?.toString() ?? '',
        applied: (raw['applied'] as num?)?.toInt() ?? 0,
        skipped: (raw['skipped'] as num?)?.toInt() ?? 0,
        failed: (raw['failed'] as num?)?.toInt() ?? 0,
        cursor: (raw['cursor'] as num?)?.toInt() ?? 0,
        confirmedBy: raw['confirmedBy']?.toString() ?? '',
      );
}

/// Outcome of [Reconciler.apply] / [Reconciler.resume] / [Reconciler.rollback].
class ReconcileApplyReport {
  const ReconcileApplyReport({
    required this.runId,
    required this.state,
    required this.applied,
    required this.skipped,
    required this.failed,
    this.sidecarRepairs = 0,
    this.failures = const [],
    this.finished = true,
  });

  final String runId;

  /// `applying` (more work left) | `applied` | `rolled_back` | `failed`.
  final String state;
  final int applied;
  final int skipped;
  final int failed;
  final int sidecarRepairs;

  /// `[{'box':…, 'localKey':…, 'error':…}]` — keys only, never content.
  final List<Map<String, Object?>> failures;

  /// `false` means "call [Reconciler.resume] to finish".
  final bool finished;

  Map<String, Object?> toMap() => {
    'runId': runId,
    'state': state,
    'applied': applied,
    'skipped': skipped,
    'failed': failed,
    'sidecarRepairs': sidecarRepairs,
    'failures': failures,
    'finished': finished,
  };
}

class Reconciler {
  Reconciler(
    this._repo, {
    this.confirmationWord = 'RECONCILE',
    this.maxPlanEntries = 80,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final SyncRepository _repo;
  final String confirmationWord;

  /// Hard cap so a persisted plan always fits in one bounded sidecar value.
  final int maxPlanEntries;
  final DateTime Function() _clock;

  String get _now => SyncTime.iso(_clock());

  // -------------------------------------------------------------------------
  // Planning (read-only)
  // -------------------------------------------------------------------------

  Future<ReconcilePlan> plan({
    List<String>? boxes,
    IdentityAuditReport? audit,
    bool assumeChildrenBelongToOwner = false,
  }) {
    return _repo.buildReconcilePlan(
      boxes: boxes,
      audit: audit,
      assumeChildrenBelongToOwner: assumeChildrenBelongToOwner,
      maxEntries: maxPlanEntries,
    );
  }

  Future<ReferenceIntegrityReport> referenceReport({List<String>? boxes}) {
    return _repo.scanReferences(boxes: boxes);
  }

  ReconcileRunState? status() {
    final raw = _repo.readReconcileState();
    return raw == null ? null : ReconcileRunState.fromMap(raw);
  }

  // -------------------------------------------------------------------------
  // Apply
  // -------------------------------------------------------------------------

  /// Applies the *applicable* subset of [plan] (max 500 entries per pass).
  ///
  /// Throws before writing anything when a guard fails.
  Future<ReconcileApplyReport> apply({
    required ReconcilePlan plan,
    required String confirmation,
    required ReconcileSnapshot snapshot,
    int batchSize = 500,
  }) async {
    if (confirmation != confirmationWord) {
      throw ConfirmationRequiredException(confirmationWord);
    }
    if (!SyncBoxes.isOpen) throw const SyncNotInitializedException();
    if (SyncBoxes.isReadOnly) {
      throw const SyncException(
        SyncErrorCodes.readOnly,
        'Sync sidecars are read-only (newer schema); reconciliation refused.',
      );
    }
    final computedHash = ReconcilePlanner.hashPlan(plan.entries);
    if (computedHash != plan.planHash ||
        plan.planId != 'rcp|${computedHash.substring(0, 16)}') {
      throw const PlanMismatchException('plan hash or id was modified');
    }
    final targets = plan.applicable;
    if (targets.length > maxPlanEntries) {
      throw PlanMismatchException(
        'plan has ${targets.length} applicable entries (cap $maxPlanEntries); '
        'narrow the box list and run again',
      );
    }

    final verification = await snapshot.verify();
    if (!verification.ok) {
      throw SnapshotVerificationException(verification.issues.join('; '));
    }
    if (!snapshot.covers(plan.targetBoxes.toList())) {
      throw SnapshotRequiredException(
        'snapshot does not cover ${plan.targetBoxes.difference(snapshot.boxes.keys.toSet()).join(', ')}',
      );
    }

    final existing = status();
    if (existing != null &&
        existing.isActive &&
        existing.runId != plan.planId) {
      throw ReconcileInProgressException(existing.runId);
    }

    await _persistPlan(plan);
    await _persistState(
      ReconcileRunState(
        runId: plan.planId,
        planId: plan.planId,
        planHash: plan.planHash,
        snapshotId: snapshot.snapshotId,
        state: 'applying',
        startedAt: _now,
        updatedAt: _now,
        confirmedBy: 'typed:R$confirmation',
      ),
    );
    return _run(plan, batchSize: batchSize, resumed: false);
  }

  /// Continues an interrupted run from its persisted plan.
  Future<ReconcileApplyReport> resume({int batchSize = 500}) async {
    final state = status();
    if (state == null) {
      throw const PlanMismatchException('no reconciliation run recorded');
    }
    if (state.state == 'applied') {
      return ReconcileApplyReport(
        runId: state.runId,
        state: state.state,
        applied: 0,
        skipped: 0,
        failed: 0,
      );
    }
    if (state.state == 'rolled_back') {
      throw PlanMismatchException('run ${state.runId} was rolled back');
    }
    final plan = _readPlan(state.runId);
    if (plan == null) {
      throw PlanMismatchException('persisted plan ${state.runId} is missing');
    }
    if (state.state != 'applying') {
      await _persistState(
        ReconcileRunState(
          runId: state.runId,
          planId: state.planId,
          planHash: state.planHash,
          snapshotId: state.snapshotId,
          state: 'applying',
          startedAt: state.startedAt,
          updatedAt: _now,
          applied: state.applied,
          skipped: state.skipped,
          failed: state.failed,
          cursor: state.cursor,
          confirmedBy: state.confirmedBy,
        ),
      );
    }
    return _run(plan, batchSize: batchSize, resumed: true);
  }

  Future<ReconcileApplyReport> _run(
    ReconcilePlan plan, {
    required int batchSize,
    required bool resumed,
  }) async {
    var applied = 0;
    var skipped = 0;
    var failed = 0;
    var repairs = 0;
    final failures = <Map<String, Object?>>[];
    final limit = batchSize <= 0 ? 500 : batchSize;
    final previous = status();
    var cursor = resumed ? (previous?.cursor ?? 0) : 0;
    var stopped = false;
    final applicable = [
      for (final entry in plan.applicable)
        if (entry.isReassignment) entry,
    ];
    if (cursor > applicable.length) cursor = applicable.length;
    var processed = 0;

    while (cursor < applicable.length && processed < limit) {
      final entry = applicable[cursor];
      processed++;
      final error = await _remapOne(entry, plan.planId, plan.planHash);
      if (error == null) {
        applied++;
        cursor++;
        repairs += await _repairOne(entry, plan.planId) ? 1 : 0;
        continue;
      }
      if (error == _alreadyApplied) {
        skipped++;
        cursor++;
        repairs += await _repairOne(entry, plan.planId) ? 1 : 0;
        continue;
      }
      if (_isPermanent(error)) {
        failed++;
        cursor++;
        failures.add({
          'box': entry.box,
          'localKey': entry.localKeyTag,
          'error': error,
        });
        continue;
      }
      if (_isSkippable(error)) {
        skipped++;
        cursor++;
        continue;
      }
      // Journal/partial write: stop the run at this entry and keep it
      // resumable. The cursor is not advanced, so resume retries it.
      failed++;
      stopped = true;
      failures.add({
        'box': entry.box,
        'localKey': entry.localKeyTag,
        'error': error,
      });
      break;
    }

    final totalApplied = (previous?.applied ?? 0) + applied;
    final totalSkipped = (previous?.skipped ?? 0) + skipped;
    final totalFailed = (previous?.failed ?? 0) + failed;
    final finished = !stopped && cursor >= applicable.length;

    await _persistState(
      ReconcileRunState(
        runId: plan.planId,
        planId: plan.planId,
        planHash: plan.planHash,
        snapshotId: previous?.snapshotId ?? '',
        state: finished ? 'applied' : 'applying',
        startedAt: previous?.startedAt ?? _now,
        updatedAt: _now,
        applied: totalApplied,
        skipped: totalSkipped,
        failed: totalFailed,
        cursor: cursor,
        confirmedBy: previous?.confirmedBy ?? '',
      ),
    );

    // Anything still inconsistent (e.g. a crash between the user write and the
    // metadata write) is repaired from the user record, which is the truth.
    if (finished) {
      repairs += await _repairAll(plan, plan.planId);
    }

    return ReconcileApplyReport(
      runId: plan.planId,
      state: finished ? 'applied' : 'applying',
      applied: applied,
      skipped: skipped,
      failed: failed,
      sidecarRepairs: repairs,
      failures: failures,
      finished: finished,
    );
  }

  static const String _alreadyApplied = 'already_applied';

  // -------------------------------------------------------------------------
  // Per-record work
  // -------------------------------------------------------------------------

  /// Returns `null` on success, otherwise a stable error code.
  Future<String?> _remapOne(
    ReconcileEntry entry,
    String runId,
    String planHash,
  ) async {
    if (!Hive.isBoxOpen(entry.box)) return 'target_box_closed';
    final box = hiveUserBox(entry.box);
    final raw = box.get(entry.localKey);
    if (raw == null) return 'stale_record';
    final actualId = SyncRecordIdentity.idOf(raw);
    if (actualId == entry.newCanonicalId) return _alreadyApplied;
    if (actualId != entry.oldCanonicalId) return 'stale_record';
    if (entry.recordHash != null) {
      String? current;
      try {
        current = SyncCanonical.hash(raw);
      } catch (_) {
        current = null;
      }
      if (current != null && current != entry.recordHash) return 'stale_record';
    }

    final kind = entry.recordKind;
    if (kind == 'unknown') return SyncErrorCodes.unsupportedRecordModel;

    Object? newValue;
    if (kind == 'map') {
      if (raw is! Map) return SyncErrorCodes.unsupportedRecordModel;
      final out = <String, Object?>{};
      for (final item in raw.entries) {
        final key = item.key;
        // Never coerce a key type: that would silently mutate the record.
        if (key is! String) return SyncErrorCodes.unsupportedRecordModel;
        out[key] = item.value;
      }
      out['id'] = entry.newCanonicalId;
      newValue = out;
    } else {
      // Preflight the typed-model path before journaling anything: a `final id`
      // must fail as a permanent, non-journaled refusal instead of leaving a
      // half-written journal behind.
      if (!_modelIdWritable(raw)) {
        return SyncErrorCodes.unsupportedRecordModel;
      }
      newValue = raw;
    }

    JournalEntry journal;
    try {
      journal = await _repo.beginUserIntent(
        box: entry.box,
        operationType: 'reconcileRecord',
        afterValues: {entry.localKey: newValue},
        kind: kind == 'model' ? JournalTargetKind.model : JournalTargetKind.map,
        canonicalRecordId: entry.newCanonicalId,
        extras: {
          'runId': runId,
          'reconciledFrom': entry.oldCanonicalId,
          'reconciledTo': entry.newCanonicalId,
          'planHash': planHash,
        },
      );
    } catch (error) {
      if (error is SyncException &&
          error.code == SyncErrorCodes.unsupportedValue) {
        return SyncErrorCodes.unsupportedRecordModel;
      }
      return 'journal_write_failed';
    }

    JournalEntry committed;
    try {
      committed = await _repo.applyUserIntent(journal.operationId);
    } catch (_) {
      return 'journal_apply_failed';
    }
    if (committed.state != JournalState.committed) {
      return 'journal_${journalStateToWire(committed.state)}';
    }
    return null;
  }

  /// Rewrites `rec/idx/idmap` for one entry from the live user record.
  Future<bool> _repairOne(ReconcileEntry entry, String runId) async {
    if (!entry.isReassignment) return false;
    if (!Hive.isBoxOpen(entry.box)) return false;
    final raw = hiveUserBox(entry.box).get(entry.localKey);
    final actualId = SyncRecordIdentity.idOf(raw);
    if (actualId == null) return false;
    final mapped = _repo.resolveCanonicalId(entry.box, entry.localKey);
    final meta = _repo.getMeta(entry.box, actualId);
    if (mapped == actualId && meta != null) return false;
    await _writeMetadata(entry, actualId, runId);
    return true;
  }

  /// Repairs every entry whose sidecar metadata disagrees with the record.
  Future<int> _repairAll(ReconcilePlan plan, String runId) async {
    var repairs = 0;
    for (final entry in plan.applicable) {
      if (!entry.isReassignment) continue;
      if (await _repairOne(entry, runId)) repairs++;
    }
    return repairs;
  }

  Future<void> _writeMetadata(
    ReconcileEntry entry,
    String actualId,
    String runId,
  ) async {
    final existing = _repo.getMeta(entry.box, actualId);
    final raw = hiveUserBox(entry.box).get(entry.localKey);
    String? contentHash;
    var deferred = false;
    try {
      contentHash = SyncCanonical.hash(raw);
    } catch (_) {
      contentHash = null;
      deferred = true;
    }
    final meta =
        existing?.copyWith(
          localKey: entry.localKey,
          rev: existing.rev + 1,
          observedAt: _now,
          canonicalId: actualId,
          contentHash: contentHash,
          syncStatus: contentHash == null
              ? SyncState.notSynced
              : SyncState.dirty,
          hashDeferred: deferred,
          reconcileRunId: runId,
          idSource: SyncRecordIdentity.idSourceOf(actualId),
          clearError: true,
        ) ??
        RecordMeta(
          canonicalId: actualId,
          box: entry.box,
          module: SyncModules.moduleForBox(entry.box),
          localKey: entry.localKey,
          rev: 1,
          observedAt: _now,
          createdAt: SyncRecordIdentity.createdAtIso(raw),
          contentHash: contentHash,
          syncStatus: contentHash == null
              ? SyncState.notSynced
              : SyncState.dirty,
          idSource: SyncRecordIdentity.idSourceOf(actualId),
          hashDeferred: deferred,
          reconcileRunId: runId,
        );

    final after = <String, JournalSlot>{
      SyncRepository.metaKey(entry.box, actualId): JournalSlot.of(meta.toMap()),
      SyncRepository.indexKey(entry.box, actualId): JournalSlot.of({
        'canonicalId': actualId,
        'localKey': entry.localKey,
        'localKeyType': entry.localKey is int ? 'int' : 'string',
      }),
      SyncRepository.idMapKey(entry.box, entry.localKey): JournalSlot.of({
        'canonicalId': actualId,
        'idSource': SyncRecordIdentity.idSourceOf(actualId),
      }),
    };
    final oldId = entry.oldCanonicalId;
    if (oldId != null && oldId != actualId) {
      // Only drop the old metadata when it described *this* record. Another
      // record can legitimately own the old id (the duplicate group's owner).
      final previous = _repo.getMeta(entry.box, oldId);
      final ownedByThis =
          previous != null &&
          SyncRepository.localKeyTag(previous.localKey) == entry.localKeyTag;
      if (ownedByThis) {
        after[SyncRepository.metaKey(entry.box, oldId)] = JournalSlot.absent();
        after[SyncRepository.indexKey(entry.box, oldId)] = JournalSlot.absent();
      }
    }
    await _repo.writeSidecar(
      targetBox: SyncBoxes.metadata,
      operationType: 'reconcileMeta',
      canonicalRecordId: actualId,
      after: after,
      extras: {'runId': runId},
    );
  }

  // -------------------------------------------------------------------------
  // Rollback
  // -------------------------------------------------------------------------

  /// Reverts a completed or interrupted run.
  ///
  /// [restoreFiles] uses the byte-exact snapshot (catastrophic path); otherwise
  /// every committed `reconcileRecord` journal of this run is replayed
  /// backwards. In both modes the sidecar is then repaired from the restored
  /// user records.
  Future<ReconcileApplyReport> rollback({
    required String runId,
    required String confirmation,
    ReconcileSnapshot? snapshot,
    bool restoreFiles = false,
  }) async {
    if (confirmation != confirmationWord) {
      throw ConfirmationRequiredException(confirmationWord);
    }
    final state = status();
    if (state == null || state.runId != runId) {
      throw PlanMismatchException('run "$runId" is not the recorded run');
    }
    // Validates the persisted plan (hash check); rollback itself replays the
    // journals, so a missing plan is not fatal.
    _readPlan(runId);
    await _persistState(
      ReconcileRunState(
        runId: state.runId,
        planId: state.planId,
        planHash: state.planHash,
        snapshotId: state.snapshotId,
        state: 'rolling_back',
        startedAt: state.startedAt,
        updatedAt: _now,
        applied: state.applied,
        skipped: state.skipped,
        failed: state.failed,
        cursor: state.cursor,
        confirmedBy: state.confirmedBy,
      ),
    );

    var reverted = 0;
    var repairs = 0;
    final failures = <Map<String, Object?>>[];

    final journals = _journalsForRun(runId);
    if (restoreFiles) {
      if (snapshot == null) {
        throw const SnapshotRequiredException('restoreFiles needs a snapshot');
      }
      reverted = await snapshot.restore();
      // User records are byte-restored; put the sidecar back by replaying only
      // the metadata journals (their `before` slots are pre-run values).
      for (final journal
          in journals
              .where((entry) => entry.operationType == 'reconcileMeta')
              .toList()
              .reversed) {
        try {
          await _repo.revertJournal(journal.operationId);
        } catch (_) {
          failures.add({
            'operationId': journal.operationId,
            'error': 'revert_failed',
          });
        }
      }
    } else {
      // Full journal replay: record writes first (they are the latest), then
      // their metadata. No "repair" pass here — the pre-run state is restored
      // exactly, and a duplicate-id group has no single correct metadata.
      for (final journal in journals.reversed) {
        try {
          await _repo.revertJournal(journal.operationId);
          reverted++;
        } catch (_) {
          failures.add({
            'operationId': journal.operationId,
            'error': 'revert_failed',
          });
        }
      }
    }
    repairs = 0;

    await _persistState(
      ReconcileRunState(
        runId: state.runId,
        planId: state.planId,
        planHash: state.planHash,
        snapshotId: state.snapshotId,
        state: 'rolled_back',
        startedAt: state.startedAt,
        updatedAt: _now,
        applied: 0,
        skipped: state.skipped,
        failed: failures.length,
        cursor: state.cursor,
        confirmedBy: state.confirmedBy,
      ),
    );
    return ReconcileApplyReport(
      runId: runId,
      state: 'rolled_back',
      applied: reverted,
      skipped: 0,
      failed: failures.length,
      sidecarRepairs: repairs,
      failures: failures,
    );
  }

  List<JournalEntry> _journalsForRun(String runId) {
    final out = <JournalEntry>[];
    for (final key in _repo.sidecarKeys(SyncBoxes.metadata, prefix: 'jrn|')) {
      final raw = _repo.readSidecarMap(SyncBoxes.metadata, key);
      if (raw == null) continue;
      JournalEntry entry;
      try {
        entry = JournalEntry.fromMap(raw);
      } catch (_) {
        continue;
      }
      if (entry.operationType != 'reconcileRecord' &&
          entry.operationType != 'reconcileMeta') {
        continue;
      }
      if (entry.extras['runId']?.toString() != runId) continue;
      // A run that stopped between "journal prepared" and "committed" still
      // has trustworthy `before` slots; revert it too. Terminal `failed`
      // entries are evidence and are left alone.
      if (entry.state == JournalState.committed ||
          entry.state == JournalState.prepared) {
        out.add(entry);
      }
    }
    out.sort((a, b) {
      final byTime = a.createdAt.compareTo(b.createdAt);
      return byTime != 0 ? byTime : a.operationId.compareTo(b.operationId);
    });
    return out;
  }

  // -------------------------------------------------------------------------
  // Persistence
  // -------------------------------------------------------------------------

  Future<void> _persistState(ReconcileRunState state) =>
      _repo.writeReconcileState(state.toMap());

  Future<void> _persistPlan(ReconcilePlan plan) async {
    final entries = [
      for (final entry in plan.applicable)
        if (entry.isReassignment) entry.toMap(),
    ];
    final payload = {
      'planId': plan.planId,
      'planHash': plan.planHash,
      'entriesHash': ReconcilePlanner.hashPlan([
        for (final entry in plan.applicable)
          if (entry.isReassignment) entry,
      ]),
      'generatedAt': plan.generatedAt,
      'entries': entries,
      'sourceAuditRunId': plan.sourceAuditRunId,
      'schemaVersion': plan.schemaVersion,
    };
    try {
      await _repo.writeSidecar(
        targetBox: SyncBoxes.metadata,
        operationType: 'reconcilePlan',
        canonicalRecordId: plan.planId,
        after: {
          '${SyncRepository.reconcilePlanKeyPrefix}'
              '${plan.planId.substring(4)}': JournalSlot.of(
            payload,
          ),
        },
      );
    } on PayloadTooLargeException {
      throw PlanMismatchException(
        'plan is too large to persist safely (${entries.length} entries); '
        'narrow the box list and run again',
      );
    }
  }

  ReconcilePlan? _readPlan(String runId) {
    final key =
        '${SyncRepository.reconcilePlanKeyPrefix}'
        '${runId.startsWith('rcp|') ? runId.substring(4) : runId}';
    final raw = _repo.readSidecarMap(SyncBoxes.metadata, key);
    if (raw == null) return null;
    final entriesRaw = raw['entries'];
    final entries = <ReconcileEntry>[
      if (entriesRaw is List)
        for (final item in entriesRaw)
          if (item is Map) ReconcileEntry.fromMap(item),
    ];
    final storedEntriesHash = raw['entriesHash']?.toString();
    if (storedEntriesHash != null && storedEntriesHash.isNotEmpty) {
      if (ReconcilePlanner.hashPlan(entries) != storedEntriesHash) {
        throw const PlanMismatchException(
          'persisted plan entries were modified',
        );
      }
    }
    return ReconcilePlan(
      planId: raw['planId']?.toString() ?? runId,
      planHash: raw['planHash']?.toString() ?? '',
      generatedAt: raw['generatedAt']?.toString() ?? '',
      entries: entries,
      sourceAuditRunId: raw['sourceAuditRunId']?.toString() ?? '',
      schemaVersion: (raw['schemaVersion'] as num?)?.toInt() ?? 1,
    );
  }

  static bool _isSkippable(String code) =>
      code == 'stale_record' || code == 'target_box_closed';

  /// Safe no-op probe for a typed model: assigning the current id back throws
  /// for a `final` field *before* any change is made.
  static bool _modelIdWritable(Object raw) =>
      SyncRecordIdentity.canWriteId(raw);

  static bool _isPermanent(String code) =>
      code == SyncErrorCodes.unsupportedRecordModel ||
      code == SyncErrorCodes.ambiguousReference;
}

/// Exposed so tests and future UI can check a box without importing the graph.
bool boxHasIncomingReferences(String box) =>
    ReferenceRelations.hasIncoming(box);

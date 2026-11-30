/// Phase 3 — bounded, persistent, deduplicated local work queue.
///
/// Queue logic never touches Hive directly: every persistent write goes
/// through [SyncRepository.writeSidecar], which is journal-wrapped and owns
/// the single-writer guarantee. Phase 3 jobs perform no external I/O.
library;

import 'package:uuid/uuid.dart';

import '../sync_boxes.dart';
import '../sync_models.dart';
import '../sync_repository.dart';
import '../sync_status.dart';

/// Outcome of [SyncQueue.recover].
class QueueRecoveryReport {
  const QueueRecoveryReport({
    this.requeued = 0,
    this.failed = 0,
    this.pointersRebuilt = 0,
    this.pointersRemoved = 0,
    this.skipped = 0,
  });

  final int requeued;
  final int failed;
  final int pointersRebuilt;
  final int pointersRemoved;
  final int skipped;

  Map<String, Object?> toMap() => {
    'requeued': requeued,
    'failed': failed,
    'pointersRebuilt': pointersRebuilt,
    'pointersRemoved': pointersRemoved,
    'skipped': skipped,
  };
}

/// Phase 3 local queue.
///
/// Ordering is explicit: candidates are sorted by `seq`, never by Hive key
/// ordering. `seq` is monotonic per queue and restored from `stat|queue`
/// (recomputed from stored jobs if the counter is missing or corrupt).
class SyncQueue {
  SyncQueue(
    this._repo, {
    this.maxActiveJobs = 5000,
    this.maxJobsPerRecord = 8,
    this.maxAttempts = JournalLimits.maxAttempts,
    this.crashRetryLimit = 3,
    this.retryBase = const Duration(seconds: 2),
    this.retryCap = const Duration(minutes: 5),
    this.completedRetention = const Duration(hours: 24),
    this.cancelledRetention = const Duration(hours: 1),
    this.maxPayloadBytes = SyncSchema.maxValueBytes,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final SyncRepository _repo;
  final int maxActiveJobs;
  final int maxJobsPerRecord;
  final int maxAttempts;
  final int crashRetryLimit;
  final Duration retryBase;
  final Duration retryCap;
  final Duration completedRetention;
  final Duration cancelledRetention;
  final int maxPayloadBytes;
  final DateTime Function() _clock;

  static final Uuid _uuid = Uuid();
  static const String _jobPrefix = 'job|';
  static const String _pointerPrefix = 'dedup|';

  String get _now => SyncTime.iso(_clock());

  // -------------------------------------------------------------------------
  // Reads
  // -------------------------------------------------------------------------

  /// All parseable jobs. Corrupt entries are skipped (never deleted) so they
  /// stay available as evidence.
  Future<List<QueueJob>> listJobs() async {
    final out = <QueueJob>[];
    for (final key in _repo.sidecarKeys(SyncBoxes.queue, prefix: _jobPrefix)) {
      final raw = _repo.readSidecarMap(SyncBoxes.queue, key);
      if (raw == null) continue;
      try {
        out.add(QueueJob.fromMap(raw));
      } on FormatException {
        continue;
      }
    }
    return out;
  }

  Future<List<QueueJob>> activeJobs() async {
    final jobs = await listJobs();
    return jobs.where((job) => job.isActive).toList();
  }

  Future<QueueJob?> findJob(String operationId) async {
    for (final job in await listJobs()) {
      if (job.operationId == operationId) return job;
    }
    return null;
  }

  /// `canonicalId -> active job count` (used by metadata repair).
  Future<Map<String, int>> activeJobSummary() async {
    final out = <String, int>{};
    for (final job in await activeJobs()) {
      final id = job.canonicalId;
      if (id == null || id.isEmpty) continue;
      out[id] = (out[id] ?? 0) + 1;
    }
    return out;
  }

  Future<Map<String, Object?>> stat() async =>
      _repo.readSidecarMap(SyncBoxes.queue, SyncRepository.queueStatKey) ??
      _emptyStat();

  // -------------------------------------------------------------------------
  // Enqueue (dedup + bounds + FIFO seq)
  // -------------------------------------------------------------------------

  Future<QueueJob> enqueue({
    required String type,
    required String targetBox,
    String? canonicalId,
    Map<String, Object?> payload = const {},
    String? dedupKeyOverride,
  }) async {
    if (!SyncJobTypes.isKnown(type)) {
      throw UnsupportedJobTypeException(type);
    }
    if (!SyncBoxes.all.contains(targetBox)) {
      throw SyncException(
        SyncErrorCodes.forbiddenTarget,
        'Phase 3 jobs may only target sidecar boxes, got "$targetBox".',
      );
    }
    final normalized = SyncCanonical.normalize(payload);
    if (normalized is! Map<String, Object?>) {
      throw const UnsupportedValueException('queue payload must be a map');
    }
    final payloadHash = SyncCanonical.hash(normalized);
    final dedupKey =
        dedupKeyOverride ??
        '$type|$targetBox|${canonicalId ?? '*'}|$payloadHash';

    final jobs = await listJobs();

    // R4/coalescing: same dedup key never creates a second job.
    final sameKey =
        jobs.where((job) => job.dedupKey == dedupKey && job.isActive).toList()
          ..sort((a, b) => a.seq.compareTo(b.seq));
    if (sameKey.isNotEmpty) {
      final existing = sameKey.first;
      final updated = existing.state == QueueState.processing
          ? existing.copyWith(rerunRequested: true, updatedAt: _now)
          : existing.copyWith(updatedAt: _now);
      final next = _replace(jobs, updated);
      await _writeJobs([updated], jobs: next);
      return updated;
    }

    final active = jobs.where((job) => job.isActive).toList();
    if (active.length >= maxActiveJobs) {
      throw QueueFullException(maxActiveJobs);
    }

    // Latest-state-wins for the same record: older queued jobs are cancelled.
    final superseded = <QueueJob>[];
    if (canonicalId != null && canonicalId.isNotEmpty) {
      final sameRecord =
          active.where((job) => job.canonicalId == canonicalId).toList()
            ..sort((a, b) => a.seq.compareTo(b.seq));
      for (final job in sameRecord) {
        if (job.dedupKey == dedupKey) continue;
        if (job.state == QueueState.pending || job.state == QueueState.retry) {
          superseded.add(
            job.copyWith(state: QueueState.cancelled, updatedAt: _now),
          );
        }
      }
    }

    final seq = _nextSeq(jobs);
    final now = _now;
    final job = QueueJob(
      operationId: _uuid.v4(),
      seq: seq,
      type: type,
      targetBox: targetBox,
      canonicalId: canonicalId,
      dedupKey: dedupKey,
      payloadHash: payloadHash,
      payload: normalized,
      state: QueueState.pending,
      priority: SyncJobTypes.priorityOf(type),
      attempts: 0,
      crashCount: 0,
      maxAttempts: maxAttempts,
      createdAt: now,
      updatedAt: now,
    );

    // Per-record cap: cancel oldest still-pending jobs when full.
    var next = _replace(jobs, job);
    for (final old in superseded) {
      next = _replace(next, old);
    }
    final recordActive =
        next
            .where(
              (entry) =>
                  entry.isActive &&
                  canonicalId != null &&
                  entry.canonicalId == canonicalId,
            )
            .toList()
          ..sort((a, b) => a.seq.compareTo(b.seq));
    if (canonicalId != null && recordActive.length > maxJobsPerRecord) {
      var overflow = recordActive.length - maxJobsPerRecord;
      for (final entry in recordActive) {
        if (overflow <= 0) break;
        if (entry.state != QueueState.pending) continue;
        next = _replace(
          next,
          entry.copyWith(state: QueueState.cancelled, updatedAt: _now),
        );
        overflow--;
      }
      if (overflow > 0) throw QueueFullException(maxJobsPerRecord);
    }

    final writeSet = [
      for (final old in superseded)
        next.firstWhere((entry) => entry.operationId == old.operationId),
      job,
    ];
    await _writeJobs(writeSet, jobs: next, includePointer: job);
    return job;
  }

  // -------------------------------------------------------------------------
  // Claim / state transitions (single worker)
  // -------------------------------------------------------------------------

  /// Oldest eligible job by `seq`. Per-record serialization: a record with a
  /// processing job is skipped.
  Future<QueueJob?> claimNext() async {
    final jobs = await listJobs();
    final busy = <String>{
      for (final job in jobs)
        if (job.state == QueueState.processing && job.canonicalId != null)
          job.canonicalId!,
    };
    final now = _clock().toUtc();
    final candidates = jobs.where((job) {
      if (job.state != QueueState.pending && job.state != QueueState.retry) {
        return false;
      }
      if (job.canonicalId != null && busy.contains(job.canonicalId)) {
        return false;
      }
      final notBefore = job.notBefore;
      if (notBefore == null) return true;
      final gate = DateTime.tryParse(notBefore);
      return gate == null || !gate.toUtc().isAfter(now);
    }).toList()..sort((a, b) => a.seq.compareTo(b.seq));
    if (candidates.isEmpty) return null;
    final claimed = candidates.first.copyWith(
      state: QueueState.processing,
      updatedAt: _now,
    );
    await _writeJobs([claimed], jobs: _replace(jobs, claimed));
    return claimed;
  }

  Future<QueueJob> complete(String operationId) async {
    final (job, jobs) = await _requireJob(operationId);
    final updated = job.copyWith(
      state: QueueState.completed,
      updatedAt: _now,
      completedAt: _now,
      clearError: true,
      clearNotBefore: true,
    );
    await _writeJobs([updated], jobs: _replace(jobs, updated));
    return updated;
  }

  /// Transient failure. Attempts increment; terminal after `maxAttempts`.
  Future<QueueJob> retry(String operationId, {String? error}) async {
    final (job, jobs) = await _requireJob(operationId);
    final attempts = job.attempts + 1;
    if (attempts >= job.maxAttempts) {
      final failed = job.copyWith(
        state: QueueState.failed,
        attempts: attempts,
        updatedAt: _now,
        lastError: error ?? 'max_attempts',
      );
      await _writeJobs([failed], jobs: _replace(jobs, failed));
      return failed;
    }
    final delay = _backoff(attempts);
    final gate = _clock().toUtc().add(delay);
    final updated = job.copyWith(
      state: QueueState.retry,
      attempts: attempts,
      notBefore: gate.toIso8601String(),
      updatedAt: _now,
      lastError: error,
    );
    await _writeJobs([updated], jobs: _replace(jobs, updated));
    return updated;
  }

  Future<QueueJob> fail(String operationId, {String? error}) async {
    final (job, jobs) = await _requireJob(operationId);
    final updated = job.copyWith(
      state: QueueState.failed,
      updatedAt: _now,
      lastError: error ?? 'permanent_failure',
      clearNotBefore: true,
    );
    await _writeJobs([updated], jobs: _replace(jobs, updated));
    return updated;
  }

  Future<QueueJob> cancel(String operationId) async {
    final (job, jobs) = await _requireJob(operationId);
    if (job.state == QueueState.processing) {
      throw const InvalidStateTransitionException('processing', 'cancelled');
    }
    if (!job.isActive) return job;
    final updated = job.copyWith(
      state: QueueState.cancelled,
      updatedAt: _now,
      clearNotBefore: true,
    );
    await _writeJobs([updated], jobs: _replace(jobs, updated));
    return updated;
  }

  // -------------------------------------------------------------------------
  // Crash recovery / retention
  // -------------------------------------------------------------------------

  /// Startup repair. Idempotent: running twice yields zero changes.
  ///
  /// - `processing` leftovers -> `pending` (crashCount++, attempts++);
  ///   over the crash/attempt budget -> `failed` (no infinite loop).
  /// - missing `dedup` pointers reconstructed from jobs;
  /// - orphan `dedup` pointers removed (safe, they point at nothing);
  /// - `stat|queue` counters recomputed from stored jobs.
  Future<QueueRecoveryReport> recover() async {
    final jobs = await listJobs();
    var requeued = 0;
    var failed = 0;
    final changed = <QueueJob>[];
    for (final job in jobs) {
      if (job.state != QueueState.processing) continue;
      final crashCount = job.crashCount + 1;
      final attempts = job.attempts + 1;
      final terminal =
          crashCount > crashRetryLimit || attempts >= job.maxAttempts;
      final updated = job.copyWith(
        state: terminal ? QueueState.failed : QueueState.pending,
        crashCount: crashCount,
        attempts: attempts,
        updatedAt: _now,
        lastError: terminal ? 'crash_budget_exhausted' : 'crash_recovered',
        clearNotBefore: true,
      );
      changed.add(updated);
      if (terminal) {
        failed++;
      } else {
        requeued++;
      }
    }
    if (changed.isNotEmpty) {
      final next = _applyAll(jobs, changed);
      await _writeJobs(changed, jobs: next);
    }

    var pointersRebuilt = 0;
    var pointersRemoved = 0;
    final current = changed.isEmpty ? jobs : _applyAll(jobs, changed);
    final byId = {for (final job in current) job.operationId: job};
    final existingPointers = _repo.sidecarKeys(
      SyncBoxes.queue,
      prefix: _pointerPrefix,
    );
    final knownPointers = <String>{for (final key in existingPointers) key};

    final missingPointers = <String, JournalSlot>{};
    for (final job in current.where((entry) => entry.isActive)) {
      final key = RepositoryKeys.dedup(job.dedupKey);
      if (knownPointers.contains(key)) continue;
      missingPointers[key] = JournalSlot.of({
        'operationId': job.operationId,
        'seq': job.seq,
      });
    }
    if (missingPointers.isNotEmpty) {
      await _writeSlotsChunked(missingPointers, 'queueEnqueue');
      pointersRebuilt = missingPointers.length;
    }

    final orphanPointers = <String, JournalSlot>{};
    for (final key in existingPointers) {
      final pointer = _repo.readSidecarMap(SyncBoxes.queue, key);
      final id = pointer?['operationId'];
      if (id is String && byId.containsKey(id)) continue;
      orphanPointers[key] = JournalSlot.absent();
    }
    if (orphanPointers.isNotEmpty) {
      await _writeSlotsChunked(orphanPointers, 'queueCompact');
      pointersRemoved = orphanPointers.length;
    }

    await recomputeCounters();
    return QueueRecoveryReport(
      requeued: requeued,
      failed: failed,
      pointersRebuilt: pointersRebuilt,
      pointersRemoved: pointersRemoved,
    );
  }

  /// Pure counter repair (also part of [recover]).
  Future<Map<String, Object?>> recomputeCounters() async {
    final jobs = await listJobs();
    final stat = _computeStat(jobs);
    await _repo.writeSidecar(
      targetBox: SyncBoxes.queue,
      operationType: 'queueCompact',
      after: {RepositoryKeys.stat: JournalSlot.of(stat)},
    );
    return stat;
  }

  /// Completed > 24 h and cancelled > 1 h are pruned with their pointers.
  Future<int> prune() async {
    final jobs = await listJobs();
    final now = _clock().toUtc();
    final remove = <QueueJob>[];
    for (final job in jobs) {
      final terminalAt = DateTime.tryParse(job.completedAt ?? job.updatedAt);
      if (terminalAt == null) continue;
      final age = now.difference(terminalAt.toUtc());
      if (job.state == QueueState.completed && age > completedRetention) {
        remove.add(job);
      } else if (job.state == QueueState.cancelled &&
          age > cancelledRetention) {
        remove.add(job);
      }
    }
    if (remove.isEmpty) {
      await recomputeCounters();
      return 0;
    }
    final slots = <String, JournalSlot>{};
    for (final job in remove) {
      slots[RepositoryKeys.job(job.seq, job.operationId)] =
          JournalSlot.absent();
    }
    await _writeSlotsChunked(slots, 'queueCompact');
    final remaining = jobs.where(
      (job) => !remove.any((gone) => gone.operationId == job.operationId),
    );
    final liveDedup = {
      for (final job in remaining) RepositoryKeys.dedup(job.dedupKey),
    };
    final orphanPointers = <String, JournalSlot>{};
    for (final key in _repo.sidecarKeys(
      SyncBoxes.queue,
      prefix: _pointerPrefix,
    )) {
      if (liveDedup.contains(key)) continue;
      orphanPointers[key] = JournalSlot.absent();
    }
    await _writeSlotsChunked(orphanPointers, 'queueCompact');
    await recomputeCounters();
    return remove.length;
  }

  // -------------------------------------------------------------------------
  // Internals
  // -------------------------------------------------------------------------

  Future<(QueueJob, List<QueueJob>)> _requireJob(String operationId) async {
    final jobs = await listJobs();
    for (final job in jobs) {
      if (job.operationId == operationId) return (job, jobs);
    }
    throw UnknownJobException(operationId);
  }

  Future<void> _writeJobs(
    List<QueueJob> changed, {
    required List<QueueJob> jobs,
    QueueJob? includePointer,
  }) async {
    const chunk = 5; // job keys + pointer + stat stays under JournalLimits
    for (var i = 0; i < changed.length; i += chunk) {
      final slice = changed.skip(i).take(chunk).toList();
      final slots = <String, JournalSlot>{
        for (final job in slice)
          RepositoryKeys.job(job.seq, job.operationId): JournalSlot.of(
            job.toMap(),
          ),
      };
      final isLast = i + chunk >= changed.length;
      if (isLast) {
        if (includePointer != null && includePointer.isActive) {
          slots[RepositoryKeys.dedup(includePointer.dedupKey)] = JournalSlot.of(
            {
              'operationId': includePointer.operationId,
              'seq': includePointer.seq,
            },
          );
        }
        slots[RepositoryKeys.stat] = JournalSlot.of(_computeStat(jobs));
      }
      if (slots.isEmpty) continue;
      await _repo.writeSidecar(
        targetBox: SyncBoxes.queue,
        operationType: 'queueState',
        after: slots,
      );
    }
  }

  Future<void> _writeSlotsChunked(
    Map<String, JournalSlot> slots,
    String operationType,
  ) async {
    if (slots.isEmpty) return;
    final entries = slots.entries.toList();
    for (var i = 0; i < entries.length; i += JournalLimits.maxKeys) {
      await _repo.writeSidecar(
        targetBox: SyncBoxes.queue,
        operationType: operationType,
        after: {
          for (final entry in entries.skip(i).take(JournalLimits.maxKeys))
            entry.key: entry.value,
        },
      );
    }
  }

  int _nextSeq(List<QueueJob> jobs) {
    var maxSeq = 0;
    for (final job in jobs) {
      if (job.seq > maxSeq) maxSeq = job.seq;
    }
    return maxSeq + 1;
  }

  Map<String, Object?> _computeStat(List<QueueJob> jobs) {
    final current = _repo.readSidecarMap(SyncBoxes.queue, RepositoryKeys.stat);
    var pending = 0;
    var processing = 0;
    for (final job in jobs) {
      if (job.state == QueueState.pending || job.state == QueueState.retry) {
        pending++;
      } else if (job.state == QueueState.processing) {
        processing++;
      }
    }
    return {
      'nextSeq': _nextSeq(jobs),
      'pendingCount': pending,
      'processingCount': processing,
      'lastCompactAt': current?['lastCompactAt'],
      'schemaVersion': SyncSchema.version,
    };
  }

  Map<String, Object?> _emptyStat() => {
    'nextSeq': 1,
    'pendingCount': 0,
    'processingCount': 0,
    'lastCompactAt': null,
    'schemaVersion': SyncSchema.version,
  };

  List<QueueJob> _replace(List<QueueJob> jobs, QueueJob updated) {
    final out = <QueueJob>[];
    var found = false;
    for (final job in jobs) {
      if (job.operationId == updated.operationId) {
        out.add(updated);
        found = true;
      } else {
        out.add(job);
      }
    }
    if (!found) out.add(updated);
    return out;
  }

  List<QueueJob> _applyAll(List<QueueJob> jobs, List<QueueJob> updates) {
    var out = jobs;
    for (final update in updates) {
      out = _replace(out, update);
    }
    return out;
  }

  Duration _backoff(int attempts) {
    final exponent = attempts <= 1 ? 0 : attempts - 1;
    final seconds = retryBase.inSeconds * (1 << exponent);
    if (seconds >= retryCap.inSeconds) return retryCap;
    return Duration(seconds: seconds);
  }
}

/// Shared key builders so the queue and repository cannot drift apart.
abstract final class RepositoryKeys {
  static String job(int seq, String operationId) =>
      'job|${seq.toString().padLeft(16, '0')}|'
      '${SyncRepository.encodeKeyPart(operationId)}';

  static String dedup(String dedupKey) =>
      SyncRepository.dedupKey(SyncCanonical.hash({'dedupKey': dedupKey}));

  static const String stat = SyncRepository.queueStatKey;
}

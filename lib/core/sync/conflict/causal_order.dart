/// Phase 11 — pure causal revision evaluation (Doc 05 §2, §6, §8).
///
/// No wall-clock value participates in ordering: `updatedAt`, device clock and
/// `rev` are deliberately ignored. The only inputs are version vectors,
/// hashes, parent hints and sidecar deletion/schema/device state.
library;

import 'package:flutter/foundation.dart' show immutable;

import 'package:lifeos/core/sync/serialization/record_envelope.dart';
import 'package:lifeos/core/sync/sync_models.dart';

/// Classification of two revisions of the same canonical record.
enum CausalClass {
  /// Same content and same deletion state: nothing to do.
  converged,

  /// Both sides carry a tombstone: converged delete (never resurrected here).
  convergedDelete,

  /// Local content causally contains remote content: upload / fast-forward.
  localAhead,

  /// Remote content causally contains local content: download / fast-forward.
  remoteAhead,

  /// Neither side is a causal descendant of the other.
  concurrent,

  /// One side deleted while the other edited; the edit must be preserved.
  deleteVsEdit,

  /// A common ancestor is missing or untrustworthy; no safe merge exists.
  unknownBase,

  /// A newer schema is present; this build must stay read-only.
  schemaBlocked,

  /// A stale/revoked device is trying to move the record forward.
  staleDeviceBlocked,
}

/// Which side carries the live edit in a delete-vs-edit collision.
enum EditedSide { none, local, remote }

/// Immutable, injection-friendly view of one revision.
@immutable
class RevisionSnapshot {
  const RevisionSnapshot({
    required this.recordId,
    required this.hash,
    this.baseHash,
    this.parentHash,
    this.versionVector = const <String, int>{},
    this.baseFieldHashes = const <String, String>{},
    this.deleted = false,
    this.deletedAt,
    this.deviceTag = '',
    this.deviceState = 'active',
    this.schemaVersion = 1,
    this.rev = 0,
  });

  factory RevisionSnapshot.fromEnvelope(
    RecordEnvelope envelope, {
    String? deviceState,
  }) => RevisionSnapshot(
    recordId: envelope.id,
    hash: envelope.hash,
    baseHash: envelope.baseHash,
    parentHash: envelope.parentHash,
    versionVector: envelope.versionVector,
    baseFieldHashes: envelope.baseFieldHashes,
    deleted: envelope.deleted,
    deletedAt: envelope.deletedAt,
    deviceTag: envelope.deviceTag,
    deviceState: deviceState ?? 'active',
    schemaVersion: envelope.schemaVersion,
    rev: envelope.rev,
  );

  final String recordId;
  final String? hash;
  final String? baseHash;
  final String? parentHash;
  final Map<String, int> versionVector;
  final Map<String, String> baseFieldHashes;
  final bool deleted;
  final String? deletedAt;
  final String deviceTag;
  final String deviceState;
  final int schemaVersion;
  final int rev;

  bool get isTombstone => deleted;
  bool get isStaleOrRevoked =>
      deviceState == 'stale' || deviceState == 'revoked';
}

/// Result of [CausalOrder.evaluate]. `reason` is a stable wire token; it never
/// carries payload, paths, credentials or raw exception text.
@immutable
class CausalVerdict {
  const CausalVerdict({
    required this.kind,
    required this.reason,
    this.editedSide = EditedSide.none,
  });

  final CausalClass kind;
  final String reason;
  final EditedSide editedSide;

  bool get isConverged =>
      kind == CausalClass.converged || kind == CausalClass.convergedDelete;

  bool get isFastForward =>
      kind == CausalClass.localAhead || kind == CausalClass.remoteAhead;

  bool get requiresUser =>
      kind == CausalClass.concurrent ||
      kind == CausalClass.deleteVsEdit ||
      kind == CausalClass.unknownBase ||
      kind == CausalClass.staleDeviceBlocked;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'class': kind.name,
    'reason': reason,
    'editedSide': editedSide.name,
  };
}

/// Formal vector-clock comparison. `true` means `a` strictly dominates `b`:
/// every component is >= and at least one component is >.
abstract final class VectorClock {
  static bool dominates(Map<String, int> a, Map<String, int> b) {
    var strictlyGreater = false;
    for (final entry in a.entries) {
      if ((b[entry.key] ?? 0) > entry.value) return false;
      if (entry.value > (b[entry.key] ?? 0)) strictlyGreater = true;
    }
    for (final entry in b.entries) {
      if (!a.containsKey(entry.key) && entry.value > 0) return false;
    }
    return strictlyGreater;
  }

  static bool equal(Map<String, int> a, Map<String, int> b) {
    final keys = <String>{...a.keys, ...b.keys};
    for (final key in keys) {
      if ((a[key] ?? 0) != (b[key] ?? 0)) return false;
    }
    return true;
  }
}

/// Deterministic evaluator. Callers supply fully built snapshots; this class
/// performs no I/O and reads no clock.
abstract final class CausalOrder {
  static CausalVerdict evaluate({
    required RevisionSnapshot local,
    required RevisionSnapshot remote,
  }) {
    if (local.schemaVersion > SyncSchema.version ||
        remote.schemaVersion > SyncSchema.version) {
      return const CausalVerdict(
        kind: CausalClass.schemaBlocked,
        reason: 'schema_newer_than_supported',
      );
    }

    if (local.deleted && remote.deleted) {
      if (local.hash == null ||
          remote.hash == null ||
          local.hash == remote.hash) {
        return const CausalVerdict(
          kind: CausalClass.convergedDelete,
          reason: 'both_tombstones',
        );
      }
      return const CausalVerdict(
        kind: CausalClass.concurrent,
        reason: 'distinct_tombstone_content',
      );
    }

    if (local.deleted != remote.deleted) {
      return CausalVerdict(
        kind: CausalClass.deleteVsEdit,
        reason: 'deleted_elsewhere',
        editedSide: local.deleted ? EditedSide.remote : EditedSide.local,
      );
    }

    if (local.hash == null || remote.hash == null) {
      return const CausalVerdict(
        kind: CausalClass.unknownBase,
        reason: 'missing_content_hash',
      );
    }

    if (local.hash == remote.hash) {
      return const CausalVerdict(
        kind: CausalClass.converged,
        reason: 'same_content_hash',
      );
    }

    final base = _commonBase(local, remote);
    if (base == null) {
      return const CausalVerdict(
        kind: CausalClass.unknownBase,
        reason: 'common_base_missing',
      );
    }

    var verdict = _classifyWithBase(local: local, remote: remote, base: base);

    if (verdict.kind == CausalClass.localAhead && remote.isStaleOrRevoked) {
      verdict = const CausalVerdict(
        kind: CausalClass.staleDeviceBlocked,
        reason: 'stale_device_upload_blocked',
      );
    } else if (verdict.kind == CausalClass.remoteAhead &&
        local.isStaleOrRevoked) {
      verdict = const CausalVerdict(
        kind: CausalClass.staleDeviceBlocked,
        reason: 'stale_device_download_blocked',
      );
    }
    return verdict;
  }

  static String? _commonBase(RevisionSnapshot local, RevisionSnapshot remote) {
    final left = local.baseHash;
    final right = remote.baseHash;
    if (left == null || left.isEmpty) return null;
    if (right != null && right.isNotEmpty && right != left) return null;
    return left;
  }

  static CausalVerdict _classifyWithBase({
    required RevisionSnapshot local,
    required RevisionSnapshot remote,
    required String base,
  }) {
    if (local.hash == base && remote.hash != base) {
      return const CausalVerdict(
        kind: CausalClass.remoteAhead,
        reason: 'local_unchanged_from_base',
      );
    }
    if (remote.hash == base && local.hash != base) {
      return const CausalVerdict(
        kind: CausalClass.localAhead,
        reason: 'remote_unchanged_from_base',
      );
    }

    if (local.parentHash == remote.hash && remote.hash != base) {
      return const CausalVerdict(
        kind: CausalClass.localAhead,
        reason: 'linear_parent_chain_local',
      );
    }
    if (remote.parentHash == local.hash && local.hash != base) {
      return const CausalVerdict(
        kind: CausalClass.remoteAhead,
        reason: 'linear_parent_chain_remote',
      );
    }

    final localAhead = VectorClock.dominates(
      local.versionVector,
      remote.versionVector,
    );
    final remoteAhead = VectorClock.dominates(
      remote.versionVector,
      local.versionVector,
    );

    if (localAhead && remote.hash == base) {
      return const CausalVerdict(
        kind: CausalClass.localAhead,
        reason: 'vector_dominance_remote_seen',
      );
    }
    if (remoteAhead && local.hash == base) {
      return const CausalVerdict(
        kind: CausalClass.remoteAhead,
        reason: 'vector_dominance_local_seen',
      );
    }
    if (localAhead) {
      return const CausalVerdict(
        kind: CausalClass.concurrent,
        reason: 'local_ahead_with_unseen_remote_change',
      );
    }
    if (remoteAhead) {
      return const CausalVerdict(
        kind: CausalClass.concurrent,
        reason: 'remote_ahead_with_unseen_local_change',
      );
    }
    if (VectorClock.equal(local.versionVector, remote.versionVector)) {
      return const CausalVerdict(
        kind: CausalClass.concurrent,
        reason: 'same_causal_point_different_content',
      );
    }
    return const CausalVerdict(
      kind: CausalClass.concurrent,
      reason: 'divergent_vectors',
    );
  }
}

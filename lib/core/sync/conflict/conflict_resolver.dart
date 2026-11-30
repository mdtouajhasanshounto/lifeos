/// Phase 11 — injectable conflict resolver and typed Conflict Center data.
///
/// This is pure orchestration: it never opens Hive, performs network calls or
/// writes user records. Callers receive a typed decision and remain the only
/// component allowed to apply changes.
library;

import 'package:flutter/foundation.dart' show immutable;

import 'package:lifeos/core/sync/conflict/causal_order.dart';
import 'package:lifeos/core/sync/conflict/conflict_copy.dart';
import 'package:lifeos/core/sync/conflict/merge_rules.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_status.dart';

/// Media slot descriptor. Only hashes/slots are compared; file paths and names
/// are never emitted into conflict evidence.
@immutable
class MediaSlot {
  const MediaSlot({required this.slot, required this.sha256});

  final String slot;
  final String sha256;

  Map<String, Object?> toMap() => <String, Object?>{
    'slot': slot,
    'sha256': sha256,
  };
}

/// One side of a conflict candidate.
@immutable
class ConflictParty {
  const ConflictParty({
    required this.revision,
    required this.data,
    this.media = const <MediaSlot>[],
    this.updatedAt,
  });

  final RevisionSnapshot revision;
  final Map<String, Object?> data;
  final List<MediaSlot> media;
  final String? updatedAt;
}

/// Complete, injectable input for one conflict decision.
@immutable
class ConflictCandidate {
  const ConflictCandidate({
    required this.box,
    required this.module,
    required this.canonicalId,
    required this.local,
    required this.remote,
    required this.policy,
    required this.now,
    this.hasBaseSnapshot = false,
    this.baseData = const <String, Object?>{},
    this.localTombstones = const <SessionTombstone>[],
    this.remoteTombstones = const <SessionTombstone>[],
    this.safeLabel = 'Record',
  });

  final String box;
  final String module;
  final String canonicalId;
  final ConflictParty local;
  final ConflictParty remote;
  final ConflictPolicy policy;
  final DateTime now;

  /// True when a verified last-synced snapshot is available. Without it, only
  /// fields whose base value can be recovered from the unchanged side are
  /// mergeable; everything else becomes NeedsUser.
  final bool hasBaseSnapshot;
  final Map<String, Object?> baseData;
  final List<SessionTombstone> localTombstones;
  final List<SessionTombstone> remoteTombstones;

  /// A display label already sanitized by the caller. Never record content.
  final String safeLabel;
}

/// User-facing actions. The UI only emits these tokens; it never mutates data.
enum ConflictAction {
  keepLocal('keep_local'),
  keepRemote('keep_remote'),
  keepBoth('keep_both'),
  editAndSave('edit_and_save'),
  detach('detach');

  const ConflictAction(this.wire);

  final String wire;
}

/// Callback/controller port for the Conflict Center. No route or repository
/// dependency is present here on purpose.
abstract interface class ConflictActionPort {
  Future<void> submit(String conflictId, ConflictAction action);
}

/// Typed, secret-free row rendered by the Conflict Center.
@immutable
class ConflictCenterItem {
  const ConflictCenterItem({
    required this.conflictId,
    required this.box,
    required this.module,
    required this.canonicalId,
    required this.reason,
    required this.state,
    required this.localHash,
    required this.remoteHash,
    required this.baseHash,
    required this.localDeviceTag,
    required this.remoteDeviceTag,
    required this.createdAt,
    required this.changedFields,
    this.copyId,
    this.requiresDetach = false,
  });

  final String conflictId;
  final String box;
  final String module;
  final String canonicalId;
  final String reason;
  final String state;
  final String localHash;
  final String remoteHash;
  final String? baseHash;
  final String localDeviceTag;
  final String remoteDeviceTag;
  final String createdAt;
  final List<String> changedFields;
  final String? copyId;
  final bool requiresDetach;

  /// Derived, content-free headline. No title, note text or media name is
  /// ever accepted from a payload.
  String get safeHeadline => '$module · $reason · $canonicalId';

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'conflictId': conflictId,
    'box': box,
    'module': module,
    'canonicalId': canonicalId,
    'reason': reason,
    'state': state,
    'localHash': localHash,
    'remoteHash': remoteHash,
    'baseHash': baseHash,
    'localDeviceTag': localDeviceTag,
    'remoteDeviceTag': remoteDeviceTag,
    'createdAt': createdAt,
    'changedFields': changedFields,
    'copyId': copyId,
    'requiresDetach': requiresDetach,
  };
}

/// Typed resolver outcome.
sealed class ConflictResolution {
  const ConflictResolution();

  String get wire;
}

@immutable
class NoConflictResolution extends ConflictResolution {
  const NoConflictResolution(this.reason);

  final String reason;

  @override
  String get wire => 'noop';
}

@immutable
class FastForwardLocalResolution extends ConflictResolution {
  const FastForwardLocalResolution(this.reason);

  final String reason;

  @override
  String get wire => 'fast_forward_upload';
}

@immutable
class FastForwardRemoteResolution extends ConflictResolution {
  const FastForwardRemoteResolution(this.reason);

  final String reason;

  @override
  String get wire => 'fast_forward_download';
}

@immutable
class MergedResolution extends ConflictResolution {
  const MergedResolution({
    required this.data,
    required this.changedFields,
    this.events = const <MergeEvent>[],
    this.removals = const <MergeEvent>[],
    this.derived = const <String, Object?>{},
  });

  final Map<String, Object?> data;
  final List<String> changedFields;
  final List<MergeEvent> events;
  final List<MergeEvent> removals;
  final Map<String, Object?> derived;

  @override
  String get wire => 'merged';
}

@immutable
class NeedsUserResolution extends ConflictResolution {
  const NeedsUserResolution({
    required this.item,
    required this.reasonCode,
    this.copyId,
    this.failedFields = const <String>{},
  });

  final ConflictCenterItem item;
  final String reasonCode;
  final String? copyId;
  final Set<String> failedFields;

  @override
  String get wire => 'needs_user';
}

@immutable
class MergePendingDetachResolution extends ConflictResolution {
  const MergePendingDetachResolution(this.item);

  final ConflictCenterItem item;

  @override
  String get wire => 'merge_pending_detach';
}

@immutable
class BlockedReadOnlyResolution extends ConflictResolution {
  const BlockedReadOnlyResolution(this.code);

  /// One of the existing [SyncErrorCodes] values.
  final String code;

  @override
  String get wire => 'blocked_read_only';
}

/// Pure resolver. A [ConflictCopyBook] is injected so tests can supply a fixed
/// clock and inspect copy counts without touching disk.
class ConflictResolver {
  ConflictResolver({ConflictCopyBook? copyBook})
    : copyBook = copyBook ?? ConflictCopyBook();

  final ConflictCopyBook copyBook;

  ConflictResolution resolve(ConflictCandidate candidate) {
    if (candidate.policy.isReadOnly(candidate.module)) {
      return const BlockedReadOnlyResolution(SyncErrorCodes.readOnly);
    }

    final verdict = CausalOrder.evaluate(
      local: candidate.local.revision,
      remote: candidate.remote.revision,
    );

    if (verdict.kind == CausalClass.schemaBlocked) {
      return const BlockedReadOnlyResolution(SyncErrorCodes.unsupportedSchema);
    }
    if (verdict.isConverged) {
      return NoConflictResolution(verdict.reason);
    }
    switch (verdict.kind) {
      case CausalClass.localAhead:
        return FastForwardLocalResolution(verdict.reason);
      case CausalClass.remoteAhead:
        return FastForwardRemoteResolution(verdict.reason);
      case CausalClass.staleDeviceBlocked:
        return _needsUser(
          candidate,
          reason: ConflictCopyReason.staleDevice,
          code: SyncErrorCodes.staleRecord,
          verdictReason: verdict.reason,
        );
      case CausalClass.deleteVsEdit:
        return _needsUser(
          candidate,
          reason: ConflictCopyReason.deletedElsewhere,
          code: SyncErrorCodes.identityConflict,
          verdictReason: verdict.reason,
        );
      case CausalClass.unknownBase:
        return _needsUser(
          candidate,
          reason: ConflictCopyReason.missingBase,
          code: SyncErrorCodes.metadataMissing,
          verdictReason: verdict.reason,
        );
      case CausalClass.concurrent:
        break;
      case CausalClass.converged:
      case CausalClass.convergedDelete:
      case CausalClass.schemaBlocked:
        throw const SyncException(
          SyncErrorCodes.invalidState,
          'Causal branch was handled before merge.',
        );
    }

    final mediaConflict = _mediaConflict(candidate);
    if (mediaConflict != null) {
      return _needsUser(
        candidate,
        reason: ConflictCopyReason.mediaDiverged,
        code: SyncErrorCodes.identityConflict,
        verdictReason: mediaConflict,
      );
    }

    return _mergeFields(candidate, verdict.reason);
  }

  ConflictResolution _mergeFields(
    ConflictCandidate candidate,
    String verdictReason,
  ) {
    final changed = changedFieldsOf(candidate);
    final events = <MergeEvent>[];
    final removals = <MergeEvent>[];
    final out = <String, Object?>{
      for (final entry in candidate.local.data.entries) entry.key: entry.value,
    };
    final failures = <({String field, String reason})>[];
    final derived = <String, Object?>{};

    final legacyField = candidate.policy.legacyMinutesField;
    var legacyMinutes = _intOf(
      candidate.local.data.containsKey(legacyField)
          ? candidate.local.data[legacyField]
          : candidate.remote.data[legacyField],
    );

    final sessionFields = <String>[];
    for (final field in changed) {
      if (candidate.policy.kindFor(field) == MergePolicyKind.sessionUnion) {
        if (candidate.policy.kindFor(field) != MergePolicyKind.manualOnly) {
          sessionFields.add(field);
        }
      }
    }
    if (changed.contains(legacyField) &&
        candidate.policy.kindFor(legacyField) ==
            MergePolicyKind.threeWayScalar) {
      final base = _baseFor(candidate, legacyField);
      final legacy = ThreeWayScalarRule.merge(
        field: legacyField,
        base: base.value,
        local: candidate.local.data[legacyField],
        remote: candidate.remote.data[legacyField],
        baseAvailable: base.available,
      );
      switch (legacy) {
        case MergeSuccess(:final value):
          out[legacyField] = value;
          legacyMinutes = _intOf(value);
        case MergeFailure():
          failures.add((field: legacyField, reason: legacy.reason));
      }
    }

    final sessionResults = <String, MergeSuccess>{};
    for (final field in sessionFields) {
      MergeResult result;
      try {
        final base = _baseFor(candidate, field);
        result = SessionUnionRule.merge(
          field: field,
          base: base.available
              ? MergeValueReader.sessions(base.value)
              : const <FocusSession>[],
          local: MergeValueReader.sessions(candidate.local.data[field]),
          remote: MergeValueReader.sessions(candidate.remote.data[field]),
          legacyManualMinutes: legacyMinutes,
          tombstones: [
            ...candidate.localTombstones,
            ...candidate.remoteTombstones,
          ],
        );
      } on SyncException catch (error) {
        result = MergeFailure(error.code);
      }
      switch (result) {
        case MergeSuccess():
          sessionResults[field] = result;
          derived['totalMinutes'] = result.derived['totalMinutes'];
          for (final target in candidate.policy.derivedFromSessions) {
            derived[target] = result.derived['totalMinutes'];
          }
        case MergeFailure(:final reason):
          failures.add((field: field, reason: reason));
      }
    }

    for (final field in changed) {
      if (field == legacyField || sessionResults.containsKey(field)) continue;
      final kind = candidate.policy.kindFor(field);
      if (!kind.isAutoMergeable) {
        failures.add((
          field: field,
          reason: kind == MergePolicyKind.manualOnly
              ? ConflictCopyReason.manualOnly
              : ConflictCopyReason.unsafeMergeRejected,
        ));
        continue;
      }

      final base = _baseFor(candidate, field);
      final at = SyncTime.iso(candidate.now.toUtc());
      MergeResult result;
      try {
        result = switch (kind) {
          MergePolicyKind.threeWayScalar => ThreeWayScalarRule.merge(
            field: field,
            base: base.value,
            local: candidate.local.data[field],
            remote: candidate.remote.data[field],
            baseAvailable: base.available,
          ),
          MergePolicyKind.eventState => EventStateRule.merge(
            field: field,
            base: base.available && base.value is Map
                ? EventState.fromMap(base.value)
                : null,
            local: EventState.fromMap(candidate.local.data[field]),
            remote: EventState.fromMap(candidate.remote.data[field]),
            baseAvailable: base.available,
            at: at,
            deviceTag: candidate.local.revision.deviceTag,
          ),
          MergePolicyKind.threeWaySet => ThreeWaySetRule.merge(
            field: field,
            base: base.available
                ? MergeValueReader.stringSet(base.value)
                : const <String>{},
            local: MergeValueReader.stringSet(candidate.local.data[field]),
            remote: MergeValueReader.stringSet(candidate.remote.data[field]),
            at: at,
            deviceTag: candidate.local.revision.deviceTag,
          ),
          MergePolicyKind.sessionUnion =>
            sessionResults[field] ?? const MergeFailure('session_unavailable'),
          MergePolicyKind.keyUnion => KeyUnionRule.merge(
            field: field,
            base: base.available
                ? MergeValueReader.stringMap(base.value)
                : const <String, Object?>{},
            local: MergeValueReader.stringMap(candidate.local.data[field]),
            remote: MergeValueReader.stringMap(candidate.remote.data[field]),
            baseAvailable: base.available,
            at: at,
            deviceTag: candidate.local.revision.deviceTag,
          ),
          MergePolicyKind.replaceWhole => _replaceWhole(candidate, field, at),
          MergePolicyKind.manualOnly => const MergeFailure(
            ConflictCopyReason.manualOnly,
          ),
        };
      } on SyncException catch (error) {
        result = MergeFailure(error.code);
      }

      switch (result) {
        case MergeSuccess(
          :final value,
          events: final successEvents,
          removals: final successRemovals,
        ):
          out[field] = value;
          events.addAll(successEvents);
          removals.addAll(successRemovals);
        case MergeFailure(:final reason):
          failures.add((field: field, reason: reason));
      }
    }

    if (failures.isNotEmpty) {
      final failedFields = {for (final failure in failures) failure.field};
      final failureReasons = {for (final failure in failures) failure.reason};
      final reason = failureReasons.contains(ConflictCopyReason.manualOnly)
          ? ConflictCopyReason.manualOnly
          : failureReasons.contains(ConflictCopyReason.unsafeMergeRejected)
          ? ConflictCopyReason.unsafeMergeRejected
          : ConflictCopyReason.sameField;
      return _needsUser(
        candidate,
        reason: reason,
        code: SyncErrorCodes.identityConflict,
        verdictReason: verdictReason,
        failedFields: failedFields,
      );
    }

    for (final entry in derived.entries) {
      out[entry.key] = entry.value;
    }
    for (final result in sessionResults.values) {
      for (final event in result.events) {
        events.add(event);
      }
      for (final removal in result.removals) {
        removals.add(removal);
      }
    }
    return MergedResolution(
      data: Map<String, Object?>.unmodifiable(out),
      changedFields: changed,
      events: List<MergeEvent>.unmodifiable(events),
      removals: List<MergeEvent>.unmodifiable(removals),
      derived: Map<String, Object?>.unmodifiable(derived),
    );
  }

  MergeResult _replaceWhole(
    ConflictCandidate candidate,
    String field,
    String at,
  ) {
    if (!candidate.policy.allowAuditedReplaceWhole ||
        candidate.local.updatedAt == null ||
        candidate.remote.updatedAt == null ||
        candidate.local.revision.rev > candidate.remote.revision.rev) {
      return const MergeFailure(ConflictCopyReason.unsafeMergeRejected);
    }
    final snapshotId = ConflictHashes.uuid(
      'replace-whole|${candidate.box}|${candidate.canonicalId}|$field|$at',
    );
    return MergeSuccess(
      value: candidate.remote.data[field],
      events: <MergeEvent>[
        MergeEvent(
          id: snapshotId,
          field: field,
          op: 'replace_whole_snapshot',
          value: snapshotId,
          at: at,
          deviceTag: candidate.remote.revision.deviceTag,
        ),
      ],
    );
  }

  ConflictResolution _needsUser(
    ConflictCandidate candidate, {
    required String reason,
    required String code,
    required String verdictReason,
    Set<String> failedFields = const <String>{},
  }) {
    final decision = copyBook.record(
      box: candidate.box,
      module: candidate.module,
      originalId: candidate.canonicalId,
      reason: reason,
      preservedLocal: <String, Object?>{
        'data': candidate.local.data,
        'deleted': candidate.local.revision.deleted,
        'hash': candidate.local.revision.hash,
        'media': [for (final slot in candidate.local.media) slot.toMap()],
      },
      preservedRemote: <String, Object?>{
        'data': candidate.remote.data,
        'deleted': candidate.remote.revision.deleted,
        'hash': candidate.remote.revision.hash,
        'media': [for (final slot in candidate.remote.media) slot.toMap()],
      },
      now: candidate.now,
      safeLabel: candidate.safeLabel,
      localHash: candidate.local.revision.hash,
      remoteHash: candidate.remote.revision.hash,
      baseHash: candidate.local.revision.baseHash,
      conflictDevice: candidate.local.revision.deviceTag,
      conflictPeerDevice: candidate.remote.revision.deviceTag,
    );

    final item = _item(
      candidate,
      reason: reason,
      state: decision.requiresDetach ? 'merge_pending' : 'open',
      copyId: decision.copy?.copyId,
      requiresDetach: decision.requiresDetach,
      failedFields: failedFields,
    );
    if (decision.requiresDetach) {
      return MergePendingDetachResolution(item);
    }
    return NeedsUserResolution(
      item: item,
      reasonCode: code,
      copyId: decision.copy?.copyId,
      failedFields: failedFields,
    );
  }

  ConflictCenterItem _item(
    ConflictCandidate candidate, {
    required String reason,
    required String state,
    String? copyId,
    required bool requiresDetach,
    Set<String> failedFields = const <String>{},
  }) {
    final changed =
        failedFields.isEmpty
              ? changedFieldsOf(candidate)
              : failedFields.toList()
          ..sort();
    return ConflictCenterItem(
      conflictId: ConflictHashes.uuid(
        'conflict|${candidate.box}|${candidate.canonicalId}|$reason|'
        '${candidate.local.revision.hash}|${candidate.remote.revision.hash}',
      ),
      box: candidate.box,
      module: candidate.module,
      canonicalId: candidate.canonicalId,
      reason: reason,
      state: state,
      localHash: candidate.local.revision.hash ?? '',
      remoteHash: candidate.remote.revision.hash ?? '',
      baseHash: candidate.local.revision.baseHash,
      localDeviceTag: candidate.local.revision.deviceTag,
      remoteDeviceTag: candidate.remote.revision.deviceTag,
      createdAt: SyncTime.iso(candidate.now.toUtc()),
      changedFields: changed,
      copyId: copyId,
      requiresDetach: requiresDetach,
    );
  }

  ({Object? value, bool available}) _baseFor(
    ConflictCandidate candidate,
    String field,
  ) {
    final localValue = candidate.local.data[field];
    final remoteValue = candidate.remote.data[field];
    final baseHash =
        candidate.local.revision.baseFieldHashes[field] ??
        candidate.remote.revision.baseFieldHashes[field];
    if (baseHash != null && baseHash.isNotEmpty) {
      if (candidate.local.data.containsKey(field) &&
          _hashOf(localValue) == baseHash) {
        return (value: localValue, available: true);
      }
      if (candidate.remote.data.containsKey(field) &&
          _hashOf(remoteValue) == baseHash) {
        return (value: remoteValue, available: true);
      }
    }
    if (candidate.hasBaseSnapshot && candidate.baseData.containsKey(field)) {
      return (value: candidate.baseData[field], available: true);
    }
    return (value: null, available: false);
  }

  String? _mediaConflict(ConflictCandidate candidate) {
    final left = {
      for (final slot in candidate.local.media) slot.slot: slot.sha256,
    };
    final right = {
      for (final slot in candidate.remote.media) slot.slot: slot.sha256,
    };
    final slots = ConflictHashes.sorted(<String>{...left.keys, ...right.keys});
    for (final slot in slots) {
      final a = left[slot];
      final b = right[slot];
      if (a != null && b != null && a != b) return 'media_slot_$slot';
    }
    return null;
  }

  static String? _hashOf(Object? value) {
    try {
      return SyncCanonical.hash(value);
    } catch (_) {
      return null;
    }
  }

  static int _intOf(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return 0;
  }

  /// Fields whose canonical values differ between the two sides.
  static List<String> changedFieldsOf(ConflictCandidate candidate) {
    final keys = ConflictHashes.sorted(<String>{
      ...candidate.local.data.keys,
      ...candidate.remote.data.keys,
    });
    return [
      for (final key in keys)
        if (!_sameField(
          candidate.local.data.containsKey(key),
          candidate.local.data[key],
          candidate.remote.data.containsKey(key),
          candidate.remote.data[key],
        ))
          key,
    ];
  }

  static bool _sameField(
    bool leftPresent,
    Object? left,
    bool rightPresent,
    Object? right,
  ) {
    if (leftPresent != rightPresent) return false;
    if (!leftPresent) return true;
    return ConflictHashes.sameValue(left, right);
  }
}

// ---------------------------------------------------------------------------
// Canonical ID reconciliation (Doc 05 §9) — pure planner, no writes.
// ---------------------------------------------------------------------------

@immutable
class DuplicateRecord {
  const DuplicateRecord({
    required this.hiveKeyLabel,
    required this.createdAt,
    required this.data,
    this.deviceTag = '',
  });

  final String hiveKeyLabel;
  final String? createdAt;
  final Map<String, Object?> data;

  /// Present for cross-device claims; lower tag wins an exact tie.
  final String deviceTag;
}

@immutable
class DuplicateGroup {
  const DuplicateGroup({
    required this.box,
    required this.canonicalId,
    required this.records,
    this.relatedChildKeys = const <String>{},
  });

  final String box;
  final String canonicalId;
  final List<DuplicateRecord> records;
  final Set<String> relatedChildKeys;
}

@immutable
class DuplicateRemap {
  const DuplicateRemap({
    required this.oldId,
    required this.newId,
    required this.hiveKeyLabel,
    required this.contentHash,
  });

  final String oldId;
  final String newId;
  final String hiveKeyLabel;
  final String contentHash;
}

@immutable
class RelatedCopyTarget {
  const RelatedCopyTarget({required this.parentId, required this.childKey});

  final String parentId;
  final String childKey;
}

@immutable
class DuplicatePlan {
  const DuplicatePlan({
    required this.runId,
    required this.box,
    required this.oldId,
    required this.ownerKey,
    required this.remaps,
    required this.childCopies,
    required this.createdAt,
  });

  final String runId;
  final String box;
  final String oldId;
  final String ownerKey;
  final List<DuplicateRemap> remaps;
  final List<RelatedCopyTarget> childCopies;
  final String createdAt;

  List<String> get stepIds => [
    for (final remap in remaps) 'remap:${remap.hiveKeyLabel}',
    for (final copy in childCopies) 'child:${copy.parentId}:${copy.childKey}',
  ];
}

/// Deterministic owner selection: earliest valid `createdAt`, tie broken by the
/// lowest local Hive key. Unique ids are never regenerated; losers receive a
/// stable content-derived UUID.
abstract final class DuplicateIdentityResolver {
  static DuplicatePlan plan(
    DuplicateGroup group, {
    required String runId,
    required DateTime now,
  }) {
    if (group.records.length < 2) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Duplicate group needs at least two records.',
      );
    }
    final sorted = [...group.records]..sort(_compare);
    final owner = sorted.first;
    final remaps = <DuplicateRemap>[];
    for (final record in sorted.skip(1)) {
      final hash = SyncCanonical.hash(record.data);
      final newId = ConflictHashes.uuid(
        'duplicate|$runId|${group.box}|${group.canonicalId}|'
        '${record.hiveKeyLabel}|$hash',
      );
      remaps.add(
        DuplicateRemap(
          oldId: group.canonicalId,
          newId: newId,
          hiveKeyLabel: record.hiveKeyLabel,
          contentHash: hash,
        ),
      );
    }
    final childKeys = [...group.relatedChildKeys]..sort();
    final parentIds = <String>[
      group.canonicalId,
      ...remaps.map((r) => r.newId),
    ];
    final childCopies = <RelatedCopyTarget>[
      for (final parentId in parentIds)
        for (final key in childKeys)
          RelatedCopyTarget(parentId: parentId, childKey: key),
    ];
    return DuplicatePlan(
      runId: runId,
      box: group.box,
      oldId: group.canonicalId,
      ownerKey: owner.hiveKeyLabel,
      remaps: List<DuplicateRemap>.unmodifiable(remaps),
      childCopies: List<RelatedCopyTarget>.unmodifiable(childCopies),
      createdAt: SyncTime.iso(now.toUtc()),
    );
  }

  static int _compare(DuplicateRecord a, DuplicateRecord b) {
    final left = _date(a.createdAt);
    final right = _date(b.createdAt);
    if (left != null && right != null && left != right) {
      return left.compareTo(right);
    }
    if (a.deviceTag.isNotEmpty &&
        b.deviceTag.isNotEmpty &&
        a.deviceTag != b.deviceTag) {
      return a.deviceTag.compareTo(b.deviceTag);
    }
    return a.hiveKeyLabel.compareTo(b.hiveKeyLabel);
  }

  static DateTime? _date(String? value) {
    if (value == null) return null;
    return DateTime.tryParse(value)?.toUtc();
  }
}

enum ReconcileRunPhase { intent, applied, committed, rolledBack }

@immutable
class ReconcileRun {
  const ReconcileRun({
    required this.plan,
    required this.phase,
    required this.appliedSteps,
  });

  final DuplicatePlan plan;
  final ReconcileRunPhase phase;
  final Set<String> appliedSteps;

  bool get hasUnappliedSteps => appliedSteps.length < plan.stepIds.length;

  /// A partially applied intent must never reach sync.
  bool get safeToSync =>
      phase == ReconcileRunPhase.committed ||
      phase == ReconcileRunPhase.rolledBack ||
      (phase == ReconcileRunPhase.intent && appliedSteps.isEmpty);
}

/// In-memory journal for begin/resume/rollback/commit. A production caller may
/// persist the same typed state; the safety rules stay unchanged.
class DuplicateReconcileLedger {
  final Map<String, ReconcileRun> _runs = <String, ReconcileRun>{};

  ReconcileRun? runOf(String runId) => _runs[runId];

  /// Returns the run to execute, or `null` when this plan was already
  /// committed (a rerun produces zero changes).
  ReconcileRun begin(DuplicatePlan plan) {
    final existing = _runs[plan.runId];
    if (existing != null) {
      if (existing.phase == ReconcileRunPhase.committed ||
          existing.phase == ReconcileRunPhase.rolledBack) {
        return existing;
      }
      return existing;
    }
    final run = ReconcileRun(
      plan: plan,
      phase: ReconcileRunPhase.intent,
      appliedSteps: const <String>{},
    );
    _runs[plan.runId] = run;
    return run;
  }

  ReconcileRun applyStep(String runId, String stepId) {
    final run = _runs[runId];
    if (run == null || run.phase != ReconcileRunPhase.intent) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Reconcile run is not accepting steps.',
      );
    }
    if (!run.plan.stepIds.contains(stepId)) {
      throw const SyncException(
        SyncErrorCodes.planMismatch,
        'Step is not part of the reconcile plan.',
      );
    }
    final updated = ReconcileRun(
      plan: run.plan,
      phase: ReconcileRunPhase.applied,
      appliedSteps: <String>{...run.appliedSteps, stepId},
    );
    _runs[runId] = updated;
    return updated;
  }

  ReconcileRun commit(String runId) {
    final run = _runs[runId];
    if (run == null || run.hasUnappliedSteps) {
      throw const SyncException(
        SyncErrorCodes.partialWrite,
        'Reconcile set is incomplete; commit refused.',
      );
    }
    final committed = ReconcileRun(
      plan: run.plan,
      phase: ReconcileRunPhase.committed,
      appliedSteps: run.appliedSteps,
    );
    _runs[runId] = committed;
    return committed;
  }

  ReconcileRun rollback(String runId) {
    final run = _runs[runId];
    if (run == null) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Reconcile run not found.',
      );
    }
    final rolledBack = ReconcileRun(
      plan: run.plan,
      phase: ReconcileRunPhase.rolledBack,
      appliedSteps: const <String>{},
    );
    _runs[runId] = rolledBack;
    return rolledBack;
  }
}

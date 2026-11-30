/// Phase 11 — deterministic, bounded conflict copies (Doc 05 §7, §6).
///
/// Copies preserve both sides verbatim in memory. Nothing here writes a Hive
/// box, reads a clock or emits logs; the caller injects `now` and persists the
/// returned typed plan.
library;

import 'package:flutter/foundation.dart' show immutable;

import 'package:lifeos/core/sync/conflict/merge_rules.dart';
import 'package:lifeos/core/sync/sync_models.dart';

/// Stable wire reasons. Values match Doc 05 §7.1 plus explicit sidecar guards.
abstract final class ConflictCopyReason {
  static const String sameField = 'same-field';
  static const String deletedElsewhere = 'deleted-elsewhere';
  static const String duplicateId = 'duplicate-id';
  static const String mediaDiverged = 'media-diverged';
  static const String sessionDiverged = 'session-diverged';
  static const String missingBase = 'missing-base';
  static const String staleDevice = 'stale-device';
  static const String schemaMismatch = 'schema-mismatch';
  static const String unsafeMergeRejected = 'unsafe-merge-rejected';
  static const String manualOnly = 'manual-only';
}

abstract final class ConflictCopyLimits {
  static const int maxPerDay = 3;
}

/// A protected copy of conflicting data. [preservedData] is a canonical,
/// allowlisted payload map supplied by the caller; it is never stringified in
/// [toString] or used to build the copy id.
@immutable
class ConflictCopy {
  const ConflictCopy({
    required this.copyId,
    required this.originalId,
    required this.box,
    required this.module,
    required this.reason,
    required this.createdAt,
    required this.safeLabel,
    required this.displayName,
    required this.preservedData,
    this.localHash,
    this.remoteHash,
    this.baseHash,
    this.conflictDevice = '',
    this.conflictPeerDevice = '',
    this.ordinal = 0,
  });

  final String copyId;
  final String originalId;
  final String box;
  final String module;
  final String reason;
  final String createdAt;
  final String safeLabel;
  final String displayName;
  final Map<String, Object?> preservedData;
  final String? localHash;
  final String? remoteHash;
  final String? baseHash;
  final String conflictDevice;
  final String conflictPeerDevice;
  final int ordinal;

  Map<String, Object?> toMap() => <String, Object?>{
    'id': copyId,
    'conflictOf': originalId,
    'box': box,
    'module': module,
    'conflictReason': reason,
    'conflictAt': createdAt,
    'conflictDevice': conflictDevice,
    'conflictPeerDevice': conflictPeerDevice,
    'conflictBaseHash': baseHash,
    'localHash': localHash,
    'remoteHash': remoteHash,
    'displayName': displayName,
    'ordinal': ordinal,
    'preservedData': preservedData,
  };

  @override
  String toString() => 'ConflictCopy($copyId, $box, $reason, ordinal=$ordinal)';
}

enum ConflictCopyDecisionKind { created, suppressedDuplicate, boundedPending }

/// Result of one copy request. A bounded request never discards the conflict:
/// [MergePendingDetach] is signalled by the resolver and the Conflict Center
/// forces an explicit user resolution.
@immutable
class ConflictCopyDecision {
  const ConflictCopyDecision._({
    required this.kind,
    this.copy,
    this.idempotencyKey = '',
  });

  factory ConflictCopyDecision.created(ConflictCopy copy, String key) =>
      ConflictCopyDecision._(
        kind: ConflictCopyDecisionKind.created,
        copy: copy,
        idempotencyKey: key,
      );

  factory ConflictCopyDecision.suppressedDuplicate(
    ConflictCopy copy,
    String key,
  ) => ConflictCopyDecision._(
    kind: ConflictCopyDecisionKind.suppressedDuplicate,
    copy: copy,
    idempotencyKey: key,
  );

  factory ConflictCopyDecision.boundedPending(String key) =>
      ConflictCopyDecision._(
        kind: ConflictCopyDecisionKind.boundedPending,
        idempotencyKey: key,
      );

  final ConflictCopyDecisionKind kind;
  final ConflictCopy? copy;
  final String idempotencyKey;

  bool get requiresDetach => kind == ConflictCopyDecisionKind.boundedPending;
}

/// Pure factory. Repeated identical requests collapse to the same copy; four
/// distinct conflicts for the same `(originalId, reason)` in 24 h are refused.
class ConflictCopyFactory {
  const ConflictCopyFactory({this.maxPerDay = ConflictCopyLimits.maxPerDay});

  final int maxPerDay;

  ConflictCopyDecision plan({
    required String box,
    required String module,
    required String originalId,
    required String reason,
    required Map<String, Object?> preservedLocal,
    required Map<String, Object?> preservedRemote,
    required DateTime now,
    required int priorCopiesToday,
    required Iterable<ConflictCopy> existingCopies,
    String safeLabel = 'Record',
    String? localHash,
    String? remoteHash,
    String? baseHash,
    String conflictDevice = '',
    String conflictPeerDevice = '',
  }) {
    final utc = now.toUtc();
    final day = _day(utc);
    final createdAt = SyncTime.iso(utc);
    final pairHash = SyncCanonical.hash(<Object?>[
      preservedLocal,
      preservedRemote,
    ]);
    final key = SyncCanonical.hash(<Object?>[
      box,
      originalId,
      reason,
      localHash,
      remoteHash,
      pairHash,
      day,
    ]);

    for (final existing in existingCopies) {
      if (existing.originalId == originalId &&
          existing.reason == reason &&
          existing.preservedData.containsKey('__idempotencyKey') &&
          existing.preservedData['__idempotencyKey'] == key) {
        return ConflictCopyDecision.suppressedDuplicate(existing, key);
      }
    }

    if (priorCopiesToday >= maxPerDay) {
      return ConflictCopyDecision.boundedPending(key);
    }

    final ordinal = priorCopiesToday;
    final copyId = ConflictHashes.uuid('conflict-copy|$key|$ordinal');
    final suffix = ordinal == 0 ? '' : ' #${ordinal + 1}';
    final mergedPreserved = <String, Object?>{
      '__idempotencyKey': key,
      'local': preservedLocal,
      'remote': preservedRemote,
      'conflictKey': key,
    };
    final copy = ConflictCopy(
      copyId: copyId,
      originalId: originalId,
      box: box,
      module: module,
      reason: reason,
      createdAt: createdAt,
      safeLabel: safeLabel,
      displayName: '$safeLabel (conflicted copy $day)$suffix',
      preservedData: mergedPreserved,
      localHash: localHash,
      remoteHash: remoteHash,
      baseHash: baseHash,
      conflictDevice: conflictDevice,
      conflictPeerDevice: conflictPeerDevice,
      ordinal: ordinal,
    );
    return ConflictCopyDecision.created(copy, key);
  }

  static String _day(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}

/// In-memory, injectable ledger. A real integration may replace this with a
/// sidecar repository, but the decision logic stays identical.
class ConflictCopyBook {
  ConflictCopyBook({ConflictCopyFactory? factory, DateTime Function()? clock})
    : factory = factory ?? const ConflictCopyFactory(),
      clock = clock ?? DateTime.now;

  final ConflictCopyFactory factory;

  /// Injectable clock used only for ledger window pruning; resolution calls
  /// always pass an explicit `now` so tests stay deterministic.
  final DateTime Function() clock;

  final Map<String, List<ConflictCopy>> _copies =
      <String, List<ConflictCopy>>{};
  final Map<String, String> _pending = <String, String>{};

  String keyFor(String box, String originalId, String reason) =>
      '$box\u0000$originalId\u0000$reason';

  int countToday(String box, String originalId, String reason, DateTime now) {
    final key = keyFor(box, originalId, reason);
    final cutoff = now.toUtc().subtract(const Duration(hours: 24));
    final recent = (_copies[key] ?? const <ConflictCopy>[])
        .where((copy) => DateTime.parse(copy.createdAt).isAfter(cutoff))
        .toList();
    _copies[key] = recent;
    return recent.length;
  }

  bool isPending(String box, String originalId, String reason) =>
      _pending.containsKey(keyFor(box, originalId, reason));

  List<ConflictCopy> copiesFor(String box, String originalId, String reason) =>
      List<ConflictCopy>.unmodifiable(
        _copies[keyFor(box, originalId, reason)] ?? const <ConflictCopy>[],
      );

  ConflictCopyDecision record({
    required String box,
    required String module,
    required String originalId,
    required String reason,
    required Map<String, Object?> preservedLocal,
    required Map<String, Object?> preservedRemote,
    required DateTime now,
    String safeLabel = 'Record',
    String? localHash,
    String? remoteHash,
    String? baseHash,
    String conflictDevice = '',
    String conflictPeerDevice = '',
  }) {
    final key = keyFor(box, originalId, reason);
    final existing = _copies[key] ?? const <ConflictCopy>[];
    final decision = factory.plan(
      box: box,
      module: module,
      originalId: originalId,
      reason: reason,
      preservedLocal: preservedLocal,
      preservedRemote: preservedRemote,
      now: now,
      priorCopiesToday: countToday(box, originalId, reason, now),
      existingCopies: existing,
      safeLabel: safeLabel,
      localHash: localHash,
      remoteHash: remoteHash,
      baseHash: baseHash,
      conflictDevice: conflictDevice,
      conflictPeerDevice: conflictPeerDevice,
    );
    switch (decision.kind) {
      case ConflictCopyDecisionKind.created:
        _copies[key] = [...existing, decision.copy!];
        _pending.remove(key);
      case ConflictCopyDecisionKind.suppressedDuplicate:
        break;
      case ConflictCopyDecisionKind.boundedPending:
        _pending[key] = decision.idempotencyKey;
    }
    return decision;
  }
}

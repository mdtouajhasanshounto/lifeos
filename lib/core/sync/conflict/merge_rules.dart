/// Phase 11 — content-aware merge policies (Doc 05 §4, §5).
///
/// Every rule is pure and deterministic. There is no OR, MAX or LWW shortcut:
/// a reversible change is only applied when a common ancestor proves which
/// side changed, and incompatible concurrent operations return [MergeFailure].
library;

import 'package:flutter/foundation.dart' show immutable;

import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_status.dart';

/// Policy catalog. Only the four auto-merge-safe policies are implemented here;
/// `replaceWhole` and `manualOnly` are explicitly rejected by the resolver
/// unless a caller supplies an injectable, audited override.
enum MergePolicyKind {
  threeWayScalar('three_way_scalar'),
  eventState('event_state'),
  threeWaySet('three_way_set'),
  sessionUnion('session_union'),
  keyUnion('key_union'),
  replaceWhole('replace_whole'),
  manualOnly('manual_only');

  const MergePolicyKind(this.wire);

  final String wire;

  static MergePolicyKind? fromWire(String? value) => switch (value) {
    'three_way_scalar' => MergePolicyKind.threeWayScalar,
    'event_state' => MergePolicyKind.eventState,
    'three_way_set' => MergePolicyKind.threeWaySet,
    'session_union' => MergePolicyKind.sessionUnion,
    'key_union' => MergePolicyKind.keyUnion,
    'replace_whole' => MergePolicyKind.replaceWhole,
    'manual_only' => MergePolicyKind.manualOnly,
    _ => null,
  };

  bool get isAutoMergeable => switch (this) {
    MergePolicyKind.threeWayScalar ||
    MergePolicyKind.eventState ||
    MergePolicyKind.threeWaySet ||
    MergePolicyKind.sessionUnion ||
    MergePolicyKind.keyUnion => true,
    MergePolicyKind.replaceWhole || MergePolicyKind.manualOnly => false,
  };
}

/// Injectable per-field policy configuration. Anything not listed falls back
/// to [defaultKind], which is `manualOnly` by default (default-deny).
@immutable
class ConflictPolicy {
  const ConflictPolicy({
    this.fieldPolicies = const <String, MergePolicyKind>{},
    this.defaultKind = MergePolicyKind.manualOnly,
    this.derivedFromSessions = const <String>{'actualMinutes'},
    this.legacyMinutesField = 'legacyManualMinutes',
    this.readOnlyModules = const <String>{},
    this.allowAuditedReplaceWhole = false,
  });

  final Map<String, MergePolicyKind> fieldPolicies;
  final MergePolicyKind defaultKind;
  final Set<String> derivedFromSessions;
  final String legacyMinutesField;
  final Set<String> readOnlyModules;

  /// Off by default: whole-record LWW is never an implicit conflict strategy.
  final bool allowAuditedReplaceWhole;

  MergePolicyKind kindFor(String field) => fieldPolicies[field] ?? defaultKind;

  bool isReadOnly(String module) => readOnlyModules.contains(module);
}

/// Common result shape for all merge attempts.
sealed class MergeResult {
  const MergeResult();

  bool get ok => this is MergeSuccess;
}

@immutable
class MergeSuccess extends MergeResult {
  const MergeSuccess({
    required this.value,
    this.events = const <MergeEvent>[],
    this.removals = const <MergeEvent>[],
    this.derived = const <String, Object?>{},
  });

  final Object? value;
  final List<MergeEvent> events;
  final List<MergeEvent> removals;
  final Map<String, Object?> derived;

  @override
  bool get ok => true;
}

@immutable
class MergeFailure extends MergeResult {
  const MergeFailure(this.reason, {this.evidence = const <Object?>[]});

  /// Stable wire token (never payload text).
  final String reason;

  /// Typed evidence kept for a conflict copy; callers must not log it.
  final List<Object?> evidence;

  @override
  bool get ok => false;
}

/// One reversible-history event. [id] is deterministic so dedupe/idempotency
/// does not depend on a device clock or random source.
@immutable
class MergeEvent {
  const MergeEvent({
    required this.id,
    required this.field,
    required this.op,
    required this.value,
    required this.at,
    this.deviceTag = '',
  });

  final String id;
  final String field;
  final String op;
  final String value;
  final String at;
  final String deviceTag;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'id': id,
    'field': field,
    'op': op,
    'at': at,
    'deviceTag': deviceTag,
  };
}

/// Boolean event state with an append-only, id-deduped history.
@immutable
class EventState {
  const EventState({
    required this.isCompleted,
    this.completedAt,
    this.events = const <CompletionEvent>[],
  });

  final bool isCompleted;
  final String? completedAt;
  final List<CompletionEvent> events;

  factory EventState.fromMap(Object? raw) {
    if (raw is! Map) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'eventState field must be a map.',
      );
    }
    final events = <CompletionEvent>[];
    final rawEvents = raw['completionEvents'];
    if (rawEvents is List) {
      for (final item in rawEvents) {
        if (item is Map) events.add(CompletionEvent.fromMap(item));
      }
    }
    return EventState(
      isCompleted: raw['isCompleted'] == true,
      completedAt: raw['completedAt'] as String?,
      events: events,
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
    'isCompleted': isCompleted,
    if (completedAt != null) 'completedAt': completedAt,
    if (events.isNotEmpty)
      'completionEvents': [for (final event in events) event.toMap()],
  };

  bool sameContent(EventState other) {
    if (isCompleted != other.isCompleted || completedAt != other.completedAt) {
      return false;
    }
    if (events.length != other.events.length) return false;
    final mine = {for (final event in events) event.id: event};
    for (final event in other.events) {
      final match = mine[event.id];
      if (match == null || !match.sameContent(event)) return false;
    }
    return true;
  }
}

@immutable
class CompletionEvent {
  const CompletionEvent({
    required this.id,
    required this.type,
    required this.at,
    this.deviceTag = '',
  });

  static const String complete = 'complete';
  static const String uncomplete = 'uncomplete';

  factory CompletionEvent.of({
    required String type,
    required String at,
    String deviceTag = '',
    String? id,
  }) => CompletionEvent(
    id: id ?? ConflictHashes.uuid('completion|$type|$at|$deviceTag'),
    type: type,
    at: at,
    deviceTag: deviceTag,
  );

  factory CompletionEvent.fromMap(Map<dynamic, dynamic> raw) => CompletionEvent(
    id: (raw['eventId'] as String?) ?? '',
    type: (raw['type'] as String?) ?? '',
    at: (raw['at'] as String?) ?? '',
    deviceTag: (raw['deviceTag'] as String?) ?? '',
  );

  final String id;
  final String type;
  final String at;
  final String deviceTag;

  bool sameContent(CompletionEvent other) =>
      type == other.type && at == other.at && deviceTag == other.deviceTag;

  Map<String, Object?> toMap() => <String, Object?>{
    'eventId': id,
    'type': type,
    'at': at,
    'deviceTag': deviceTag,
  };
}

/// Stable session identity. `startedAt` is never used as a key.
@immutable
class FocusSession {
  const FocusSession({
    required this.sessionId,
    required this.startedAt,
    required this.minutes,
    this.payload = const <String, Object?>{},
  });

  factory FocusSession.fromMap(Map<dynamic, dynamic> raw) {
    final id = raw['sessionId'] as String?;
    if (id == null || id.isEmpty) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Focus session is missing sessionId.',
      );
    }
    final minutes =
        (raw['minutes'] as num?)?.toInt() ??
        (raw['actualMinutes'] as num?)?.toInt() ??
        0;
    return FocusSession(
      sessionId: id,
      startedAt: (raw['startedAt'] as String?) ?? '',
      minutes: minutes,
      payload: {
        for (final entry in raw.entries)
          if (entry.key != 'sessionId') entry.key.toString(): entry.value,
      },
    );
  }

  final String sessionId;
  final String startedAt;
  final int minutes;
  final Map<String, Object?> payload;

  String get payloadHash =>
      SyncCanonical.hash(<Object?>[sessionId, startedAt, minutes, payload]);

  Map<String, Object?> toMap() => <String, Object?>{
    'sessionId': sessionId,
    'startedAt': startedAt,
    'minutes': minutes,
    ...payload,
  };
}

@immutable
class SessionTombstone {
  const SessionTombstone({required this.sessionId, required this.deletedAt});

  final String sessionId;
  final String deletedAt;
}

/// Deterministic id/hash helpers shared by events, copies and remaps.
abstract final class ConflictHashes {
  /// UUID-v4-shaped, content-derived identifier. Stable across devices and
  /// reruns; no RNG and no clock are consulted.
  static String uuid(String seed) {
    final hex = SyncCanonical.hash(seed).replaceFirst('sha256:', '');
    final chars = hex.substring(0, 32).split('');
    chars[12] = '4';
    const variants = <String>['8', '9', 'a', 'b'];
    chars[16] = variants[chars[16].codeUnitAt(0) % 4];
    final body = chars.join();
    return '${body.substring(0, 8)}-${body.substring(8, 12)}-'
        '${body.substring(12, 16)}-${body.substring(16, 20)}-'
        '${body.substring(20)}';
  }

  static List<String> sorted(Iterable<String> values) {
    final out = values.toList()..sort();
    return List<String>.unmodifiable(out);
  }

  static bool sameValue(Object? a, Object? b) {
    try {
      return SyncCanonical.hash(a) == SyncCanonical.hash(b);
    } catch (_) {
      return false;
    }
  }
}

/// Reversible scalar merge. `false`/`null` are valid changes; equal values
/// converge even when the ancestor is unavailable.
abstract final class ThreeWayScalarRule {
  static MergeResult merge({
    required String field,
    required Object? base,
    required Object? local,
    required Object? remote,
    required bool baseAvailable,
  }) {
    if (ConflictHashes.sameValue(local, remote)) {
      return MergeSuccess(value: local);
    }
    if (!baseAvailable) {
      return const MergeFailure('base_missing');
    }
    if (ConflictHashes.sameValue(local, base)) {
      return MergeSuccess(value: remote);
    }
    if (ConflictHashes.sameValue(remote, base)) {
      return MergeSuccess(value: local);
    }
    return const MergeFailure('same_field_changed_differently');
  }
}

/// Completion **and** uncompletion with id-deduped history.
abstract final class EventStateRule {
  static MergeResult merge({
    required String field,
    required EventState? base,
    required EventState local,
    required EventState remote,
    required bool baseAvailable,
    required String at,
    required String deviceTag,
  }) {
    final historyCheck = _dedupeAndValidate(field, local.events, remote.events);
    if (historyCheck != null) return historyCheck;

    if (!baseAvailable || base == null) {
      return MergeFailure(
        'base_missing',
        evidence: <Object?>[local.toMap(), remote.toMap()],
      );
    }

    final localChanged = !local.sameContent(base);
    final remoteChanged = !remote.sameContent(base);
    if (!localChanged && !remoteChanged) {
      return MergeSuccess(value: base.toMap());
    }
    if (!localChanged) {
      return _result(field, remote, at, deviceTag);
    }
    if (!remoteChanged) {
      return _result(field, local, at, deviceTag);
    }

    if (local.isCompleted != remote.isCompleted) {
      // Uncomplete vs re-complete is a genuine race: no OR, no silent pick.
      return MergeFailure(
        'completion_state_race',
        evidence: <Object?>[local.toMap(), remote.toMap()],
      );
    }

    final merged = EventState(
      isCompleted: local.isCompleted,
      completedAt: _earlier(local.completedAt, remote.completedAt),
      events: _unionEvents(local.events, remote.events),
    );
    return _result(field, merged, at, deviceTag);
  }

  static MergeResult? _dedupeAndValidate(
    String field,
    List<CompletionEvent> local,
    List<CompletionEvent> remote,
  ) {
    final seen = <String, CompletionEvent>{};
    for (final event in [...local, ...remote]) {
      if (event.id.isEmpty) {
        return const MergeFailure('completion_event_missing_id');
      }
      final previous = seen[event.id];
      if (previous != null && !previous.sameContent(event)) {
        return const MergeFailure('completion_event_id_reused');
      }
      seen[event.id] = event;
    }
    return null;
  }

  static MergeSuccess _result(
    String field,
    EventState state,
    String at,
    String deviceTag,
  ) {
    final events = <MergeEvent>[];
    var effective = state;
    if (!state.isCompleted && state.completedAt != null) {
      // Uncompletion always clears completedAt and records why.
      final id = ConflictHashes.uuid(
        'uncomplete|$field|${state.completedAt}|$at',
      );
      final extra = CompletionEvent(
        id: id,
        type: CompletionEvent.uncomplete,
        at: at,
        deviceTag: deviceTag,
      );
      effective = EventState(
        isCompleted: false,
        events: _unionEvents(state.events, <CompletionEvent>[extra]),
      );
      events.add(
        MergeEvent(
          id: id,
          field: field,
          op: CompletionEvent.uncomplete,
          value: '',
          at: at,
          deviceTag: deviceTag,
        ),
      );
    }
    return MergeSuccess(
      value: effective.toMap(),
      events: events,
      derived: <String, Object?>{field: effective.toMap()},
    );
  }

  static List<CompletionEvent> _unionEvents(
    List<CompletionEvent> a,
    List<CompletionEvent> b,
  ) {
    final byId = <String, CompletionEvent>{};
    for (final event in [...a, ...b]) {
      byId.putIfAbsent(event.id, () => event);
    }
    final ids = byId.keys.toList()..sort();
    return [for (final id in ids) byId[id]!];
  }

  static String? _earlier(String? a, String? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.compareTo(b) <= 0 ? a : b;
  }
}

/// Add/remove distinguishable set merge with removal history.
abstract final class ThreeWaySetRule {
  static MergeResult merge({
    required String field,
    required Set<String> base,
    required Set<String> local,
    required Set<String> remote,
    required String at,
    required String deviceTag,
  }) {
    final localAdded = local.difference(base);
    final remoteAdded = remote.difference(base);
    final localRemoved = base.difference(local);
    final remoteRemoved = base.difference(remote);

    final addVsRemove = ConflictHashes.sorted(<String>{
      ...localAdded.intersection(remoteRemoved),
      ...remoteAdded.intersection(localRemoved),
    });
    if (addVsRemove.isNotEmpty) {
      return MergeFailure('set_add_remove_race', evidence: addVsRemove);
    }

    final removedSet = <String>{...localRemoved, ...remoteRemoved};
    final removed = ConflictHashes.sorted(removedSet);
    final result = <String>{...base, ...localAdded, ...remoteAdded}
      ..removeAll(removed);
    final ordered = result.toList()..sort();

    final removals = [
      for (final value in removed)
        MergeEvent(
          id: ConflictHashes.uuid('remove|$field|$value|$at|$deviceTag'),
          field: field,
          op: 'remove',
          value: value,
          at: at,
          deviceTag: deviceTag,
        ),
    ];
    return MergeSuccess(value: ordered, removals: removals);
  }
}

/// Stable-id session union. Derived totals come only from unique sessions.
abstract final class SessionUnionRule {
  static MergeResult merge({
    required String field,
    required List<FocusSession> base,
    required List<FocusSession> local,
    required List<FocusSession> remote,
    required int legacyManualMinutes,
    List<SessionTombstone> tombstones = const <SessionTombstone>[],
  }) {
    final localById = _byId(local);
    final remoteById = _byId(remote);
    final baseById = _byId(base);
    final ids = ConflictHashes.sorted(<String>{
      ...localById.keys,
      ...remoteById.keys,
      ...baseById.keys,
    });

    final merged = <FocusSession>[];
    for (final id in ids) {
      final left = localById[id];
      final right = remoteById[id];
      final ancestor = baseById[id];
      if (left != null && right != null) {
        if (left.payloadHash != right.payloadHash) {
          return MergeFailure(
            'session_diverged',
            evidence: <Object?>[left.toMap(), right.toMap()],
          );
        }
        merged.add(left);
        continue;
      }
      if (left != null && ancestor == null && right == null) {
        merged.add(left);
        continue;
      }
      if (right != null && ancestor == null && left == null) {
        merged.add(right);
        continue;
      }
      if (left != null && ancestor != null && right == null) {
        // Explicit local removal of a session that was in the base.
        continue;
      }
      if (right != null && ancestor != null && left == null) {
        // Explicit remote removal of a session that was in the base.
        continue;
      }
      // Present in base but absent from both sides: already deleted.
    }

    final deletedIds = {
      for (final tombstone in tombstones) tombstone.sessionId,
    };
    final kept = [
      for (final session in merged)
        if (!deletedIds.contains(session.sessionId)) session,
    ];
    final total = kept.fold<int>(
      0,
      (sum, session) => sum + (session.minutes < 0 ? 0 : session.minutes),
    );
    final derivedMinutes = (total + legacyManualMinutes) < 0
        ? 0
        : total + legacyManualMinutes;

    return MergeSuccess(
      value: [for (final session in kept) session.toMap()],
      derived: <String, Object?>{'totalMinutes': derivedMinutes},
    );
  }

  static Map<String, FocusSession> _byId(List<FocusSession> sessions) {
    final out = <String, FocusSession>{};
    for (final session in sessions) {
      if (out.containsKey(session.sessionId)) {
        throw const SyncException(
          SyncErrorCodes.duplicateId,
          'Duplicate focus session id.',
        );
      }
      out[session.sessionId] = session;
    }
    return out;
  }
}

/// Aggregate key-level recursive merge (Doc 05 §4.5).
abstract final class KeyUnionRule {
  static MergeResult merge({
    required String field,
    required Map<String, Object?> base,
    required Map<String, Object?> local,
    required Map<String, Object?> remote,
    required bool baseAvailable,
    required String at,
    required String deviceTag,
  }) {
    final keys = ConflictHashes.sorted(<String>{
      ...base.keys,
      ...local.keys,
      ...remote.keys,
    });
    final out = <String, Object?>{};
    final removals = <MergeEvent>[];

    for (final key in keys) {
      final path = '$field.$key';
      final baseHas = base.containsKey(key);
      final localHas = local.containsKey(key);
      final remoteHas = remote.containsKey(key);
      final l = local[key];
      final r = remote[key];
      final b = base[key];

      if (localHas && remoteHas && ConflictHashes.sameValue(l, r)) {
        if (localHas || remoteHas) out[key] = l;
        continue;
      }
      if (!localHas && !remoteHas) {
        removals.add(
          MergeEvent(
            id: ConflictHashes.uuid('remove|$path|$at|$deviceTag'),
            field: path,
            op: 'remove',
            value: '',
            at: at,
            deviceTag: deviceTag,
          ),
        );
        continue;
      }
      if (localHas && !remoteHas) {
        out[key] = l;
        continue;
      }
      if (!localHas && remoteHas) {
        out[key] = r;
        continue;
      }
      if (!baseAvailable) {
        return const MergeFailure('base_missing');
      }
      if (localHas && baseHas && remoteHas && ConflictHashes.sameValue(l, b)) {
        out[key] = r;
        continue;
      }
      if (remoteHas && baseHas && localHas && ConflictHashes.sameValue(r, b)) {
        out[key] = l;
        continue;
      }
      if (l is Map && r is Map) {
        final nested = merge(
          field: path,
          base: b is Map
              ? {for (final e in b.entries) e.key.toString(): e.value}
              : const <String, Object?>{},
          local: {for (final e in l.entries) e.key.toString(): e.value},
          remote: {for (final e in r.entries) e.key.toString(): e.value},
          baseAvailable: baseHas,
          at: at,
          deviceTag: deviceTag,
        );
        if (nested is MergeFailure) return nested;
        out[key] = (nested as MergeSuccess).value;
        continue;
      }
      if (l is List && r is List) {
        final left = l.whereType<String>().toSet();
        final right = r.whereType<String>().toSet();
        final ancestor = (b is List)
            ? b.whereType<String>().toSet()
            : const <String>{};
        if (left.length != l.length ||
            right.length != r.length ||
            ancestor.length != (b is List ? b.length : 0)) {
          return MergeFailure(
            'unsupported_set_value',
            evidence: <Object?>[path],
          );
        }
        final setResult = ThreeWaySetRule.merge(
          field: path,
          base: ancestor,
          local: left,
          remote: right,
          at: at,
          deviceTag: deviceTag,
        );
        if (setResult is MergeFailure) return setResult;
        out[key] = (setResult as MergeSuccess).value;
        continue;
      }
      return MergeFailure(
        'same_key_changed_differently',
        evidence: <Object?>[path],
      );
    }
    return MergeSuccess(value: out, removals: removals);
  }
}

/// Reads a string set from an injectable payload without guessing types.
abstract final class MergeValueReader {
  static Set<String> stringSet(Object? value) {
    if (value is Set<String>) return value;
    if (value is List) {
      final out = <String>{};
      for (final item in value) {
        if (item is! String) {
          throw const SyncException(
            SyncErrorCodes.invalidState,
            'Set field must contain only strings.',
          );
        }
        out.add(item);
      }
      return out;
    }
    throw const SyncException(
      SyncErrorCodes.invalidState,
      'Set field must be a string list.',
    );
  }

  static List<FocusSession> sessions(Object? value) {
    if (value is! List) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Session field must be a list.',
      );
    }
    return [for (final item in value) FocusSession.fromMap(item as Map)];
  }

  static List<SessionTombstone> tombstones(Object? value) {
    if (value is! List) return const <SessionTombstone>[];
    return [
      for (final item in value)
        if (item is Map)
          SessionTombstone(
            sessionId: (item['sessionId'] as String?) ?? '',
            deletedAt: (item['deletedAt'] as String?) ?? '',
          ),
    ].where((item) => item.sessionId.isNotEmpty).toList();
  }

  static Map<String, Object?> stringMap(Object? value) {
    if (value is! Map) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Aggregate field must be a map.',
      );
    }
    return {for (final e in value.entries) e.key.toString(): e.value};
  }
}

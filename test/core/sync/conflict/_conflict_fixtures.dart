import 'package:lifeos/core/sync/conflict/causal_order.dart';
import 'package:lifeos/core/sync/conflict/conflict_resolver.dart';
import 'package:lifeos/core/sync/conflict/merge_rules.dart';
import 'package:lifeos/core/sync/sync_models.dart';

final DateTime fixtureNow = DateTime.utc(2026, 11, 30, 9, 40);

const ConflictPolicy permissivePolicy = ConflictPolicy(
  fieldPolicies: <String, MergePolicyKind>{
    'title': MergePolicyKind.threeWayScalar,
    'rating': MergePolicyKind.threeWayScalar,
    'favorite': MergePolicyKind.threeWayScalar,
    'archived': MergePolicyKind.threeWayScalar,
    'tags': MergePolicyKind.threeWaySet,
    'completedDates': MergePolicyKind.threeWaySet,
    'isCompleted': MergePolicyKind.eventState,
    'sessions': MergePolicyKind.sessionUnion,
    'legacyManualMinutes': MergePolicyKind.threeWayScalar,
    'settings': MergePolicyKind.keyUnion,
    'content': MergePolicyKind.manualOnly,
  },
);

Map<String, String> hashesFor(Map<String, Object?> data) => <String, String>{
  for (final entry in data.entries) entry.key: SyncCanonical.hash(entry.value),
};

RevisionSnapshot revision({
  String recordId = 'rec-1',
  String hash = 'h-local',
  String? baseHash = 'h-base',
  String? parentHash,
  Map<String, int> versionVector = const <String, int>{'A': 1},
  Map<String, String> baseFieldHashes = const <String, String>{},
  bool deleted = false,
  String deviceTag = 'A',
  String deviceState = 'active',
  int schemaVersion = 1,
  int rev = 2,
}) => RevisionSnapshot(
  recordId: recordId,
  hash: hash,
  baseHash: baseHash,
  parentHash: parentHash,
  versionVector: versionVector,
  baseFieldHashes: baseFieldHashes,
  deleted: deleted,
  deviceTag: deviceTag,
  deviceState: deviceState,
  schemaVersion: schemaVersion,
  rev: rev,
);

ConflictParty party({
  required RevisionSnapshot snapshot,
  Map<String, Object?> data = const <String, Object?>{},
  List<MediaSlot> media = const <MediaSlot>[],
  String? updatedAt,
}) => ConflictParty(
  revision: snapshot,
  data: data,
  media: media,
  updatedAt: updatedAt,
);

ConflictCandidate candidate({
  String box = 'notes',
  String module = 'notes',
  String canonicalId = 'rec-1',
  required ConflictParty local,
  required ConflictParty remote,
  ConflictPolicy policy = permissivePolicy,
  Map<String, Object?> baseData = const <String, Object?>{},
  bool hasBaseSnapshot = false,
  DateTime? now,
  List<SessionTombstone> localTombstones = const <SessionTombstone>[],
  List<SessionTombstone> remoteTombstones = const <SessionTombstone>[],
  String safeLabel = 'Note',
}) => ConflictCandidate(
  box: box,
  module: module,
  canonicalId: canonicalId,
  local: local,
  remote: remote,
  policy: policy,
  baseData: baseData,
  hasBaseSnapshot: hasBaseSnapshot,
  now: now ?? fixtureNow,
  localTombstones: localTombstones,
  remoteTombstones: remoteTombstones,
  safeLabel: safeLabel,
);

ConflictCandidate fieldCandidate({
  required String field,
  required Object? baseValue,
  required Object? localValue,
  required Object? remoteValue,
  MergePolicyKind kind = MergePolicyKind.threeWayScalar,
  bool hasBaseSnapshot = true,
}) {
  final base = <String, Object?>{field: baseValue};
  final localData = <String, Object?>{field: localValue};
  final remoteData = <String, Object?>{field: remoteValue};
  // Sidecar baseFieldHashes always describe the common ancestor, not the
  // current value on either side.
  final baseHashes = hashesFor(base);
  return candidate(
    local: party(
      snapshot: revision(
        hash: 'h-local',
        baseHash: 'h-base',
        versionVector: const <String, int>{'A': 2},
        baseFieldHashes: baseHashes,
      ),
      data: localData,
    ),
    remote: party(
      snapshot: revision(
        hash: 'h-remote',
        baseHash: 'h-base',
        versionVector: const <String, int>{'B': 2},
        deviceTag: 'B',
        baseFieldHashes: baseHashes,
      ),
      data: remoteData,
    ),
    hasBaseSnapshot: hasBaseSnapshot,
    baseData: base,
    policy: ConflictPolicy(
      fieldPolicies: <String, MergePolicyKind>{field: kind},
    ),
  );
}

FocusSession session(String id, int minutes, {String startedAt = 't0'}) =>
    FocusSession(
      sessionId: id,
      startedAt: startedAt,
      minutes: minutes,
      payload: <String, Object?>{'startedAt': startedAt},
    );

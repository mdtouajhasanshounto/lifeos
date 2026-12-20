/// Phase 5 — box → module registry and the shared serialization contract.
///
/// Every exportable box declares:
/// - the logical module it belongs to (Doc 03 §5);
/// - the id strategy (`embedded` / `inherited` from the Hive key / `synthetic`);
/// - a **default-deny allowlist** of top-level data fields;
/// - known field exclusions with a stable reason code (redaction evidence).
///
/// Encoders are pure: they read the raw value they are given and never touch a
/// Hive box. The serializer is the only component that reads boxes, and it
/// only calls `keys` / `get`.
library;

import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/serialization/modules/collections.dart';
import 'package:lifeos/core/sync/serialization/modules/deen.dart';
import 'package:lifeos/core/sync/serialization/modules/habits.dart';
import 'package:lifeos/core/sync/serialization/modules/history.dart';
import 'package:lifeos/core/sync/serialization/modules/inbox.dart';
import 'package:lifeos/core/sync/serialization/modules/life_tools.dart';
import 'package:lifeos/core/sync/serialization/modules/money.dart';
import 'package:lifeos/core/sync/serialization/modules/notes.dart';
import 'package:lifeos/core/sync/serialization/modules/settings.dart';
import 'package:lifeos/core/sync/serialization/modules/tasks.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_status.dart';

enum IdStrategy {
  /// The record carries its own stable `id`.
  embedded,

  /// The Hive key *is* the identity (child boxes keyed by parent id).
  keyInherited,

  /// The box is an aggregate; identity is `<box>:<key>`.
  synthetic,
}

/// One removed field, surfaced as redaction evidence in the report.
class FieldExclusion {
  const FieldExclusion(this.path, this.reason);

  final String path;
  final String reason;

  PrivacyExclusion toPrivacyExclusion() => PrivacyExclusion(path, reason);
}

sealed class RecordOutcome {
  const RecordOutcome();
}

/// A record ready for envelope construction.
class RecordDraft extends RecordOutcome {
  const RecordDraft({
    required this.data,
    this.updatedAt,
    this.links = const {},
    this.idOverride,
    this.excluded = const [],
  });

  final Map<String, Object?> data;
  final String? updatedAt;
  final Map<String, Object?> links;
  final String? idOverride;
  final List<FieldExclusion> excluded;
}

/// A record intentionally not exported (never an error).
class RecordExcluded extends RecordOutcome {
  const RecordExcluded(this.reason, {this.detail});

  final String reason;
  final String? detail;
}

/// A record that *cannot* be exported safely. Forces `snapshot.ok == false`.
class RecordBlocked extends RecordOutcome {
  const RecordBlocked(this.code, this.detail);

  final String code;
  final String detail;
}

typedef RecordEncoder = RecordOutcome Function(Object key, Object raw);

class BoxSpec {
  const BoxSpec({
    required this.box,
    required this.module,
    required this.schemaVersion,
    required this.privacyPolicyId,
    required this.idStrategy,
    required this.allowlist,
    required this.encoder,
    this.excludedFields = const {},
    this.deferredReason,
  });

  final String box;
  final String module;
  final int schemaVersion;

  /// Pinned privacy policy id (`notes.v1`) — Phase 6 writes it to the manifest.
  final String privacyPolicyId;
  final IdStrategy idStrategy;

  /// Top-level data fields the serializer may emit.
  final Set<String> allowlist;

  /// Known source fields that are deliberately dropped (evidence only).
  final Map<String, String> excludedFields;

  /// When set, the box belongs to a module but is not exported yet.
  final String? deferredReason;

  final RecordEncoder encoder;

  bool get isExportable => deferredReason == null;
}

abstract final class ModuleRegistry {
  static final List<BoxSpec> specs = List<BoxSpec>.unmodifiable(<BoxSpec>[
    ...moneySpecs,
    ...taskSpecs,
    ...noteSpecs,
    ...habitSpecs,
    ...inboxSpecs,
    ...deenSpecs,
    ...collectionSpecs,
    ...settingsSpecs,
    ...historySpecs,
    ...lifeToolsSpecs,
  ]);

  static final Map<String, BoxSpec> _byBox = <String, BoxSpec>{
    for (final spec in specs) spec.box: spec,
  };

  static BoxSpec? specOf(String box) => _byBox[box];

  static Iterable<BoxSpec> get exportableSpecs =>
      specs.where((spec) => spec.isExportable);

  static Iterable<String> get exportableBoxes =>
      exportableSpecs.map((spec) => spec.box);

  static BoxSpec? deferredSpecOf(String box) {
    final spec = _byBox[box];
    return spec != null && !spec.isExportable ? spec : null;
  }

  static Iterable<BoxSpec> get deferredSpecs =>
      specs.where((spec) => !spec.isExportable);

  /// True when the registry knows this box (exported or explicitly deferred).
  static bool isRegistered(String box) => _byBox.containsKey(box);

  /// Boxes that Phase 3 considered syncable but Phase 5 must never export.
  static Iterable<String> get unregisteredSyncableBoxes => SyncModules
      .syncableBoxes
      .where((box) => !_byBox.containsKey(box))
      .where((box) => !PrivacyPolicy.isExcludedBox(box));
}

/// Result of projecting a raw map through an allowlist.
class Projection {
  Projection(this.data, this.excluded, this.unknownFields, this.droppedNulls);

  final Map<String, Object?> data;
  final List<FieldExclusion> excluded;
  final List<String> unknownFields;
  final List<String> droppedNulls;
}

/// Default-deny projection: only allowlisted keys survive; forbidden keys and
/// unknown keys are recorded (never silently guessed).
Projection projectMap(
  Map<dynamic, dynamic> source, {
  required Set<String> allowlist,
  Map<String, String> excludedReasons = const {},
  bool dropNulls = true,
}) {
  final data = <String, Object?>{};
  final excluded = <FieldExclusion>[];
  final unknown = <String>[];
  final droppedNulls = <String>[];
  for (final entry in source.entries) {
    final key = entry.key.toString();
    if (allowlist.contains(key)) {
      final value = entry.value;
      if (value == null && dropNulls) {
        droppedNulls.add(key);
        continue;
      }
      data[key] = pruneNested(value);
      continue;
    }
    final reason = excludedReasons[key];
    if (reason != null) {
      excluded.add(FieldExclusion(key, reason));
    } else if (PrivacyPolicy.isForbiddenKey(key)) {
      // A new sensitive field: also deny by policy, with explicit evidence.
      excluded.add(FieldExclusion(key, 'forbidden_field_excluded'));
    } else {
      unknown.add(key);
    }
  }
  return Projection(data, excluded, unknown, droppedNulls);
}

/// Removes null map entries recursively and stringifies map keys.
///
/// Forbidden keys are **not** removed here: the final guard must see them and
/// abort the snapshot (fail-closed, Doc 03 §5.2).
Object? pruneNested(Object? value) {
  if (value is Map) {
    final out = <String, Object?>{};
    for (final entry in value.entries) {
      final nested = entry.value;
      if (nested == null) continue;
      out[entry.key.toString()] = pruneNested(nested);
    }
    return out;
  }
  if (value is List) {
    return <Object?>[
      for (final item in value)
        if (item != null) pruneNested(item) else null,
    ];
  }
  return value;
}

/// Extracts a deterministic UTC timestamp from a raw record, if present.
String? updatedAtOf(Object raw) {
  Object? value;
  if (raw is Map) {
    value = raw['updatedAt'] ?? raw['at'] ?? raw['ts'] ?? raw['deletedAt'];
  } else {
    try {
      final dynamic model = raw;
      value = model.updatedAt;
    } catch (_) {
      value = null;
    }
  }
  if (value is DateTime) return SyncTime.iso(value);
  if (value is int) {
    if (value < 100000000000) return null;
    return SyncTime.iso(
      DateTime.fromMillisecondsSinceEpoch(value, isUtc: true),
    );
  }
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    return parsed == null ? null : SyncTime.iso(parsed);
  }
  return null;
}

/// Encodes a map-shaped record through an allowlist.
RecordOutcome encodeMapRecord(
  Object key,
  Object raw, {
  required Set<String> allowlist,
  Map<String, String> excludedReasons = const {},
}) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'Expected a map-shaped Hive value.',
    );
  }
  final projection = projectMap(
    raw,
    allowlist: allowlist,
    excludedReasons: excludedReasons,
  );
  return RecordDraft(
    data: projection.data,
    updatedAt: updatedAtOf(raw),
    excluded: projection.excluded,
  );
}

/// Encodes an aggregate box where each Hive key is a field of the module.
///
/// Records are `{key, value}` so per-field conflicts stay mergeable.
RecordOutcome encodeKeyValueRecord(
  Object key,
  Object raw, {
  required Set<String> allowedKeys,
  Set<String> allowedPrefixes = const {},
  Map<String, String> excludedReasons = const {},
}) {
  final name = key.toString();
  final reason = excludedReasons[name];
  if (reason != null) return RecordExcluded(reason, detail: name);
  if (!allowedKeys.contains(name) &&
      !allowedPrefixes.any((prefix) => name.startsWith(prefix))) {
    return RecordExcluded(PrivacyPolicy.reasonUnknownField, detail: name);
  }
  return RecordDraft(
    data: <String, Object?>{'key': name, 'value': pruneNested(raw)},
    updatedAt: updatedAtOf(raw),
    idOverride: null,
  );
}

/// Typed-model access that never assumes the runtime type: box values can be
/// maps after a future import, so both shapes are accepted.
T? asModel<T>(Object raw) {
  try {
    return raw as T;
  } catch (_) {
    return null;
  }
}

Map<dynamic, dynamic>? asMapValue(Object raw) => raw is Map ? raw : null;

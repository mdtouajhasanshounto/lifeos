/// Phase 5 — read-only Hive → envelope → canonical JSON serializer.
///
/// Guarantees:
/// - boxes are only read (`keys`, `get`) — never written, deleted or opened;
/// - records are emitted in a deterministic order and sharded deterministically;
/// - a record that cannot be serialized safely blocks the snapshot
///   (`ok == false`) instead of being silently dropped;
/// - the privacy guard runs on every payload and aborts on forbidden fields.
library;

import '../hive_box_access.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/serialization/canonical_json.dart';
import 'package:lifeos/core/sync/serialization/record_envelope.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/services/hash.dart';

/// Deterministic placeholder when a box stores no timestamp at all.
const String kNoTimestamp = '1970-01-01T00:00:00.000Z';

const int kRecordHardCapBytes = 1024 * 1024;
const int kRecordSoftCapBytes = 256 * 1024;
const int kRecordsPerShard = 300;
const int kMaxShards = 64;

/// Codes that make a snapshot un-uploadable.
const Set<String> kBlockingIssueCodes = {
  SyncErrorCodes.privacyViolation,
  SyncErrorCodes.unsupportedSchema,
  SyncErrorCodes.unsupportedBox,
  SyncErrorCodes.recordTooLarge,
  SyncErrorCodes.duplicateId,
  SyncErrorCodes.missingId,
  SyncErrorCodes.unsupportedValue,
  SyncErrorCodes.corruptRecord,
  SyncErrorCodes.payloadTooLarge,
};

class SerializationIssue {
  const SerializationIssue({
    required this.code,
    required this.box,
    this.module,
    this.localKey,
    this.path,
    required this.detail,
  });

  final String code;
  final String box;
  final String? module;
  final String? localKey;
  final String? path;
  final String detail;

  bool get isBlocking => kBlockingIssueCodes.contains(code);

  Map<String, Object?> toMap() => <String, Object?>{
    'code': code,
    'box': box,
    if (module != null) 'module': module,
    if (localKey != null) 'localKey': localKey,
    if (path != null) 'path': path,
    'blocking': isBlocking,
    'detail': detail,
  };
}

class SerializedRecord {
  const SerializedRecord({
    required this.box,
    required this.localKeyTag,
    required this.envelope,
    required this.exclusions,
    required this.bytes,
    required this.large,
  });

  final String box;
  final String localKeyTag;
  final RecordEnvelope envelope;
  final List<PrivacyExclusion> exclusions;
  final int bytes;
  final bool large;

  Map<String, Object?> toMap() => <String, Object?>{
    'localKey': localKeyTag,
    'exclusions': [for (final item in exclusions) item.toMap()],
    'large': large,
    'bytes': bytes,
    'envelope': envelope.toMap(),
  };
}

class ShardSnapshot {
  const ShardSnapshot({required this.index, required this.records});

  final int index;
  final List<SerializedRecord> records;

  Map<String, Object?> toMap() => <String, Object?>{
    'index': index,
    'records': [for (final record in records) record.toMap()],
  };
}

class ModuleSnapshot {
  const ModuleSnapshot({
    required this.module,
    required this.schemaVersion,
    required this.privacyPolicyId,
    required this.shards,
  });

  final String module;
  final int schemaVersion;
  final String privacyPolicyId;
  final List<ShardSnapshot> shards;

  int get recordCount =>
      shards.fold(0, (sum, shard) => sum + shard.records.length);

  Map<String, Object?> toMap() => <String, Object?>{
    'module': module,
    'schemaVersion': schemaVersion,
    'privacyPolicyId': privacyPolicyId,
    'recordCount': recordCount,
    'shardCount': shards.length,
    'shards': [for (final shard in shards) shard.toMap()],
  };
}

class BackupSnapshot {
  const BackupSnapshot({
    required this.createdAt,
    required this.deviceTag,
    required this.modules,
    required this.issues,
    required this.skippedBoxes,
    required this.deferredBoxes,
  });

  final String createdAt;
  final String deviceTag;
  final Map<String, ModuleSnapshot> modules;
  final List<SerializationIssue> issues;
  final List<String> skippedBoxes;
  final List<String> deferredBoxes;

  /// Fail-closed: any blocking issue makes the snapshot un-uploadable.
  bool get ok => !issues.any((issue) => issue.isBlocking);

  List<SerializationIssue> get blockingIssues =>
      issues.where((issue) => issue.isBlocking).toList(growable: false);

  int get recordCount =>
      modules.values.fold(0, (sum, module) => sum + module.recordCount);

  Map<String, Object?> toMap() => <String, Object?>{
    'schema': EnvelopeVersion.current,
    'createdAt': createdAt,
    'deviceTag': deviceTag,
    'privacyPolicyVersion': PrivacyPolicy.version,
    'ok': ok,
    'recordCount': recordCount,
    'modules': <String, Object?>{
      for (final name in (modules.keys.toList()..sort()))
        name: modules[name]!.toMap(),
    },
    'issues': [for (final issue in issues) issue.toMap()],
    'skippedBoxes': skippedBoxes,
    'deferredBoxes': deferredBoxes,
  };

  String toCanonicalJson() => CanonicalJson.encode(toMap());
}

class _Candidate {
  _Candidate({
    required this.keyTag,
    required this.id,
    required this.idSource,
    required this.draft,
    required this.exclusions,
  });

  final String keyTag;
  final String id;
  final String idSource;
  final RecordDraft draft;
  final List<PrivacyExclusion> exclusions;
}

class BackupSerializer {
  BackupSerializer({required this.deviceTag});

  final String deviceTag;

  /// Serializes every registered, exportable box that is currently open.
  ///
  /// [boxes] restricts the scan (useful for tests and future per-module
  /// backups). Unknown/deferred boxes are reported, never silently exported.
  BackupSnapshot serialize({Iterable<String>? boxes, DateTime? now}) {
    final requested = boxes?.toSet();
    final issues = <SerializationIssue>[];
    final skipped = <String>[];
    final deferred = <String>[];
    final recordsByModule = <String, List<SerializedRecord>>{};
    final moduleMeta = <String, BoxSpec>{};

    if (requested != null) {
      for (final box in requested) {
        if (PrivacyPolicy.isExcludedBox(box)) {
          issues.add(
            SerializationIssue(
              code: SyncErrorCodes.excludedRecord,
              box: box,
              detail: 'box is hard-excluded by privacy policy',
            ),
          );
        } else if (ModuleRegistry.deferredSpecOf(box) != null) {
          deferred.add(box);
        } else if (ModuleRegistry.specOf(box) == null) {
          issues.add(
            SerializationIssue(
              code: SyncErrorCodes.unsupportedBox,
              box: box,
              detail: 'box is not registered for Phase 5 export',
            ),
          );
        }
      }
    }

    for (final spec in ModuleRegistry.deferredSpecs) {
      if (requested == null || requested.contains(spec.box)) {
        deferred.add(spec.box);
      }
    }

    for (final spec in ModuleRegistry.exportableSpecs) {
      if (requested != null && !requested.contains(spec.box)) continue;
      if (!Hive.isBoxOpen(spec.box)) {
        skipped.add(spec.box);
        continue;
      }
      final box = hiveUserBox(spec.box);
      final boxRecords = _serializeBox(spec, box, issues);
      if (boxRecords.isEmpty) continue;
      moduleMeta[spec.module] = spec;
      recordsByModule.putIfAbsent(spec.module, () => []).addAll(boxRecords);
    }

    final modules = <String, ModuleSnapshot>{};
    for (final entry in recordsByModule.entries) {
      final module = entry.key;
      final records = entry.value
        ..sort((a, b) {
          final byId = a.envelope.id.compareTo(b.envelope.id);
          if (byId != 0) return byId;
          final byBox = a.box.compareTo(b.box);
          if (byBox != 0) return byBox;
          return a.localKeyTag.compareTo(b.localKeyTag);
        });
      final spec = moduleMeta[module]!;
      final shardCount = _shardCountFor(records.length);
      final buckets = <int, List<SerializedRecord>>{
        for (var i = 0; i < shardCount; i++) i: <SerializedRecord>[],
      };
      for (final record in records) {
        buckets[_shardIndex(module, record.envelope.id, shardCount)]!.add(
          record,
        );
      }
      modules[module] = ModuleSnapshot(
        module: module,
        schemaVersion: spec.schemaVersion,
        privacyPolicyId: spec.privacyPolicyId,
        shards: <ShardSnapshot>[
          for (var i = 0; i < shardCount; i++)
            ShardSnapshot(index: i, records: List.unmodifiable(buckets[i]!)),
        ],
      );
    }

    skipped.sort();
    final deferredBoxes = deferred.toSet().toList()..sort();
    return BackupSnapshot(
      createdAt: SyncTime.iso(now ?? DateTime.now()),
      deviceTag: deviceTag,
      modules: modules,
      issues: issues,
      skippedBoxes: skipped,
      deferredBoxes: deferredBoxes,
    );
  }

  List<SerializedRecord> _serializeBox(
    BoxSpec spec,
    Box<dynamic> box,
    List<SerializationIssue> issues,
  ) {
    final keys = box.keys.toList(growable: false)
      ..sort((a, b) => SyncLocalKey.tag(a).compareTo(SyncLocalKey.tag(b)));
    final candidates = <_Candidate>[];
    for (final key in keys) {
      Object? raw;
      try {
        raw = box.get(key);
      } catch (error) {
        issues.add(
          SerializationIssue(
            code: SyncErrorCodes.corruptRecord,
            box: spec.box,
            module: spec.module,
            localKey: SyncLocalKey.tag(key),
            detail: 'box.get failed (${error.runtimeType})',
          ),
        );
        continue;
      }
      if (raw == null) continue;

      RecordOutcome outcome;
      try {
        outcome = spec.encoder(key, raw);
      } on SyncException catch (error) {
        issues.add(
          SerializationIssue(
            code: error.code,
            box: spec.box,
            module: spec.module,
            localKey: SyncLocalKey.tag(key),
            detail: error.message,
          ),
        );
        continue;
      } catch (error) {
        issues.add(
          SerializationIssue(
            code: SyncErrorCodes.unsupportedValue,
            box: spec.box,
            module: spec.module,
            localKey: SyncLocalKey.tag(key),
            detail: 'encoder failed (${error.runtimeType})',
          ),
        );
        continue;
      }

      switch (outcome) {
        case RecordExcluded(:final reason, :final detail):
          issues.add(
            SerializationIssue(
              code: SyncErrorCodes.excludedRecord,
              box: spec.box,
              module: spec.module,
              localKey: SyncLocalKey.tag(key),
              detail: detail == null ? reason : '$reason ($detail)',
            ),
          );
        case RecordBlocked(:final code, :final detail):
          issues.add(
            SerializationIssue(
              code: code,
              box: spec.box,
              module: spec.module,
              localKey: SyncLocalKey.tag(key),
              detail: detail,
            ),
          );
        case final RecordDraft draft:
          final id = _deriveId(spec, key, raw, draft);
          if (id == null) {
            issues.add(
              SerializationIssue(
                code: SyncErrorCodes.missingId,
                box: spec.box,
                module: spec.module,
                localKey: SyncLocalKey.tag(key),
                detail: 'record has no usable canonical id',
              ),
            );
            continue;
          }
          final exclusions = <PrivacyExclusion>[
            for (final item in draft.excluded) item.toPrivacyExclusion(),
          ];
          _collectSpecExclusions(spec, raw, exclusions);
          candidates.add(
            _Candidate(
              keyTag: SyncLocalKey.tag(key),
              id: id,
              idSource: _idSourceFor(spec, id),
              draft: draft,
              exclusions: _dedupeExclusions(exclusions),
            ),
          );
      }
    }

    final grouped = <String, List<_Candidate>>{};
    for (final candidate in candidates) {
      grouped.putIfAbsent(candidate.id, () => []).add(candidate);
    }

    final records = <SerializedRecord>[];
    for (final entry in grouped.entries) {
      if (entry.value.length > 1) {
        for (final duplicate in entry.value) {
          issues.add(
            SerializationIssue(
              code: SyncErrorCodes.duplicateId,
              box: spec.box,
              module: spec.module,
              localKey: duplicate.keyTag,
              detail: 'duplicate canonical id "${entry.key}"',
            ),
          );
        }
        continue;
      }
      final candidate = entry.value.single;
      final record = _buildRecord(spec, candidate, issues);
      if (record != null) records.add(record);
    }
    return records;
  }

  SerializedRecord? _buildRecord(
    BoxSpec spec,
    _Candidate candidate,
    List<SerializationIssue> issues,
  ) {
    try {
      PrivacyPolicy.assertClean(spec.box, candidate.draft.data);
      final envelope = RecordEnvelope.build(
        box: spec.box,
        id: candidate.id,
        idSource: candidate.idSource,
        updatedAt: candidate.draft.updatedAt ?? kNoTimestamp,
        schemaVersion: spec.schemaVersion,
        data: candidate.draft.data,
        deviceTag: deviceTag,
        links: candidate.draft.links,
      );
      final dataBytes = CanonicalJson.byteLength(
        envelope.data,
        maxBytes: kRecordHardCapBytes,
      );
      if (dataBytes > kRecordHardCapBytes) {
        issues.add(
          SerializationIssue(
            code: SyncErrorCodes.recordTooLarge,
            box: spec.box,
            module: spec.module,
            localKey: candidate.keyTag,
            detail: 'record payload is $dataBytes bytes',
          ),
        );
        return null;
      }
      final bytes = CanonicalJson.byteLength(envelope.toMap());
      final large = dataBytes > kRecordSoftCapBytes;
      if (large) {
        issues.add(
          SerializationIssue(
            code: SyncErrorCodes.largeRecord,
            box: spec.box,
            module: spec.module,
            localKey: candidate.keyTag,
            detail: 'record exceeds soft cap ($dataBytes bytes)',
          ),
        );
      }
      return SerializedRecord(
        box: spec.box,
        localKeyTag: candidate.keyTag,
        envelope: envelope,
        exclusions: candidate.exclusions,
        bytes: bytes,
        large: large,
      );
    } on SyncException catch (error) {
      issues.add(
        SerializationIssue(
          code: error is PayloadTooLargeException
              ? SyncErrorCodes.recordTooLarge
              : error.code,
          box: spec.box,
          module: spec.module,
          localKey: candidate.keyTag,
          path: error.details?['path']?.toString(),
          detail: error.message,
        ),
      );
      return null;
    } catch (error) {
      issues.add(
        SerializationIssue(
          code: SyncErrorCodes.unsupportedValue,
          box: spec.box,
          module: spec.module,
          localKey: candidate.keyTag,
          detail: 'envelope build failed (${error.runtimeType})',
        ),
      );
      return null;
    }
  }

  static String? _deriveId(
    BoxSpec spec,
    Object key,
    Object raw,
    RecordDraft draft,
  ) {
    final override = draft.idOverride;
    if (override != null && override.isNotEmpty) return override;
    switch (spec.idStrategy) {
      case IdStrategy.embedded:
        final embedded = SyncRecordIdentity.idOf(raw);
        if (embedded != null) return embedded;
        final fromData = draft.data['id'];
        if (fromData is String && fromData.trim().isNotEmpty) return fromData;
        return null;
      case IdStrategy.keyInherited:
        final id = key.toString();
        return id.isEmpty ? null : id;
      case IdStrategy.synthetic:
        return '${spec.box}:$key';
    }
  }

  static String _idSourceFor(BoxSpec spec, String id) {
    switch (spec.idStrategy) {
      case IdStrategy.synthetic:
        return IdSources.synthetic;
      case IdStrategy.keyInherited:
        return IdSources.inherited;
      case IdStrategy.embedded:
        return SyncRecordIdentity.looksLikeMillis(id)
            ? IdSources.legacyMillis
            : IdSources.embedded;
    }
  }

  static void _collectSpecExclusions(
    BoxSpec spec,
    Object raw,
    List<PrivacyExclusion> target,
  ) {
    if (raw is! Map) return;
    for (final entry in spec.excludedFields.entries) {
      if (raw.containsKey(entry.key)) {
        target.add(PrivacyExclusion(entry.key, entry.value));
      }
    }
  }

  static List<PrivacyExclusion> _dedupeExclusions(
    List<PrivacyExclusion> input,
  ) {
    final seen = <String>{};
    final out = <PrivacyExclusion>[];
    for (final item in input) {
      if (seen.add('${item.path}|${item.reason}')) out.add(item);
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return List.unmodifiable(out);
  }

  static int _shardCountFor(int recordCount) {
    final target = (recordCount + kRecordsPerShard - 1) ~/ kRecordsPerShard;
    if (target < 1) return 1;
    return target > kMaxShards ? kMaxShards : target;
  }

  static int _shardIndex(String module, String id, int shardCount) {
    if (shardCount <= 1) return 0;
    final hex = Sha256.hashHex('$module|$id').substring(0, 8);
    return int.parse(hex, radix: 16) % shardCount;
  }
}

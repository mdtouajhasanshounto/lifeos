/// Phase 9 — pure, read-only upload change detection.
///
/// The detector compares an already-serialized [BackupSnapshot] against the
/// sidecar [RecordMeta] values supplied by the caller. It never opens a Hive
/// box, never writes metadata, and never talks to a transport. Anything that
/// cannot be proven safe is classified as [DetectedChangeKind.blocked] so the
/// engine fails closed instead of guessing.
library;

import 'serialization/backup_serializer.dart';
import 'sync_models.dart';
import 'sync_status.dart';

enum DetectedChangeKind { create, update, retry, delete, unchanged, blocked }

/// One record-level decision. All fields are safe to log (hashes only).
class DetectedChange {
  const DetectedChange({
    required this.box,
    required this.module,
    required this.id,
    required this.kind,
    this.localKeyTag,
    this.hash,
    this.reason,
  });

  final String box;
  final String module;
  final String id;
  final DetectedChangeKind kind;
  final String? localKeyTag;
  final String? hash;
  final String? reason;

  bool get requiresUpload =>
      kind == DetectedChangeKind.create ||
      kind == DetectedChangeKind.update ||
      kind == DetectedChangeKind.retry ||
      kind == DetectedChangeKind.delete;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'box': box,
    'module': module,
    'id': id,
    'kind': kind.name,
    if (hash != null) 'hash': hash,
    if (reason != null) 'reason': reason,
  };

  @override
  String toString() => 'DetectedChange(${toSafeMap()})';
}

/// Bounded summary of one detection pass.
class ChangeDetectionReport {
  const ChangeDetectionReport({
    required this.changes,
    required this.unchangedCount,
    required this.blockedCount,
    required this.scannedCount,
    required this.tombstoneCount,
  });

  final List<DetectedChange> changes;
  final int unchangedCount;
  final int blockedCount;
  final int scannedCount;
  final int tombstoneCount;

  bool get hasChanges => changes.isNotEmpty;

  List<DetectedChange> get uploadable =>
      changes.where((change) => change.requiresUpload).toList(growable: false);

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'scanned': scannedCount,
    'changes': changes.length,
    'uploadable': uploadable.length,
    'unchanged': unchangedCount,
    'blocked': blockedCount,
    'tombstones': tombstoneCount,
  };

  @override
  String toString() => 'ChangeDetectionReport(${toSafeMap()})';
}

/// Pure change detector. Keys in [metas] are produced by [metaKey].
class ChangeDetector {
  const ChangeDetector();

  static String metaKey(String box, String canonicalId) =>
      '$box\u001f$canonicalId';

  /// Decides which records need a write path. A blocking serialization issue
  /// aborts the whole pass; a future schema or an inconsistent tombstone is
  /// reported as blocked evidence and never silently downgraded.
  ChangeDetectionReport detect({
    required BackupSnapshot snapshot,
    required Map<String, RecordMeta> metas,
  }) {
    if (!snapshot.ok) {
      throw SyncException(
        SyncErrorCodes.invalidState,
        'Snapshot has ${snapshot.blockingIssues.length} blocking issues; '
        'upload refused.',
        details: <String, Object?>{'issues': snapshot.blockingIssues.length},
      );
    }

    final changes = <DetectedChange>[];
    var unchanged = 0;
    var blocked = 0;
    var scanned = 0;
    final serializedIds = <String>{};

    for (final moduleName in (snapshot.modules.keys.toList()..sort())) {
      final module = snapshot.modules[moduleName]!;
      final shards = module.shards.toList()
        ..sort((a, b) => a.index.compareTo(b.index));
      for (final shard in shards) {
        final records = shard.records.toList()
          ..sort((a, b) => a.envelope.id.compareTo(b.envelope.id));
        for (final record in records) {
          scanned++;
          final envelope = record.envelope;
          if (!serializedIds.add(envelope.id)) {
            changes.add(
              DetectedChange(
                box: record.box,
                module: moduleName,
                id: envelope.id,
                kind: DetectedChangeKind.blocked,
                localKeyTag: record.localKeyTag,
                hash: envelope.hash,
                reason: 'duplicate_serialized_id',
              ),
            );
            blocked++;
            continue;
          }
          final meta = metas[metaKey(record.box, envelope.id)];
          final change = _detectOne(moduleName, record, meta);
          if (change.kind == DetectedChangeKind.unchanged) {
            unchanged++;
          } else {
            changes.add(change);
            if (change.kind == DetectedChangeKind.blocked) blocked++;
          }
        }
      }
    }

    var tombstones = 0;
    for (final meta in metas.values) {
      if (!meta.deleted) continue;
      tombstones++;
      if (serializedIds.contains(meta.canonicalId)) {
        changes.add(
          DetectedChange(
            box: meta.box,
            module: meta.module,
            id: meta.canonicalId,
            kind: DetectedChangeKind.blocked,
            hash: meta.contentHash,
            reason: 'deleted_and_present',
          ),
        );
        blocked++;
      } else if (meta.syncStatus != SyncState.synced ||
          meta.lastSyncedHash != null) {
        // Tombstone compaction is intentionally outside the first backup.
        changes.add(
          DetectedChange(
            box: meta.box,
            module: meta.module,
            id: meta.canonicalId,
            kind: DetectedChangeKind.blocked,
            hash: meta.contentHash,
            reason: 'tombstone_upload_unsupported',
          ),
        );
        blocked++;
      }
    }

    changes.sort((a, b) {
      final byBox = a.box.compareTo(b.box);
      if (byBox != 0) return byBox;
      return a.id.compareTo(b.id);
    });

    return ChangeDetectionReport(
      changes: List<DetectedChange>.unmodifiable(changes),
      unchangedCount: unchanged,
      blockedCount: blocked,
      scannedCount: scanned,
      tombstoneCount: tombstones,
    );
  }

  DetectedChange _detectOne(
    String module,
    SerializedRecord record,
    RecordMeta? meta,
  ) {
    final envelope = record.envelope;
    final base = <String, Object?>{
      'box': record.box,
      'module': module,
      'id': envelope.id,
      'localKeyTag': record.localKeyTag,
      'hash': envelope.hash,
    };
    DetectedChange make(DetectedChangeKind kind, [String? reason]) =>
        DetectedChange(
          box: base['box']! as String,
          module: base['module']! as String,
          id: base['id']! as String,
          kind: kind,
          localKeyTag: base['localKeyTag'] as String?,
          hash: base['hash'] as String?,
          reason: reason,
        );

    if (meta == null) return make(DetectedChangeKind.create);
    if (meta.isFutureSchema) {
      return make(DetectedChangeKind.blocked, 'future_schema');
    }
    if (meta.box != record.box || meta.canonicalId != envelope.id) {
      return make(DetectedChangeKind.blocked, 'identity_mismatch');
    }
    if (meta.lastSyncedHash == envelope.hash) {
      if (meta.syncStatus == SyncState.synced) {
        return make(DetectedChangeKind.unchanged);
      }
      return make(DetectedChangeKind.retry, 'state_${meta.syncStatus.name}');
    }
    return make(DetectedChangeKind.update);
  }
}

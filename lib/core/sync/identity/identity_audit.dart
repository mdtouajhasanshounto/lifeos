/// Phase 3 — read-only identity audit.
///
/// This auditor never writes to a user box, never rewrites a canonical id and
/// never generates ids. It only reports what is already stored; the caller
/// decides where to persist the report (sidecar only).
library;

// The private callback fields are intentionally named constructor parameters
// so the public API stays readable.
// ignore_for_file: prefer_initializing_formals

import 'package:uuid/uuid.dart';

import '../sync_models.dart';

typedef IdentityKeysOf = List<dynamic> Function(String box);
typedef IdentityValueOf = Object? Function(String box, dynamic key);
typedef IdentityIsBoxOpen = bool Function(String box);
typedef IdentityPersist = Future<void> Function(IdentityAuditReport report);

/// Bounded, deterministic, side-effect-free identity inventory.
class IdentityAuditor {
  IdentityAuditor({
    required IdentityKeysOf keysOf,
    required IdentityValueOf valueOf,
    required IdentityIsBoxOpen isBoxOpen,
    required IdentityPersist persistReport,
    this.maxRecords = 50000,
    this.maxDuplicateGroups = 500,
    this.maxKeysPerGroup = 100,
    this.maxPreview = 200,
    DateTime Function()? clock,
  }) : _keysOf = keysOf,
       _valueOf = valueOf,
       _isBoxOpen = isBoxOpen,
       _persistReport = persistReport,
       _clock = clock ?? DateTime.now;

  final IdentityKeysOf _keysOf;
  final IdentityValueOf _valueOf;
  final IdentityIsBoxOpen _isBoxOpen;
  final IdentityPersist _persistReport;
  final int maxRecords;
  final int maxDuplicateGroups;
  final int maxKeysPerGroup;
  final int maxPreview;
  final DateTime Function() _clock;

  static final Uuid _uuid = Uuid();

  Future<IdentityAuditReport> run({
    List<String>? boxes,
    int batchSize = 500,
    Duration slice = const Duration(milliseconds: 20),
  }) async {
    final started = _clock().toUtc();
    final targets = boxes ?? SyncModules.syncableBoxes;
    final skipped = <String>[];
    final recordCounts = <String, int>{};
    final missingIdCounts = <String, int>{};
    final groups = <String, _DuplicateBuilder>{};
    final order = <String>[];
    final batch = batchSize <= 0 ? 500 : batchSize;
    final stopwatch = Stopwatch()..start();
    var scanned = 0;
    var uuidCount = 0;
    var millisCount = 0;
    var otherCount = 0;
    var truncated = false;

    outer:
    for (final box in targets) {
      if (SyncModules.localOnly.contains(box) || !_isBoxOpen(box)) {
        skipped.add(box);
        continue;
      }
      final keys = _keysOf(box)..sort(_compareKeys);
      for (final key in keys) {
        if (scanned >= maxRecords) {
          truncated = true;
          break outer;
        }
        final raw = _valueOf(box, key);
        scanned++;
        if (scanned % batch == 0 || stopwatch.elapsed >= slice) {
          stopwatch.reset();
          await Future<void>.delayed(Duration.zero);
        }
        recordCounts[box] = (recordCounts[box] ?? 0) + 1;
        final id = SyncRecordIdentity.idOf(raw);
        if (id == null) {
          missingIdCounts[box] = (missingIdCounts[box] ?? 0) + 1;
          continue;
        }
        final source = SyncRecordIdentity.idSourceOf(id);
        if (source == 'uuid') {
          uuidCount++;
        } else if (source == 'legacy-millis') {
          millisCount++;
        } else {
          otherCount++;
        }
        final groupKey = '$box\u0000$id';
        var group = groups[groupKey];
        if (group == null) {
          if (groups.length >= maxDuplicateGroups) {
            truncated = true;
            break outer;
          }
          group = _DuplicateBuilder(box: box, canonicalId: id);
          groups[groupKey] = group;
          order.add(groupKey);
        }
        group.add(
          localKey: key,
          createdAt: SyncRecordIdentity.createdAtOf(raw),
          maxLocalKeys: maxKeysPerGroup,
        );
      }
    }

    final duplicateGroups = <DuplicateIdGroup>[];
    for (final key in order) {
      final group = groups[key]!;
      if (group.localKeys.length < 2) continue;
      // Preview is a proposal only — never written back in Phase 3.
      duplicateGroups.add(
        DuplicateIdGroup(
          box: group.box,
          canonicalId: group.canonicalId,
          localKeys: List.unmodifiable(group.localKeys),
          proposedOwnerKey: _localKeyTag(group.ownerKey),
          reason: group.unsortedOverflow ? 'duplicate_truncated' : 'duplicate',
        ),
      );
      if (duplicateGroups.length >= maxDuplicateGroups) {
        truncated = true;
        break;
      }
    }

    final finished = _clock().toUtc();
    final report = IdentityAuditReport(
      runId: _runId(started),
      startedAt: started.toIso8601String(),
      finishedAt: finished.toIso8601String(),
      boxes: [
        for (final box in targets)
          if (!skipped.contains(box)) box,
      ],
      skippedBoxes: skipped,
      totalRecords: scanned,
      recordCounts: recordCounts,
      duplicateGroups: duplicateGroups,
      missingIdCounts: missingIdCounts,
      uuidIdCount: uuidCount,
      millisIdCount: millisCount,
      otherIdCount: otherCount,
      truncated: truncated,
    );
    await _persistReport(report);
    return report;
  }

  String _runId(DateTime started) =>
      '${started.millisecondsSinceEpoch.toString().padLeft(16, '0')}'
      '_${_uuid.v4()}';

  static int _compareKeys(dynamic a, dynamic b) {
    if (a is int && b is int) return a.compareTo(b);
    if (a is int) return -1;
    if (b is int) return 1;
    return a.toString().compareTo(b.toString());
  }

  static String _localKeyTag(Object key) =>
      key is int ? 'i:$key' : 's:${key.toString()}';
}

class _DuplicateBuilder {
  _DuplicateBuilder({required this.box, required this.canonicalId});

  final String box;
  final String canonicalId;
  final List<String> localKeys = [];
  DateTime? ownerCreatedAt;
  dynamic ownerKey;
  bool unsortedOverflow = false;

  void add({
    required dynamic localKey,
    required DateTime? createdAt,
    required int maxLocalKeys,
  }) {
    if (localKeys.length < maxLocalKeys) {
      localKeys.add(localKey.toString());
    } else {
      unsortedOverflow = true;
    }
    if (ownerKey == null) {
      ownerKey = localKey;
      ownerCreatedAt = createdAt;
      return;
    }
    // Doc 02 C7 rule 3: earliest valid createdAt, then lowest Hive key.
    if (createdAt != null) {
      if (ownerCreatedAt == null || createdAt.isBefore(ownerCreatedAt!)) {
        ownerKey = localKey;
        ownerCreatedAt = createdAt;
        return;
      }
      if (ownerCreatedAt != null &&
          createdAt.isAtSameMomentAs(ownerCreatedAt!)) {
        if (IdentityAuditor._compareKeys(localKey, ownerKey) < 0) {
          ownerKey = localKey;
        }
      }
      return;
    }
    if (ownerCreatedAt == null &&
        IdentityAuditor._compareKeys(localKey, ownerKey) < 0) {
      ownerKey = localKey;
    }
  }
}

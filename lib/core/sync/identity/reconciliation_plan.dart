/// Phase 4 — deterministic canonical-id reconciliation plan (dry-run).
///
/// This file never writes anything. It reads the current user boxes and turns
/// an [IdentityAuditReport] into an explicit, hashable plan:
///
/// * duplicate groups keep exactly one owner (earliest valid `createdAt`,
///   then lowest Hive key — Doc 02 C7 rule 3);
/// * every other member of a duplicate group gets a **deterministic**
///   UUID-v4-shaped id derived from `(box, oldId, localKey)`, so the same
///   input always produces the same output (Doc 15 §6.4) and a completed run
///   is a no-op on a second pass;
/// * records with no embedded id get a deterministic id keyed by
///   `(box, missing, localKey)`;
/// * entries whose record lives in a box with incoming references are
///   **blocked** rather than silently rewriting an ambiguous relation.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:lifeos/services/hash.dart';

import '../sync_models.dart';
import '../sync_status.dart';
import 'reference_graph.dart';

/// One planned change (or one blocked proposal).
class ReconcileEntry {
  const ReconcileEntry({
    required this.box,
    required this.localKey,
    required this.localKeyTag,
    required this.oldCanonicalId,
    required this.newCanonicalId,
    required this.role,
    this.recordHash,
    this.recordKind = 'map',
    this.blockedReason,
    this.blockedRelations = const [],
  });

  final String box;
  final Object localKey;
  final String localKeyTag;

  /// `null` for records that had no embedded id (`role == assign`).
  final String? oldCanonicalId;
  final String newCanonicalId;

  /// `owner` | `reassign` | `assign`.
  final String role;

  /// Content hash captured at plan time; apply refuses a stale record.
  final String? recordHash;

  /// `map` | `model` | `unknown`.
  final String recordKind;

  /// `null` means "applicable". Any value excludes the entry from apply.
  final String? blockedReason;
  final List<String> blockedRelations;

  bool get isApplicable => blockedReason == null;
  bool get isReassignment => role == 'reassign' || role == 'assign';

  Map<String, Object?> toMap() => {
    'box': box,
    'localKey': localKey,
    'localKeyTag': localKeyTag,
    'oldCanonicalId': oldCanonicalId,
    'newCanonicalId': newCanonicalId,
    'role': role,
    'recordHash': recordHash,
    'recordKind': recordKind,
    'blockedReason': blockedReason,
    'blockedRelations': blockedRelations,
  };

  factory ReconcileEntry.fromMap(Map<dynamic, dynamic> raw) {
    final box = raw['box']?.toString() ?? '';
    final tag = raw['localKeyTag']?.toString() ?? '';
    return ReconcileEntry(
      box: box,
      localKey: decodeLocalKeyTag(tag),
      localKeyTag: tag,
      oldCanonicalId: raw['oldCanonicalId']?.toString(),
      newCanonicalId: raw['newCanonicalId']?.toString() ?? '',
      role: raw['role']?.toString() ?? 'reassign',
      recordHash: raw['recordHash']?.toString(),
      recordKind: raw['recordKind']?.toString() ?? 'unknown',
      blockedReason: raw['blockedReason']?.toString(),
      blockedRelations: [
        for (final item in (raw['blockedRelations'] as List? ?? const []))
          item.toString(),
      ],
    );
  }
}

/// A complete, hash-addressed plan.
class ReconcilePlan {
  ReconcilePlan({
    required this.planId,
    required this.planHash,
    required this.generatedAt,
    required this.entries,
    this.skippedBoxes = const {},
    this.sourceAuditRunId = '',
    this.schemaVersion = SyncSchema.version,
  });

  /// Deterministic: `rcp|<planHash prefix>`.
  final String planId;
  final String planHash;
  final String generatedAt;
  final List<ReconcileEntry> entries;

  /// box -> reason (`local_only`, `not_open`, `scan_limit`, …).
  final Map<String, String> skippedBoxes;
  final String sourceAuditRunId;
  final int schemaVersion;

  List<ReconcileEntry> get applicable => [
    for (final entry in entries)
      if (entry.isApplicable) entry,
  ];

  List<ReconcileEntry> get blocked => [
    for (final entry in entries)
      if (!entry.isApplicable) entry,
  ];

  List<ReconcileEntry> get assignments => [
    for (final entry in entries)
      if (entry.role == 'assign') entry,
  ];

  List<ReconcileEntry> get reassignments => [
    for (final entry in entries)
      if (entry.role == 'reassign') entry,
  ];

  bool get isEmpty => entries.isEmpty;
  bool get hasApplicableChanges =>
      applicable.any((entry) => entry.isReassignment);

  /// Every box that apply would touch.
  Set<String> get targetBoxes => {
    for (final entry in applicable)
      if (entry.isReassignment) entry.box,
  };

  Map<String, Object?> toMap() => {
    'planId': planId,
    'planHash': planHash,
    'generatedAt': generatedAt,
    'entries': [for (final entry in entries) entry.toMap()],
    'skippedBoxes': skippedBoxes,
    'sourceAuditRunId': sourceAuditRunId,
    'schemaVersion': schemaVersion,
  };

  /// Human-readable summary for the confirmation preview (no content).
  Map<String, Object?> summary() {
    final perBox = <String, int>{};
    for (final entry in applicable) {
      if (!entry.isReassignment) continue;
      perBox[entry.box] = (perBox[entry.box] ?? 0) + 1;
    }
    final blockedByReason = <String, int>{};
    for (final entry in blocked) {
      final reason = entry.blockedReason ?? 'blocked';
      blockedByReason[reason] = (blockedByReason[reason] ?? 0) + 1;
    }
    return {
      'planId': planId,
      'planHash': planHash,
      'ownersKept': entries.where((entry) => entry.role == 'owner').length,
      'reassign': reassignments.length,
      'assign': assignments.length,
      'blocked': blocked.length,
      'applicableByBox': perBox,
      'blockedByReason': blockedByReason,
      'skippedBoxes': skippedBoxes,
    };
  }
}

/// Encodes a Hive key as a stable tag (`i:12` / `s:abc`).
String encodeLocalKeyTag(Object key) => SyncLocalKey.tag(key);

/// Inverse of [encodeLocalKeyTag]. Never throws: unknown shapes stay strings.
Object decodeLocalKeyTag(String tag) => SyncLocalKey.decode(tag);

/// Builds a [ReconcilePlan] from the current box state.
class ReconcilePlanner {
  ReconcilePlanner({
    required this.audit,
    required this.isBoxOpen,
    required this.keysOf,
    required this.valueOf,
    this.maxEntries = 20000,
    this.maxScanPerBox = 50000,
    this.assumeChildrenBelongToOwner = false,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final IdentityAuditReport audit;
  final bool Function(String box) isBoxOpen;
  final List<dynamic> Function(String box) keysOf;
  final Object? Function(String box, dynamic key) valueOf;

  /// Hard cap; a larger collision set is truncated and reported.
  final int maxEntries;
  final int maxScanPerBox;

  /// When `false` (default), a box with incoming references is never
  /// auto-remapped. Enabling this requires the caller to prove that foreign
  /// references are resolved out of band.
  final bool assumeChildrenBelongToOwner;
  final DateTime Function() _clock;

  final Map<String, Set<String>> _existingIds = {};

  ReconcilePlan build() {
    final entries = <ReconcileEntry>[];
    final skipped = <String, String>{};
    var truncated = false;

    for (final group in audit.duplicateGroups) {
      if (entries.length >= maxEntries) {
        truncated = true;
        break;
      }
      final box = group.box;
      if (SyncModules.localOnly.contains(box)) {
        skipped[box] = 'local_only';
        continue;
      }
      if (!isBoxOpen(box)) {
        skipped[box] = 'not_open';
        continue;
      }

      final members = <_Member>[];
      for (final tag in group.localKeys) {
        final key = _resolveKey(box, tag);
        if (key == null) {
          skipped[box] = 'ambiguous_key';
          continue;
        }
        final raw = valueOf(box, key);
        if (raw == null) continue;
        final id = SyncRecordIdentity.idOf(raw);
        if (id != group.canonicalId) continue;
        members.add(
          _Member(
            key: key,
            tag: encodeLocalKeyTag(key),
            createdAt: SyncRecordIdentity.createdAtOf(raw),
            hash: _safeHash(raw),
            kind: _kindOf(raw),
            idWritable: SyncRecordIdentity.canWriteId(raw),
          ),
        );
      }
      if (members.length < 2) continue;

      members.sort(_compareMembers);
      final owner = members.first;
      entries.add(
        ReconcileEntry(
          box: box,
          localKey: owner.key,
          localKeyTag: owner.tag,
          oldCanonicalId: group.canonicalId,
          newCanonicalId: group.canonicalId,
          role: 'owner',
          recordHash: owner.hash,
          recordKind: owner.kind,
        ),
      );

      final incoming = ReferenceRelations.incomingFor(box)
          .map((relation) => relation.label)
          .toList(growable: false);
      final blockedReason = incoming.isEmpty || assumeChildrenBelongToOwner
          ? null
          : SyncErrorCodes.ambiguousReference;

      for (final member in members.skip(1)) {
        if (entries.length >= maxEntries) {
          truncated = true;
          break;
        }
        final newId = _allocateId(box, group.canonicalId, member.tag);
        entries.add(
          ReconcileEntry(
            box: box,
            localKey: member.key,
            localKeyTag: member.tag,
            oldCanonicalId: group.canonicalId,
            newCanonicalId: newId,
            role: 'reassign',
            recordHash: member.hash,
            recordKind: member.kind,
            blockedReason: member.kind == 'unknown' || !member.idWritable
                ? SyncErrorCodes.unsupportedRecordModel
                : blockedReason,
            blockedRelations: blockedReason == null ? const [] : incoming,
          ),
        );
      }
    }

    // Missing ids: deterministic assignment, never a random uuid.
    for (final box in audit.missingIdCounts.keys) {
      if (entries.length >= maxEntries) {
        truncated = true;
        break;
      }
      if (SyncModules.localOnly.contains(box)) {
        skipped[box] = 'local_only';
        continue;
      }
      if (!isBoxOpen(box)) {
        skipped[box] = 'not_open';
        continue;
      }
      final incoming = ReferenceRelations.incomingFor(box)
          .map((relation) => relation.label)
          .toList(growable: false);
      final blockedReason = incoming.isEmpty || assumeChildrenBelongToOwner
          ? null
          : SyncErrorCodes.ambiguousReference;
      final keys = keysOf(box);
      var scanned = 0;
      for (final key in keys) {
        if (scanned++ >= maxScanPerBox) {
          skipped[box] = 'scan_limit';
          break;
        }
        if (entries.length >= maxEntries) {
          truncated = true;
          break;
        }
        final raw = valueOf(box, key);
        if (SyncRecordIdentity.idOf(raw) != null) continue;
        final tag = encodeLocalKeyTag(key);
        final kind = _kindOf(raw);
        // A missing id in a `final` model field cannot be assigned in place.
        final writable = SyncRecordIdentity.canWriteId(raw);
        entries.add(
          ReconcileEntry(
            box: box,
            localKey: key,
            localKeyTag: tag,
            oldCanonicalId: null,
            newCanonicalId: _allocateId(box, '<missing>', tag),
            role: 'assign',
            recordHash: _safeHash(raw),
            recordKind: kind,
            blockedReason: kind == 'unknown' || (kind != 'map' && !writable)
                ? SyncErrorCodes.unsupportedRecordModel
                : blockedReason,
            blockedRelations: blockedReason == null ? const [] : incoming,
          ),
        );
      }
    }

    if (truncated) skipped['*'] = 'entry_limit';

    final ordered = [...entries]..sort(_compareEntries);
    final hash = _hashPlan(ordered);
    return ReconcilePlan(
      planId: 'rcp|${hash.substring(0, 16)}',
      planHash: hash,
      generatedAt: _clock().toUtc().toIso8601String(),
      entries: List.unmodifiable(ordered),
      skippedBoxes: Map.unmodifiable(skipped),
      sourceAuditRunId: audit.runId,
    );
  }

  /// Deterministic UUID-v4-shaped id. Same `(box, oldId, keyTag)` always
  /// yields the same value; `attempt` only disambiguates a real collision.
  static String deriveId(
    String box,
    String oldId,
    String keyTag, {
    int attempt = 0,
  }) {
    final seed = 'lifeos|reconciled-id|v1|$box|$oldId|$keyTag|$attempt';
    final digest = Sha256.digestBytes(utf8.encode(seed));
    final bytes = Uint8List.fromList(digest.sublist(0, 16));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // RFC 4122 variant
    final hex = [
      for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  String _allocateId(String box, String oldId, String keyTag) {
    var attempt = 0;
    while (attempt < 32) {
      final candidate = deriveId(box, oldId, keyTag, attempt: attempt);
      if (_isFree(box, candidate)) {
        _reserve(box, candidate);
        return candidate;
      }
      attempt++;
    }
    // Pathological: fail closed rather than reuse an id.
    throw const SyncException(
      SyncErrorCodes.identityConflict,
      'Unable to derive a unique canonical id after 32 deterministic attempts.',
    );
  }

  bool _isFree(String box, String candidate) =>
      !_existingIdSet(box).contains(candidate) &&
      !(_reserved[box]?.contains(candidate) ?? false);

  void _reserve(String box, String candidate) =>
      (_reserved[box] ??= <String>{}).add(candidate);

  final Map<String, Set<String>> _reserved = {};

  /// Resolves an audit key token to a live Hive key.
  ///
  /// Phase 3 reports store bare key strings (`"0"`) while plans use typed tags
  /// (`"i:0"`). Both are accepted; a token that matches both an int and a
  /// string key is ambiguous and resolves to `null` (fail closed) so the plan
  /// never guesses which record was meant.
  Object? _resolveKey(String box, String token) {
    final exact = decodeLocalKeyTag(token);
    final candidates = <Object>[exact];
    if (!token.startsWith('i:') && !token.startsWith('s:')) {
      final asInt = int.tryParse(token);
      if (asInt != null) candidates.add(asInt);
    }
    final hits = <Object>[
      for (final candidate in candidates)
        if (valueOf(box, candidate) != null) candidate,
    ];
    return hits.length == 1 ? hits.single : null;
  }

  Set<String> _existingIdSet(String box) {
    final cached = _existingIds[box];
    if (cached != null) return cached;
    final ids = <String>{};
    var scanned = 0;
    for (final key in keysOf(box)) {
      if (scanned++ >= maxScanPerBox) break;
      final id = SyncRecordIdentity.idOf(valueOf(box, key));
      if (id != null) ids.add(id);
    }
    _existingIds[box] = ids;
    return ids;
  }

  static int _compareMembers(_Member a, _Member b) {
    final left = a.createdAt;
    final right = b.createdAt;
    if (left != null && right != null) {
      final byDate = left.compareTo(right);
      if (byDate != 0) return byDate;
    } else if (left != null) {
      return -1;
    } else if (right != null) {
      return 1;
    }
    return _compareKeys(a.key, b.key);
  }

  static int _compareEntries(ReconcileEntry a, ReconcileEntry b) {
    final byBox = a.box.compareTo(b.box);
    if (byBox != 0) return byBox;
    return _compareKeys(a.localKey, b.localKey);
  }

  static int _compareKeys(Object? a, Object? b) {
    if (a is int && b is int) return a.compareTo(b);
    if (a is int) return -1;
    if (b is int) return 1;
    return a.toString().compareTo(b.toString());
  }

  static String _kindOf(Object? raw) {
    if (raw is Map) return 'map';
    if (raw == null) return 'unknown';
    try {
      final dynamic model = raw;
      final id = model.id;
      if (id is String) return 'model';
    } catch (_) {
      return 'unknown';
    }
    return 'unknown';
  }

  static String? _safeHash(Object? raw) {
    if (raw == null) return null;
    try {
      return SyncCanonical.hash(raw);
    } catch (_) {
      return null;
    }
  }

  /// Recomputes the plan hash from entries. Used to detect a plan that was
  /// edited or corrupted between preview and apply.
  static String hashPlan(List<ReconcileEntry> entries) => _hashPlan(entries);

  static String _hashPlan(List<ReconcileEntry> entries) => SyncCanonical.hash({
    'kind': 'lifeos.reconcile.plan',
    'version': 1,
    'entries': [for (final entry in entries) entry.toMap()],
  });
}

class _Member {
  const _Member({
    required this.key,
    required this.tag,
    required this.createdAt,
    required this.hash,
    required this.kind,
    required this.idWritable,
  });

  final Object key;
  final String tag;
  final DateTime? createdAt;
  final String? hash;
  final String kind;
  final bool idWritable;
}

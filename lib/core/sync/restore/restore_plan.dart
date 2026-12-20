/// Phase 14 — pure, I/O-free restore planning (Doc 09 §3–§5).
///
/// A [RestorePlan] holds metadata only: module ids, hashes, counts and byte
/// budgets. Record bodies never enter the plan, and nothing here reads Hive,
/// calls a transport or writes a file. All names are safe to render or log.
library;

import 'package:flutter/foundation.dart' show immutable;

import '../sync_models.dart';
import '../sync_status.dart';

/// Restore semantics. [merge] is the only default; [replace] is destructive
/// and needs a typed `RESTORE` confirmation plus a verified safety snapshot.
enum RestoreMode {
  merge('merge'),
  selective('selective'),
  replace('replace');

  const RestoreMode(this.wire);

  final String wire;

  static RestoreMode? fromWire(String? value) => switch (value) {
    'merge' => RestoreMode.merge,
    'selective' => RestoreMode.selective,
    'replace' => RestoreMode.replace,
    _ => null,
  };

  bool get isMirror => this == RestoreMode.replace;
}

String restoreModeToWire(RestoreMode mode) => mode.wire;

/// Per-record decision. No value is ever silently overwritten: a divergent
/// local record becomes [conflict] and a local-only record is kept unless the
/// user explicitly chose [RestoreMode.replace].
enum RestoreAction {
  insert('insert'),
  update('update'),
  conflict('conflict'),
  noOp('no_op'),
  keepLocalOnly('keep_local_only'),
  mirrorDelete('mirror_delete');

  const RestoreAction(this.wire);

  final String wire;

  static RestoreAction? fromWire(String? value) {
    for (final action in values) {
      if (action.wire == value) return action;
    }
    return null;
  }
}

/// Metadata for one remote record. [hash] is the plaintext hash of the
/// canonical record bytes, never a secret.
@immutable
class RestoreRecordRef {
  const RestoreRecordRef({
    required this.module,
    required this.id,
    required this.hash,
    this.bytes = 0,
    this.tombstone = false,
    this.conflictCopyId,
  });

  final String module;
  final String id;
  final String hash;
  final int bytes;

  /// A remote tombstone means "deleted on the remote". Merge keeps the local
  /// record; replace mirrors the deletion after a verified snapshot.
  final bool tombstone;

  /// Deterministic id of the conflict copy created for a divergent record.
  final String? conflictCopyId;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'module': module,
    'id': id,
    'hash': hash,
    'bytes': bytes,
    'tombstone': tombstone,
    if (conflictCopyId != null) 'conflictCopyId': conflictCopyId,
  };

  @override
  String toString() => 'RestoreRecordRef(${toSafeMap()})';
}

/// Content-addressed media reference. Absolute paths are deliberately absent:
/// they are local-only metadata and must never travel with a plan.
@immutable
class RestoreMediaRef {
  const RestoreMediaRef({
    required this.module,
    required this.sha256,
    required this.bytes,
    this.ownerId,
  });

  final String module;
  final String sha256;
  final int bytes;
  final String? ownerId;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'module': module,
    'sha': sha256,
    'bytes': bytes,
    if (ownerId != null) 'ownerId': ownerId,
  };

  @override
  String toString() => 'RestoreMediaRef(${toSafeMap()})';
}

/// Public, non-secret manifest metadata from a backup.
@immutable
class RestoreManifest {
  const RestoreManifest({
    required this.formatVersion,
    required this.minReaderVersion,
    required this.generation,
    required this.createdAt,
    required this.modules,
    required this.dataBytes,
    required this.mediaBytes,
    required this.mediaCount,
    this.sourceLabel = 'backup',
    this.deviceCount = 0,
    this.kdfProfileId,
    this.schemaWarnings = const <String>[],
  });

  final int formatVersion;
  final int minReaderVersion;
  final int generation;
  final String createdAt;
  final Set<String> modules;
  final int dataBytes;
  final int mediaBytes;
  final int mediaCount;
  final String sourceLabel;
  final int deviceCount;
  final String? kdfProfileId;
  final List<String> schemaWarnings;

  /// Compatibility is fail-closed: a newer format or an unmet minimum reader
  /// version blocks the restore before the key is unlocked.
  bool isCompatibleWith(int readerVersion) =>
      formatVersion <= readerVersion && minReaderVersion <= readerVersion;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'formatVersion': formatVersion,
    'minReaderVersion': minReaderVersion,
    'generation': generation,
    'createdAt': createdAt,
    'modules': modules.toList()..sort(),
    'dataBytes': dataBytes,
    'mediaBytes': mediaBytes,
    'mediaCount': mediaCount,
    'source': sourceLabel,
    'devices': deviceCount,
    if (kdfProfileId != null) 'kdfProfileId': kdfProfileId,
    'schemaWarnings': schemaWarnings,
  };

  @override
  String toString() => 'RestoreManifest(${toSafeMap()})';
}

/// Dependency graph from Doc 09 §4.1. Keys are parent modules; values are the
/// child modules that must travel with them so no reference is left dangling.
abstract final class RestoreDependencies {
  static const Map<String, Set<String>>
  childrenByModule = <String, Set<String>>{
    'tasks': <String>{
      'task_profiles',
      'task_covers',
      'task_versions',
      'task_templates',
      'task_filters',
      'task_lists',
      'goals',
      'projects',
      'focus_sessions',
      'activity_events',
      'ai_plan_drafts',
      'reminder_records',
    },
    'notes': <String>{'note_meta', 'notes_media', 'notes_versions', 'ai_trees'},
    'collections': <String>{'collection_categories', 'collection_templates'},
    'habits': <String>{},
    'inbox': <String>{},
    'deen_personal': <String>{},
    'settings': <String>{},
    'money': <String>{},
    'history': <String>{},
  };

  static const Set<String> allParents = <String>{
    'tasks',
    'notes',
    'collections',
    'habits',
    'inbox',
    'deen_personal',
    'settings',
    'money',
    'history',
  };

  /// Transitive closure: selecting a parent auto-selects all of its children.
  /// Unknown modules are preserved (forward compatibility) with no children.
  static Set<String> expand(Iterable<String> selected) {
    final out = <String>{...selected};
    final queue = List<String>.from(selected);
    while (queue.isNotEmpty) {
      final current = queue.removeLast();
      for (final child in childrenByModule[current] ?? const <String>{}) {
        if (out.add(child)) queue.add(child);
      }
    }
    return Set<String>.unmodifiable(out);
  }

  /// Parents that require [module]. The wizard disables a child toggle while
  /// its parent is selected (Doc 09 §4.1).
  static Set<String> parentsOf(String module) {
    final out = <String>{
      for (final entry in childrenByModule.entries)
        if (entry.value.contains(module)) entry.key,
    };
    return Set<String>.unmodifiable(out);
  }

  /// True when [module] can be toggled on its own without an orphan reference.
  static bool isIndependent(String module) => parentsOf(module).isEmpty;
}

/// One module's plan row. Counts are exact; no record bodies are retained.
@immutable
class RestoreModulePlan {
  const RestoreModulePlan({
    required this.module,
    required this.actions,
    required this.remoteCount,
    required this.localOnlyCount,
    required this.mediaBytes,
    required this.mediaFiles,
    this.schemaWarnings = const <String>[],
  });

  final String module;

  /// id (or `id|conflict-copy`) -> decision.
  final Map<String, RestoreAction> actions;
  final int remoteCount;
  final int localOnlyCount;
  final int mediaBytes;
  final int mediaFiles;
  final List<String> schemaWarnings;

  int countOf(RestoreAction action) =>
      actions.values.where((value) => value == action).length;

  int get inserts => countOf(RestoreAction.insert);
  int get updates => countOf(RestoreAction.update);
  int get conflicts => countOf(RestoreAction.conflict);
  int get noOps => countOf(RestoreAction.noOp);
  int get keptLocalOnly => countOf(RestoreAction.keepLocalOnly);
  int get mirrorDeletes => countOf(RestoreAction.mirrorDelete);

  /// Number of writes this module would perform.
  int get writes => inserts + updates + conflicts + noOps + mirrorDeletes;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'module': module,
    'insert': inserts,
    'update': updates,
    'conflict': conflicts,
    'noOp': noOps,
    'localOnly': keptLocalOnly,
    'mirrorDelete': mirrorDeletes,
    'remote': remoteCount,
    'mediaBytes': mediaBytes,
    'mediaFiles': mediaFiles,
    'schemaWarnings': schemaWarnings,
  };

  @override
  String toString() => 'RestoreModulePlan(${toSafeMap()})';
}

/// The complete, immutable preview/apply plan.
@immutable
class RestorePlan {
  RestorePlan({
    required this.restoreId,
    required this.mode,
    required this.selection,
    required this.manifest,
    required this.modules,
    required this.media,
    required this.createdAt,
    required this.expectedSnapshotBytes,
  }) : expandedModules = Set<String>.unmodifiable(
         modules.map((module) => module.module),
       ),
       planHash = SyncCanonical.hash(<String, Object?>{
         'restoreId': restoreId,
         'mode': mode.wire,
         'selection': selection.toList()..sort(),
         'generation': manifest.generation,
         'formatVersion': manifest.formatVersion,
         'modules': [for (final module in modules) module.toSafeMap()],
         'media': [for (final item in media) item.sha256]..sort(),
       });

  final String restoreId;
  final RestoreMode mode;
  final Set<String> selection;
  final RestoreManifest manifest;
  final List<RestoreModulePlan> modules;
  final List<RestoreMediaRef> media;
  final String createdAt;
  final int expectedSnapshotBytes;

  /// Auto-expanded module set actually fetched and applied.
  final Set<String> expandedModules;

  /// Deterministic hash of plan metadata (never record bodies).
  final String planHash;

  int get totalInserts =>
      modules.fold<int>(0, (sum, module) => sum + module.inserts);
  int get totalUpdates =>
      modules.fold<int>(0, (sum, module) => sum + module.updates);
  int get totalConflicts =>
      modules.fold<int>(0, (sum, module) => sum + module.conflicts);
  int get totalKeptLocalOnly =>
      modules.fold<int>(0, (sum, module) => sum + module.keptLocalOnly);
  int get totalMirrorDeletes =>
      modules.fold<int>(0, (sum, module) => sum + module.mirrorDeletes);
  int get totalWrites =>
      modules.fold<int>(0, (sum, module) => sum + module.writes);
  int get mediaBytes => media.fold<int>(0, (sum, item) => sum + item.bytes);

  /// Human-readable preview (already safe to render/log).
  Map<String, Object?> toSafeMap() => <String, Object?>{
    'restoreId': restoreId,
    'mode': mode.wire,
    'selection': selection.toList()..sort(),
    'expanded': expandedModules.toList()..sort(),
    'manifest': manifest.toSafeMap(),
    'insert': totalInserts,
    'update': totalUpdates,
    'conflict': totalConflicts,
    'localOnly': totalKeptLocalOnly,
    'mirrorDelete': totalMirrorDeletes,
    'mediaFiles': media.length,
    'mediaBytes': mediaBytes,
    'snapshotEstimate': expectedSnapshotBytes,
    'planHash': planHash,
    'createdAt': createdAt,
  };

  @override
  String toString() => 'RestorePlan(${toSafeMap()})';
}

/// Inputs to [RestorePlanner.build]. All maps are keyed by `module -> id`.
class RestorePlanningInput {
  const RestorePlanningInput({
    required this.remoteRecords,
    required this.localHashes,
    this.remoteTombstones = const <String>{},
    this.media = const <RestoreMediaRef>[],
    this.schemaWarnings = const <String, List<String>>{},
  });

  final Map<String, Map<String, RestoreRecordRef>> remoteRecords;

  /// module -> id -> plaintext hash currently on this device.
  final Map<String, Map<String, String>> localHashes;

  /// `module|id` keys known to be deleted remotely.
  final Set<String> remoteTombstones;
  final List<RestoreMediaRef> media;
  final Map<String, List<String>> schemaWarnings;
}

/// Builds a metadata-only plan. Pure: no I/O, no mutation of its inputs.
class RestorePlanner {
  const RestorePlanner({this.maxRecords = 20000});

  final int maxRecords;

  RestorePlan build({
    required String restoreId,
    required RestoreManifest manifest,
    required RestoreMode mode,
    required Set<String> selection,
    required RestorePlanningInput input,
    required int expectedSnapshotBytes,
    DateTime? now,
  }) {
    if (restoreId.trim().isEmpty) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Restore id must not be empty.',
      );
    }
    if (!manifest.isCompatibleWith(SyncSchema.version)) {
      throw const SyncException(
        SyncErrorCodes.schemaIncompatible,
        'Backup formatVersion or minReaderVersion is incompatible.',
      );
    }
    if (mode == RestoreMode.selective && selection.isEmpty) {
      throw const SyncException(
        SyncErrorCodes.planMismatch,
        'Selective restore needs at least one module.',
      );
    }
    final expanded = RestoreDependencies.expand(selection);
    final modules = <String>{...expanded};
    if (mode != RestoreMode.selective) {
      modules.addAll(manifest.modules);
    }
    final ordered = modules.toList()..sort();
    var total = 0;
    final rows = <RestoreModulePlan>[];
    for (final module in ordered) {
      final remote =
          input.remoteRecords[module] ?? const <String, RestoreRecordRef>{};
      final local = input.localHashes[module] ?? const <String, String>{};
      final refs = remote.values.toList()..sort((a, b) => a.id.compareTo(b.id));
      if (total + refs.length > maxRecords) {
        throw const SyncException(
          SyncErrorCodes.payloadTooLarge,
          'Restore plan exceeds the record budget.',
        );
      }
      total += refs.length;
      final actions = <String, RestoreAction>{};
      var localOnly = 0;
      for (final ref in refs) {
        if (ref.tombstone ||
            input.remoteTombstones.contains('$module|${ref.id}')) {
          actions[ref.id] = mode.isMirror
              ? RestoreAction.mirrorDelete
              : RestoreAction.keepLocalOnly;
          if (!mode.isMirror && local.containsKey(ref.id)) localOnly++;
          continue;
        }
        final current = local[ref.id];
        if (current == null) {
          actions[ref.id] = RestoreAction.insert;
        } else if (current == ref.hash) {
          actions[ref.id] = RestoreAction.noOp;
        } else {
          actions[ref.id] = mode.isMirror
              ? RestoreAction.update
              : RestoreAction.conflict;
        }
      }
      // Local records with no remote counterpart are never deleted in merge.
      for (final entry in local.entries) {
        if (remote.containsKey(entry.key)) continue;
        if (mode.isMirror) {
          actions[entry.key] = RestoreAction.mirrorDelete;
        } else {
          actions['local|${entry.key}'] = RestoreAction.keepLocalOnly;
          localOnly++;
        }
      }
      final moduleMedia = input.media
          .where((item) => item.module == module)
          .toList(growable: false);
      rows.add(
        RestoreModulePlan(
          module: module,
          actions: Map<String, RestoreAction>.unmodifiable(actions),
          remoteCount: refs.length,
          localOnlyCount: localOnly,
          mediaBytes: moduleMedia.fold<int>(0, (sum, item) => sum + item.bytes),
          mediaFiles: moduleMedia.length,
          schemaWarnings: List<String>.unmodifiable(
            input.schemaWarnings[module] ?? const <String>[],
          ),
        ),
      );
    }
    return RestorePlan(
      restoreId: restoreId,
      mode: mode,
      selection: Set<String>.unmodifiable(selection),
      manifest: manifest,
      modules: List<RestoreModulePlan>.unmodifiable(rows),
      media: List<RestoreMediaRef>.unmodifiable(input.media),
      createdAt: SyncTime.iso(now ?? DateTime.now().toUtc()),
      expectedSnapshotBytes: expectedSnapshotBytes < 0
          ? 0
          : expectedSnapshotBytes,
    );
  }
}

library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;

import '../../../services/hash.dart' show Sha256;
import '../sync_models.dart' show SyncTime;
import '../sync_status.dart';
import 'restore_plan.dart';
import 'safety_snapshot.dart';

/// Phase 14 — crash-safe restore orchestration (Doc 09 §3, §7–§10).
///
/// The manager owns no storage and performs no network I/O. All side effects
/// go through the ports below so a flag-off build and fixture tests can run
/// without touching user data.

/// Journal phases persisted before and after each apply stage.
abstract final class RestoreJournalPhase {
  static const String prepared = 'prepared';
  static const String applying = 'applying';
  static const String verifying = 'verifying';
  static const String done = 'done';
  static const String failed = 'failed';
  static const String rolledBack = 'rolled_back';
}

/// Typed confirmation gate. A wrong phrase must cause zero writes.
abstract interface class RestoreKeyGate {
  Future<bool> confirmReplace({
    required String typedConfirmation,
    required bool previewAcknowledged,
  });
}

/// Accepts only the exact literal `RESTORE` after the preview was seen.
class TypedRestoreKeyGate implements RestoreKeyGate {
  static const String requiredPhrase = 'RESTORE';

  const TypedRestoreKeyGate();

  @override
  Future<bool> confirmReplace({
    required String typedConfirmation,
    required bool previewAcknowledged,
  }) async {
    return previewAcknowledged && typedConfirmation == requiredPhrase;
  }
}

/// Read-only backup access. Implementations may be fixtures or a GitHub-backed
/// adapter supplied later; the manager never constructs a transport itself.
abstract interface class RestoreSource {
  Future<RestoreManifest> readManifest();

  Future<Map<String, Map<String, RestoreRecordRef>>> readRecords(
    Set<String> modules,
  );

  Future<Uint8List?> readRecordBytes(RestoreRecordRef ref);

  List<RestoreMediaRef> mediaRefs(Set<String> modules);

  Future<Uint8List?> readMediaBytes(RestoreMediaRef ref);
}

/// Write target. A module is the unit of atomicity: if it fails verification,
/// only that module is reverted and the remaining successful modules stay.
abstract interface class RestoreApplyTarget {
  Future<List<String>> canonicalPaths(Set<String> modules);

  Future<int> estimateSnapshotBytes(List<String> canonicalPaths);

  Future<Map<String, Map<String, String>>> localHashes(Set<String> modules);

  /// Applies one module. The map is keyed by record id (or the deterministic
  /// conflict-copy id) and contains canonical UTF-8 record bytes.
  Future<void> applyModule({
    required String module,
    required Map<String, Uint8List> records,
    required Map<String, RestoreAction> actions,
  });

  Future<RestoreModuleVerification> verifyModule({
    required String module,
    required RestoreModulePlan plan,
  });

  Future<void> rollbackModule(String module);
}

/// Result of a per-module post-apply verification.
@immutable
class RestoreModuleVerification {
  const RestoreModuleVerification({
    required this.valid,
    required this.verifiedCount,
    this.reasonCode,
  });

  final bool valid;
  final int verifiedCount;
  final String? reasonCode;
}

/// Metadata for one missing media object. Only content hashes are retained.
@immutable
class RestoreMissingMedia {
  const RestoreMissingMedia({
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
  String toString() => 'RestoreMissingMedia(${toSafeMap()})';
}

/// Applied restore outcome. All fields are safe to render or log.
@immutable
class RestoreResult {
  const RestoreResult({
    required this.restoreId,
    required this.mode,
    required this.planHash,
    required this.snapshot,
    required this.appliedModules,
    required this.rolledBackModules,
    required this.missingMedia,
    required this.mediaApplied,
    required this.committed,
  });

  final String restoreId;
  final RestoreMode mode;
  final String planHash;
  final SafetySnapshotSummary snapshot;
  final List<String> appliedModules;
  final List<String> rolledBackModules;
  final List<RestoreMissingMedia> missingMedia;
  final int mediaApplied;
  final bool committed;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'restoreId': restoreId,
    'mode': mode.wire,
    'planHash': planHash,
    'snapshot': snapshot.toDebugJson(),
    'applied': appliedModules,
    'rolledBack': rolledBackModules,
    'missingMedia': [for (final item in missingMedia) item.toSafeMap()],
    'mediaApplied': mediaApplied,
    'committed': committed,
  };

  @override
  String toString() => 'RestoreResult(${toSafeMap()})';
}

/// Outcome of startup recovery after an interrupted restore.
@immutable
class RestoreRecoveryReport {
  const RestoreRecoveryReport({
    required this.action,
    required this.restoreId,
    required this.phaseFound,
    this.reasonCode,
  });

  /// `none`, `rolled_back`, `committed`, or `manual_intervention_required`.
  final String action;
  final String? restoreId;
  final String? phaseFound;
  final String? reasonCode;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'action': action,
    if (restoreId != null) 'restoreId': restoreId,
    if (phaseFound != null) 'phase': phaseFound,
    if (reasonCode != null) 'reason': reasonCode,
  };

  @override
  String toString() => 'RestoreRecoveryReport(${toSafeMap()})';
}

/// Persisted restore journal. The encrypted snapshot artifact is retained here
/// so startup rollback never depends on volatile state.
@immutable
class RestoreJournalRecord {
  const RestoreJournalRecord({
    required this.restoreId,
    required this.phase,
    required this.mode,
    required this.planHash,
    required this.modules,
    required this.appliedCounts,
    required this.snapshot,
    required this.snapshotCiphertext,
    required this.updatedAt,
    this.currentModule,
  });

  final String restoreId;
  final String phase;
  final RestoreMode mode;
  final String planHash;
  final Set<String> modules;
  final Map<String, int> appliedCounts;
  final SafetySnapshotSummary snapshot;
  final Uint8List snapshotCiphertext;
  final String updatedAt;
  final String? currentModule;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'restoreId': restoreId,
    'phase': phase,
    'mode': mode.wire,
    'planHash': planHash,
    'modules': modules.toList()..sort(),
    'applied': appliedCounts,
    'snapshot': snapshot.toDebugJson(),
    'updatedAt': updatedAt,
    if (currentModule != null) 'currentModule': currentModule,
  };

  Map<String, Object?> toJson() => <String, Object?>{
    'restoreId': restoreId,
    'phase': phase,
    'mode': mode.wire,
    'planHash': planHash,
    'modules': modules.toList()..sort(),
    'applied': appliedCounts,
    'snapshotId': snapshot.snapshotId,
    'snapshotSha256': snapshot.sha256,
    'snapshotEntries': snapshot.entryCount,
    'snapshotCiphertext': base64Encode(snapshotCiphertext),
    'updatedAt': updatedAt,
    if (currentModule != null) 'currentModule': currentModule,
  };

  static RestoreJournalRecord? fromJson(Object? value) {
    if (value is! Map<Object?, Object?>) return null;
    final restoreId = value['restoreId'];
    final phase = value['phase'];
    final modeWire = value['mode'];
    final planHash = value['planHash'];
    final rawModules = value['modules'];
    final rawApplied = value['applied'];
    final snapshotId = value['snapshotId'];
    final snapshotSha = value['snapshotSha256'];
    final snapshotEntries = value['snapshotEntries'];
    final encodedCiphertext = value['snapshotCiphertext'];
    final updatedAt = value['updatedAt'];
    final mode = RestoreMode.fromWire(modeWire is String ? modeWire : null);
    final currentModule = value['currentModule'];
    if (restoreId is! String ||
        restoreId.isEmpty ||
        phase is! String ||
        mode == null ||
        planHash is! String ||
        rawModules is! List<Object?> ||
        rawApplied is! Map<Object?, Object?> ||
        snapshotId is! String ||
        snapshotSha is! String ||
        snapshotEntries is! int ||
        encodedCiphertext is! String ||
        updatedAt is! String ||
        (currentModule != null && currentModule is! String)) {
      return null;
    }
    try {
      final modules = <String>{
        for (final item in rawModules)
          if (item is String) item,
      };
      final applied = <String, int>{
        for (final entry in rawApplied.entries)
          if (entry.key is String && entry.value is int)
            entry.key as String: entry.value as int,
      };
      return RestoreJournalRecord(
        restoreId: restoreId,
        phase: phase,
        mode: mode,
        planHash: planHash,
        modules: modules,
        appliedCounts: applied,
        snapshot: SafetySnapshotSummary(
          snapshotId: snapshotId,
          entryCount: snapshotEntries,
          sha256: snapshotSha,
        ),
        snapshotCiphertext: Uint8List.fromList(base64Decode(encodedCiphertext)),
        updatedAt: updatedAt,
        currentModule: currentModule as String?,
      );
    } on FormatException {
      return null;
    }
  }

  @override
  String toString() => 'RestoreJournalRecord(${toSafeMap()})';
}

/// Durable journal storage. No filesystem or Hive access lives in this module.
abstract interface class RestoreJournalStore {
  Future<RestoreJournalRecord?> read();
  Future<void> write(RestoreJournalRecord record);
  Future<void> clear();
}

/// Fixture journal store. It retains an encoded copy, mirroring real storage.
class InMemoryRestoreJournalStore implements RestoreJournalStore {
  InMemoryRestoreJournalStore();

  String? _encoded;

  /// Encoded fixture representation, exposed only for storage-shape tests.
  String? get encoded => _encoded;

  @override
  Future<RestoreJournalRecord?> read() async {
    if (_encoded == null) return null;
    try {
      return RestoreJournalRecord.fromJson(jsonDecode(_encoded!));
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(RestoreJournalRecord record) async {
    _encoded = jsonEncode(record.toJson());
  }

  @override
  Future<void> clear() async {
    _encoded = null;
  }
}

/// Deterministic crash injection point. Production implementations are no-op.
abstract interface class RestoreCrashHook {
  Future<void> at(String point);
}

class NoOpRestoreCrashHook implements RestoreCrashHook {
  const NoOpRestoreCrashHook();

  @override
  Future<void> at(String point) async {}
}

/// Orchestrates preview, snapshot, journal, staged apply, verification and
/// commit or rollback. No destructive write occurs before the snapshot has
/// been verified and the journal intent persisted.
class RestoreManager {
  RestoreManager({
    required this.source,
    required this.target,
    required this.snapshots,
    required this.journal,
    required this.clock,
    RestoreCrashHook? crashHook,
  }) : crashHook = crashHook ?? const NoOpRestoreCrashHook();

  final RestoreSource source;
  final RestoreApplyTarget target;
  final SafetySnapshotService snapshots;
  final RestoreJournalStore journal;
  final DateTime Function() clock;
  final RestoreCrashHook crashHook;

  /// Builds a metadata-only preview. This method never writes user data.
  Future<RestorePlan> preview({
    required String restoreId,
    required RestoreMode mode,
    required Set<String> selection,
  }) async {
    final manifest = await source.readManifest();
    final modules = mode == RestoreMode.selective
        ? RestoreDependencies.expand(selection)
        : Set<String>.from(manifest.modules);
    final remoteRefs = await source.readRecords(modules);
    final local = await target.localHashes(modules);
    final media = <RestoreMediaRef>[];
    final mediaSeen = <String>{};
    for (final ref in source.mediaRefs(modules)) {
      final key = '$ref.module|${ref.sha256}';
      if (mediaSeen.add(key)) media.add(ref);
    }
    final paths = await target.canonicalPaths(modules);
    final estimated = await target.estimateSnapshotBytes(paths);
    return RestorePlanner().build(
      restoreId: restoreId,
      manifest: manifest,
      mode: mode,
      selection: selection,
      expectedSnapshotBytes: estimated,
      now: clock(),
      input: RestorePlanningInput(
        remoteRecords: remoteRefs,
        localHashes: local,
        media: media,
      ),
    );
  }

  /// Applies an already-previewed plan. Replace requires an exact `RESTORE`
  /// confirmation and an acknowledged preview; a wrong phrase returns before
  /// any snapshot or target write.
  Future<RestoreResult> apply({
    required RestorePlan plan,
    required RestoreKeyGate gate,
    required String typedConfirmation,
    required bool previewAcknowledged,
  }) async {
    if (plan.mode.isMirror) {
      final allowed = await gate.confirmReplace(
        typedConfirmation: typedConfirmation,
        previewAcknowledged: previewAcknowledged,
      );
      if (!allowed) {
        throw const SyncException(
          SyncErrorCodes.confirmationRequired,
          'Replace requires the typed RESTORE confirmation and preview.',
        );
      }
    }
    final paths = await target.canonicalPaths(plan.expandedModules);
    final snapshot = await snapshots.capture(
      snapshotId: plan.restoreId,
      canonicalPaths: paths,
    );
    final verification = await snapshots.verify(snapshot);
    if (!verification.valid) {
      throw SyncException(
        SyncErrorCodes.snapshotVerificationFailed,
        'Safety snapshot failed verification; no writes were performed.',
        details: <String, Object?>{'reason': verification.reasonCode},
      );
    }
    await _writeJournal(
      plan: plan,
      phase: RestoreJournalPhase.prepared,
      snapshot: snapshot,
      applied: const <String, int>{},
    );
    await crashHook.at('after_intent');

    final applied = <String>[];
    final rolledBack = <String>[];
    final counts = <String, int>{};
    final remoteRefs = await source.readRecords(plan.expandedModules);
    for (final modulePlan in plan.modules) {
      final module = modulePlan.module;
      await _writeJournal(
        plan: plan,
        phase: RestoreJournalPhase.applying,
        snapshot: snapshot,
        applied: counts,
        currentModule: module,
      );
      await crashHook.at('before_module:$module');
      try {
        final payload = await _buildModulePayload(
          modulePlan,
          remoteRefs[module] ?? const <String, RestoreRecordRef>{},
        );
        await target.applyModule(
          module: module,
          records: payload,
          actions: modulePlan.actions,
        );
        final moduleVerification = await target.verifyModule(
          module: module,
          plan: modulePlan,
        );
        if (!moduleVerification.valid) {
          await target.rollbackModule(module);
          rolledBack.add(module);
          continue;
        }
        final expectedWrites =
            modulePlan.inserts +
            modulePlan.updates +
            modulePlan.conflicts +
            modulePlan.mirrorDeletes;
        if (moduleVerification.verifiedCount != expectedWrites) {
          await target.rollbackModule(module);
          rolledBack.add(module);
          continue;
        }
        counts[module] = moduleVerification.verifiedCount;
        applied.add(module);
      } on Object {
        await target.rollbackModule(module);
        rolledBack.add(module);
      }
      await _writeJournal(
        plan: plan,
        phase: RestoreJournalPhase.verifying,
        snapshot: snapshot,
        applied: counts,
        currentModule: null,
      );
      await crashHook.at('after_module:$module');
    }

    final missing = <RestoreMissingMedia>[];
    var mediaApplied = 0;
    for (final ref in plan.media) {
      final bytes = await source.readMediaBytes(ref);
      if (bytes == null || _digest(bytes) != ref.sha256) {
        missing.add(
          RestoreMissingMedia(
            module: ref.module,
            sha256: ref.sha256,
            bytes: ref.bytes,
            ownerId: ref.ownerId,
          ),
        );
      } else {
        mediaApplied++;
      }
    }

    await _writeJournal(
      plan: plan,
      phase: RestoreJournalPhase.done,
      snapshot: snapshot,
      applied: counts,
    );
    await crashHook.at('after_commit');
    return RestoreResult(
      restoreId: plan.restoreId,
      mode: plan.mode,
      planHash: plan.planHash,
      snapshot: snapshot.summary,
      appliedModules: List<String>.unmodifiable(applied),
      rolledBackModules: List<String>.unmodifiable(rolledBack),
      missingMedia: List<RestoreMissingMedia>.unmodifiable(missing),
      mediaApplied: mediaApplied,
      committed: true,
    );
  }

  /// Startup recovery. Any non-terminal journal is rolled back from its
  /// encrypted snapshot so a killed process cannot leave a half-applied state.
  Future<RestoreRecoveryReport> recover() async {
    final record = await journal.read();
    if (record == null) {
      return const RestoreRecoveryReport(
        action: 'none',
        restoreId: null,
        phaseFound: null,
      );
    }
    if (record.phase == RestoreJournalPhase.done ||
        record.phase == RestoreJournalPhase.rolledBack) {
      return RestoreRecoveryReport(
        action: record.phase == RestoreJournalPhase.done ? 'committed' : 'none',
        restoreId: record.restoreId,
        phaseFound: record.phase,
      );
    }
    final snapshot = SafetySnapshot.forRecovery(
      snapshotId: record.snapshot.snapshotId,
      encryptedPayload: record.snapshotCiphertext,
      summary: record.snapshot,
    );
    final verified = await snapshots.verify(snapshot);
    if (!verified.valid) {
      return RestoreRecoveryReport(
        action: 'manual_intervention_required',
        restoreId: record.restoreId,
        phaseFound: record.phase,
        reasonCode: SyncErrorCodes.snapshotVerificationFailed,
      );
    }
    try {
      await snapshots.rollback(snapshot);
      await journal.write(
        RestoreJournalRecord(
          restoreId: record.restoreId,
          phase: RestoreJournalPhase.rolledBack,
          mode: record.mode,
          planHash: record.planHash,
          modules: record.modules,
          appliedCounts: const <String, int>{},
          snapshot: record.snapshot,
          snapshotCiphertext: record.snapshotCiphertext,
          updatedAt: SyncTime.iso(clock().toUtc()),
        ),
      );
      return RestoreRecoveryReport(
        action: 'rolled_back',
        restoreId: record.restoreId,
        phaseFound: record.phase,
      );
    } on SyncException catch (error) {
      return RestoreRecoveryReport(
        action: 'manual_intervention_required',
        restoreId: record.restoreId,
        phaseFound: record.phase,
        reasonCode: error.code,
      );
    }
  }

  Future<Map<String, Uint8List>> _buildModulePayload(
    RestoreModulePlan plan,
    Map<String, RestoreRecordRef> refs,
  ) async {
    final payload = <String, Uint8List>{};
    for (final entry in plan.actions.entries) {
      final action = entry.value;
      if (action == RestoreAction.noOp ||
          action == RestoreAction.keepLocalOnly ||
          action == RestoreAction.mirrorDelete) {
        continue;
      }
      // Conflict copies are keyed by `<id>|conflict-copy` in some adapters;
      // the remote id is always the prefix before that marker.
      final lookupId = entry.key.split('|').first;
      final ref = refs[lookupId];
      if (ref == null) continue;
      final bytes = await source.readRecordBytes(ref);
      if (bytes == null || _digest(bytes) != ref.hash) continue;
      payload[entry.key] = bytes;
    }
    return payload;
  }

  Future<void> _writeJournal({
    required RestorePlan plan,
    required String phase,
    required SafetySnapshot snapshot,
    required Map<String, int> applied,
    String? currentModule,
  }) async {
    await journal.write(
      RestoreJournalRecord(
        restoreId: plan.restoreId,
        phase: phase,
        mode: plan.mode,
        planHash: plan.planHash,
        modules: plan.expandedModules,
        appliedCounts: Map<String, int>.from(applied),
        snapshot: snapshot.summary,
        snapshotCiphertext: snapshot.encryptedPayload,
        updatedAt: SyncTime.iso(clock().toUtc()),
        currentModule: currentModule,
      ),
    );
  }
}

String _digest(List<int> bytes) =>
    Sha256.digestBytes(bytes)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();

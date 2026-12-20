/// Phase 3 — the only writer of the four sidecar boxes.
///
/// Responsibilities:
/// - namespaced metadata/index/idmap keys;
/// - write-ahead journal with bounded before/after snapshots;
/// - idempotent startup recovery (at-least-once + idempotent, never exactly
///   once — Hive has no cross-box transaction);
/// - bounded, resumable read-only reconcile/audit of user boxes.
///
/// Hard limits: user boxes are read-only here, no network, no encryption,
/// no canonical id rewriting.
library;

import 'hive_box_access.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';
import 'package:uuid/uuid.dart';

import 'identity/identity_audit.dart';
import 'identity/reconciliation_plan.dart';
import 'identity/reference_graph.dart';
import 'queue/sync_queue.dart';
import 'sync_boxes.dart';
import 'sync_diagnostics.dart';
import 'sync_models.dart';
import 'sync_status.dart';

final class SyncRepository {
  SyncRepository._();

  static final SyncRepository instance = SyncRepository._();

  static final Uuid _uuid = Uuid();

  /// Lazily created so the queue shares this single repository instance.
  late final SyncQueue queue = SyncQueue(this);

  static const int journalMaxKeys = JournalLimits.maxKeys;
  static const int journalMaxEntryBytes = JournalLimits.maxEntryBytes;
  static const int auditRetention = 3;

  // -------------------------------------------------------------------------
  // Keys
  // -------------------------------------------------------------------------

  /// Percent-encodes everything except `A-Z a-z 0-9 - _ .` so that ids
  /// containing `|`, `%`, newlines or surrogates cannot collide.
  static String encodeKeyPart(String value) {
    final bytes = utf8.encode(value);
    final out = StringBuffer();
    for (final byte in bytes) {
      final isSafe =
          (byte >= 0x30 && byte <= 0x39) ||
          (byte >= 0x41 && byte <= 0x5A) ||
          (byte >= 0x61 && byte <= 0x7A) ||
          byte == 0x2D ||
          byte == 0x5F ||
          byte == 0x2E;
      if (isSafe) {
        out.writeCharCode(byte);
      } else {
        out
          ..write('%')
          ..write(byte.toRadixString(16).toUpperCase().padLeft(2, '0'));
      }
    }
    return out.toString();
  }

  static String localKeyTag(Object key) =>
      key is int ? 'i:$key' : 's:${key.toString()}';

  /// Journal slot key for a user-box entry. Percent-encoded so no Hive key can
  /// collide with another slot key.
  static String userSlotKey(Object key) => encodeKeyPart(localKeyTag(key));

  static Object decodeUserSlotKey(String slotKey) {
    try {
      return SyncLocalKey.decode(Uri.decodeComponent(slotKey));
    } catch (_) {
      return slotKey;
    }
  }

  static String metaKey(String box, String canonicalId) =>
      'rec|${encodeKeyPart(box)}|${encodeKeyPart(canonicalId)}';

  static String indexKey(String box, String canonicalId) =>
      'idx|${encodeKeyPart(box)}|${encodeKeyPart(canonicalId)}';

  static String idMapKey(String box, Object localKey) =>
      'idmap|${encodeKeyPart(box)}|${encodeKeyPart(localKeyTag(localKey))}';

  static String moduleStatKey(String box) => 'stat|${encodeKeyPart(box)}';

  static String journalKey(String operationId) =>
      'jrn|${encodeKeyPart(operationId)}';

  static String dedupKey(String dedupHash) => 'dedup|$dedupHash';

  static String queueJobKey(int seq, String operationId) =>
      'job|${seq.toString().padLeft(16, '0')}|${encodeKeyPart(operationId)}';

  static String deviceKey(String deviceId) => 'dev|${encodeKeyPart(deviceId)}';

  static const String selfDeviceKey = 'self';
  static const String queueSeqKey = 'cfg|queueSeq';
  static const String queueStatKey = 'stat|queue';

  static String auditKey(String runId) =>
      'audit|identity|${encodeKeyPart(runId)}';

  static const String reconcileStateKey = 'cfg|reconcile';
  static const String reconcilePlanKeyPrefix = 'rcp|';

  // -------------------------------------------------------------------------
  // Lifecycle
  // -------------------------------------------------------------------------

  /// Opens the sidecars only when the flag file enables them, then runs the
  /// sidecar-only startup recovery. Never scans user boxes and never throws
  /// into `main()`.
  static Future<BootstrapReport> bootstrap({Directory? baseDir}) async {
    final enabled = await SyncBoxes.readFlag(baseDir: baseDir);
    if (!enabled) return const BootstrapReport(enabled: false);
    try {
      await SyncBoxes.openAll();
      final repo = instance;
      await repo.ensureSelfDevice();
      final recovery = await repo.recoverOnStartup();
      return BootstrapReport(enabled: true, opened: true, recovery: recovery);
    } catch (error) {
      return BootstrapReport(
        enabled: true,
        opened: SyncBoxes.isOpen,
        recovery: RecoveryReport(
          failed: 1,
          failures: [
            {'error': error.runtimeType.toString()},
          ],
        ),
      );
    }
  }

  static bool get isInitialized => SyncBoxes.isOpen;

  static const String _diagnosticKey = 'diag|last';

  /// শেষ sync ব্যর্থতার diagnostic সংরক্ষণ (best effort)। পর্দা আবার
  /// খুললেও কারণ দেখা যায়, copy করে পাঠানো যায়।
  Future<void> saveLastDiagnostic(SyncDiagnostic diagnostic) async {
    if (!SyncBoxes.isOpen || SyncBoxes.isReadOnly) return;
    try {
      await SyncBoxes.box(SyncBoxes.metadata)
          .put(_diagnosticKey, diagnostic.toMap());
    } on Object {
      // Diagnostic সংরক্ষণ ব্যর্থ হলে আসল error-ই মুখ্য।
    }
  }

  SyncDiagnostic? lastDiagnostic() {
    if (!SyncBoxes.isOpen) return SyncDiagnostics.last;
    return SyncDiagnostic.fromMap(
          SyncBoxes.box(SyncBoxes.metadata).get(_diagnosticKey),
        ) ??
        SyncDiagnostics.last;
  }

  Future<void> clearLastDiagnostic() async {
    SyncDiagnostics.clear();
    if (!SyncBoxes.isOpen || SyncBoxes.isReadOnly) return;
    try {
      await SyncBoxes.box(SyncBoxes.metadata).delete(_diagnosticKey);
    } on Object {
      // best effort
    }
  }

  void _requireWritable() {
    if (!SyncBoxes.isOpen) throw const SyncNotInitializedException();
    if (SyncBoxes.isReadOnly) {
      throw const SchemaIncompatibleException(
        SyncSchema.version + 1,
        SyncSchema.version,
      );
    }
  }

  void _requireOpen() {
    if (!SyncBoxes.isOpen) throw const SyncNotInitializedException();
  }

  /// A journal entry may only target a Phase 3 sidecar or a declared syncable
  /// user box. Everything else fails closed during recovery.
  static bool _isValidJournalTarget(JournalEntry entry) {
    if (entry.targetKind == 'sidecar') {
      return SyncBoxes.all.contains(entry.targetBox);
    }
    if (entry.targetKind == 'user' || entry.targetKind == 'model') {
      return SyncModules.syncableBoxes.contains(entry.targetBox) &&
          !SyncModules.localOnly.contains(entry.targetBox);
    }
    return false;
  }

  // -------------------------------------------------------------------------
  // Metadata reads
  // -------------------------------------------------------------------------

  RecordMeta? getMeta(String box, String canonicalId) {
    _requireOpen();
    final key = metaKey(box, canonicalId);
    final raw = SyncBoxes.box(SyncBoxes.metadata).get(key);
    if (raw == null) return null;
    if (raw is! Map) throw CorruptRecordException(key);
    final meta = RecordMeta.fromMap(raw);
    return meta;
  }

  Map<String, Object?>? getIndex(String box, String canonicalId) {
    _requireOpen();
    return readSidecarMap(SyncBoxes.metadata, indexKey(box, canonicalId));
  }

  String? resolveCanonicalId(String box, Object localKey) {
    _requireOpen();
    final raw = readSidecarMap(SyncBoxes.metadata, idMapKey(box, localKey));
    final id = raw?['canonicalId'];
    return id is String && id.isNotEmpty ? id : null;
  }

  ModuleMeta getModuleMeta(String box) {
    _requireOpen();
    final raw = readSidecarMap(SyncBoxes.metadata, moduleStatKey(box));
    if (raw == null) {
      return ModuleMeta(box: box, module: SyncModules.moduleForBox(box));
    }
    return ModuleMeta.fromMap(raw);
  }

  /// Bounded metadata listing, ordered by encoded key. `cursor` is the last
  /// key of the previous page (exclusive).
  List<RecordMeta> listMeta(String box, {String? cursor, int limit = 500}) {
    _requireOpen();
    final prefix = 'rec|${encodeKeyPart(box)}|';
    final keys = <String>[
      for (final key in SyncBoxes.box(SyncBoxes.metadata).keys)
        if (key is String && key.startsWith(prefix)) key,
    ]..sort();
    final out = <RecordMeta>[];
    for (final key in keys) {
      if (cursor != null && key.compareTo(cursor) <= 0) continue;
      final raw = SyncBoxes.box(SyncBoxes.metadata).get(key);
      if (raw is Map) out.add(RecordMeta.fromMap(raw));
      if (out.length >= limit) break;
    }
    return out;
  }

  // -------------------------------------------------------------------------
  // Metadata writes (journaled)
  // -------------------------------------------------------------------------

  Future<void> saveMeta(RecordMeta meta) async {
    _requireWritable();
    if (meta.canonicalId.isEmpty || meta.box.isEmpty) {
      throw ArgumentError('RecordMeta requires canonicalId and box');
    }
    final recKey = metaKey(meta.box, meta.canonicalId);
    final existingRaw = SyncBoxes.box(SyncBoxes.metadata).get(recKey);
    if (existingRaw != null) {
      if (existingRaw is! Map) throw CorruptRecordException(recKey);
      final existing = RecordMeta.fromMap(existingRaw);
      if (existing.isFutureSchema) {
        throw SchemaIncompatibleException(
          existing.schemaVersion,
          SyncSchema.version,
        );
      }
      // Byte-identical writes are no-ops (idempotency requirement).
      if (SyncCanonical.encode(existing.toMap()) ==
          SyncCanonical.encode(meta.toMap())) {
        return;
      }
    }
    await writeSidecar(
      targetBox: SyncBoxes.metadata,
      operationType: 'metaUpsert',
      canonicalRecordId: meta.canonicalId,
      after: {
        recKey: JournalSlot.of(meta.toMap()),
        indexKey(meta.box, meta.canonicalId): JournalSlot.of({
          'canonicalId': meta.canonicalId,
          'localKey': meta.localKey,
          'localKeyType': meta.localKey is int ? 'int' : 'string',
        }),
        idMapKey(meta.box, meta.localKey): JournalSlot.of({
          'canonicalId': meta.canonicalId,
          'idSource': meta.idSource,
        }),
      },
      expectedRev: meta.rev,
    );
  }

  Future<RecordMeta> updateMeta(
    String box,
    String canonicalId,
    RecordMeta Function(RecordMeta current) mutate, {
    int? expectedRev,
  }) async {
    _requireWritable();
    final existing = getMeta(box, canonicalId);
    if (existing == null) {
      throw SyncException(
        SyncErrorCodes.metadataMissing,
        'No metadata for $box/$canonicalId.',
      );
    }
    if (existing.isFutureSchema) {
      throw SchemaIncompatibleException(
        existing.schemaVersion,
        SyncSchema.version,
      );
    }
    if (expectedRev != null && existing.rev != expectedRev) {
      throw StaleMetadataException(expectedRev, existing.rev);
    }
    final updated = mutate(existing);
    if (updated.canonicalId != existing.canonicalId ||
        updated.box != existing.box ||
        updated.localKey != existing.localKey) {
      throw ArgumentError('mutate must not change identity fields');
    }
    await saveMeta(updated);
    return updated;
  }

  Future<RecordMeta> updateSyncState(
    String box,
    String canonicalId, {
    required SyncState from,
    required SyncState to,
    int? expectedRev,
  }) async {
    _requireWritable();
    final existing = getMeta(box, canonicalId);
    if (existing == null) {
      throw SyncException(
        SyncErrorCodes.metadataMissing,
        'No metadata for $box/$canonicalId.',
      );
    }
    if (existing.syncStatus != from) {
      throw InvalidStateTransitionException(
        syncStateToWire(existing.syncStatus),
        syncStateToWire(to),
      );
    }
    if (from == to) return existing;
    if (!canTransitionSyncState(from, to)) {
      throw InvalidStateTransitionException(
        syncStateToWire(from),
        syncStateToWire(to),
      );
    }
    return updateMeta(
      box,
      canonicalId,
      (current) => current.copyWith(
        syncStatus: to,
        observedAt: SyncTime.nowIso(),
        clearError: true,
      ),
      expectedRev: expectedRev,
    );
  }

  // -------------------------------------------------------------------------
  // Sidecar primitives (queue + tests use these; no direct box writes)
  // -------------------------------------------------------------------------

  Object? readSidecar(String box, String key) {
    _requireOpen();
    if (!SyncBoxes.all.contains(box)) {
      throw SyncException(
        SyncErrorCodes.forbiddenTarget,
        'Box "$box" is not a Phase 3 sidecar box.',
      );
    }
    return SyncBoxes.box(box).get(key);
  }

  Map<String, Object?>? readSidecarMap(String box, String key) {
    final raw = readSidecar(box, key);
    if (raw == null) return null;
    if (raw is! Map) throw CorruptRecordException(key);
    return {for (final entry in raw.entries) entry.key.toString(): entry.value};
  }

  List<String> sidecarKeys(String box, {String? prefix}) {
    _requireOpen();
    if (!SyncBoxes.all.contains(box)) {
      throw SyncException(
        SyncErrorCodes.forbiddenTarget,
        'Box "$box" is not a Phase 3 sidecar box.',
      );
    }
    final keys = <String>[
      for (final key in SyncBoxes.box(box).keys)
        if (key is String && (prefix == null || key.startsWith(prefix))) key,
    ]..sort();
    return keys;
  }

  /// Journaled write of sidecar key slots. Callers must pass complete values
  /// (bounded by [JournalLimits]); recovery can replay them.
  Future<void> writeSidecar({
    required String targetBox,
    required String operationType,
    required Map<String, JournalSlot> after,
    String? canonicalRecordId,
    int? expectedRev,
    Map<String, Object?> extras = const {},
  }) async {
    _requireWritable();
    if (!SyncBoxes.all.contains(targetBox)) {
      throw SyncException(
        SyncErrorCodes.forbiddenTarget,
        'Box "$targetBox" is not a Phase 3 sidecar box.',
      );
    }
    if (after.isEmpty) return;
    if (after.length > journalMaxKeys) {
      throw SyncException(
        SyncErrorCodes.payloadTooLarge,
        'Journaled write covers ${after.length} keys (limit $journalMaxKeys).',
      );
    }
    final before = <String, JournalSlot>{
      for (final key in after.keys) key: _readSlot(targetBox, key),
    };
    final now = SyncTime.nowIso();
    final entry = JournalEntry(
      operationId: _uuid.v4(),
      operationType: operationType,
      targetBox: targetBox,
      canonicalRecordId: canonicalRecordId,
      state: JournalState.prepared,
      before: before,
      after: after,
      createdAt: now,
      updatedAt: now,
      expectedRev: expectedRev,
      extras: extras,
    );
    final entryBytes = utf8.encode(SyncCanonical.encode(entry.toMap())).length;
    if (entryBytes > journalMaxEntryBytes) {
      throw PayloadTooLargeException(entryBytes, journalMaxEntryBytes);
    }
    final journalBox = SyncBoxes.box(SyncBoxes.metadata);
    await journalBox.put(journalKey(entry.operationId), entry.toMap());
    try {
      await _applySlots(targetBox, after);
    } catch (_) {
      // Do not mark terminal: startup recovery can still roll this forward.
      await _setJournalState(
        entry.operationId,
        JournalState.prepared,
        lastError: 'apply_failed',
      );
      throw PartialWriteException(entry.operationId);
    }
    if (!_slotsMatch(targetBox, after)) {
      await _setJournalState(
        entry.operationId,
        JournalState.prepared,
        lastError: 'verify_failed',
      );
      throw PartialWriteException(entry.operationId);
    }
    await _setJournalState(
      entry.operationId,
      JournalState.committed,
      completionState: 'committed',
    );
  }

  // -------------------------------------------------------------------------
  // Journal API (Doc 15 B4)
  // -------------------------------------------------------------------------
  /// Write-ahead intent for a **user box** write (Phase 4 reconciliation).
  ///
  /// Two record flavours are supported:
  /// * [JournalTargetKind.map] — the value is a Map and is journaled byte for
  ///   byte, exactly like a sidecar write;
  /// * [JournalTargetKind.model] — the value is a typed Hive model, so only the
  ///   `id` projection is journaled. That is enough to recover the remap
  ///   (commit/abort) without pretending a JSON copy round-trips an adapter.
  ///
  /// Never used by Phase 3 code paths.
  Future<JournalEntry> beginUserIntent({
    required String box,
    required String operationType,
    required Map<Object, Object?> afterValues,
    JournalTargetKind kind = JournalTargetKind.map,
    String? canonicalRecordId,
    Map<String, Object?> extras = const {},
  }) async {
    _requireWritable();
    if (SyncModules.localOnly.contains(box)) {
      throw SyncException(
        SyncErrorCodes.forbiddenTarget,
        'Box "$box" is excluded from sync; reconciliation refused.',
      );
    }
    if (!SyncModules.syncableBoxes.contains(box)) {
      throw SyncException(
        SyncErrorCodes.forbiddenTarget,
        'Box "$box" is not a syncable user box.',
      );
    }
    if (!Hive.isBoxOpen(box)) {
      throw SyncException(
        SyncErrorCodes.notInitialized,
        'Box "$box" is closed; a closed box cannot be journaled safely.',
      );
    }
    if (afterValues.isEmpty || afterValues.length > journalMaxKeys) {
      throw SyncException(
        SyncErrorCodes.payloadTooLarge,
        'User intent covers ${afterValues.length} keys (limit $journalMaxKeys).',
      );
    }
    final userBox = hiveUserBox(box);
    final after = <String, JournalSlot>{};
    final before = <String, JournalSlot>{};
    for (final entry in afterValues.entries) {
      final slotKey = userSlotKey(entry.key);
      final value = kind == JournalTargetKind.model
          ? {'id': SyncRecordIdentity.idOf(entry.value)}
          : entry.value;
      after[slotKey] = JournalSlot.of(value);
      final current = userBox.containsKey(entry.key)
          ? userBox.get(entry.key)
          : null;
      before[slotKey] = current == null
          ? JournalSlot.absent()
          : JournalSlot.of(
              kind == JournalTargetKind.model
                  ? {'id': SyncRecordIdentity.idOf(current)}
                  : current,
            );
    }
    final now = SyncTime.nowIso();
    final entry = JournalEntry(
      operationId: _uuid.v4(),
      operationType: operationType,
      targetBox: box,
      targetKind: kind.wire,
      canonicalRecordId: canonicalRecordId,
      state: JournalState.prepared,
      before: before,
      after: after,
      createdAt: now,
      updatedAt: now,
      extras: extras,
    );
    final bytes = utf8.encode(SyncCanonical.encode(entry.toMap())).length;
    if (bytes > journalMaxEntryBytes) {
      throw PayloadTooLargeException(bytes, journalMaxEntryBytes);
    }
    await SyncBoxes.box(SyncBoxes.metadata)
        .put(journalKey(entry.operationId), entry.toMap());
    return entry;
  }

  /// Applies a user intent that was begun with [beginUserIntent].
  ///
  /// Idempotent: a second call re-verifies and returns the committed entry.
  Future<JournalEntry> applyUserIntent(String operationId) async {
    _requireWritable();
    final entry = _readJournal(operationId);
    if (entry.isTerminal) return entry;
    if (entry.targetKind == 'sidecar') {
      throw const PlanMismatchException('journal entry is not a user intent');
    }
    try {
      await _applySlots(entry.targetBox, entry.after, kind: entry.targetKind);
    } catch (_) {
      return _setJournalState(
        operationId,
        JournalState.prepared,
        lastError: 'user_apply_failed',
      );
    }
    if (!_slotsMatch(entry.targetBox, entry.after, kind: entry.targetKind)) {
      return _setJournalState(
        operationId,
        JournalState.prepared,
        lastError: 'user_verify_failed',
      );
    }
    return _setJournalState(
      operationId,
      JournalState.committed,
      completionState: 'committed',
    );
  }

  Future<JournalEntry> beginIntent({
    required String operationType,
    required String targetBox,
    required Map<String, Object?> afterValues,
    String? canonicalRecordId,
    int? expectedRev,
  }) async {
    _requireWritable();
    if (!SyncBoxes.all.contains(targetBox)) {
      throw SyncException(
        SyncErrorCodes.forbiddenTarget,
        'Box "$targetBox" is not a Phase 3 sidecar box.',
      );
    }
    if (afterValues.length > journalMaxKeys) {
      throw SyncException(
        SyncErrorCodes.payloadTooLarge,
        'Intent covers ${afterValues.length} keys (limit $journalMaxKeys).',
      );
    }
    final after = <String, JournalSlot>{
      for (final entry in afterValues.entries)
        entry.key: JournalSlot.of(entry.value),
    };
    final now = SyncTime.nowIso();
    final entry = JournalEntry(
      operationId: _uuid.v4(),
      operationType: operationType,
      targetBox: targetBox,
      canonicalRecordId: canonicalRecordId,
      state: JournalState.prepared,
      before: {for (final key in after.keys) key: _readSlot(targetBox, key)},
      after: after,
      createdAt: now,
      updatedAt: now,
      expectedRev: expectedRev,
    );
    final bytes = utf8.encode(SyncCanonical.encode(entry.toMap())).length;
    if (bytes > journalMaxEntryBytes) {
      throw PayloadTooLargeException(bytes, journalMaxEntryBytes);
    }
    await SyncBoxes.box(SyncBoxes.metadata)
        .put(journalKey(entry.operationId), entry.toMap());
    return entry;
  }

  /// Applies a previously begun intent. Safe to call twice: the second call
  /// verifies and returns the committed entry.
  Future<JournalEntry> commitIntent(String operationId) async {
    _requireWritable();
    final entry = _readJournal(operationId);
    if (entry.isTerminal) return entry;
    await _applySlots(entry.targetBox, entry.after, kind: entry.targetKind);
    if (!_slotsMatch(entry.targetBox, entry.after, kind: entry.targetKind)) {
      return _setJournalState(
        operationId,
        JournalState.failed,
        lastError: 'verify_failed',
      );
    }
    return _setJournalState(
      operationId,
      JournalState.committed,
      completionState: 'committed',
    );
  }

  Future<JournalEntry> abortIntent(String operationId) async {
    _requireWritable();
    final entry = _readJournal(operationId);
    if (entry.isTerminal) return entry;
    return _setJournalState(
      operationId,
      JournalState.aborted,
      completionState: 'aborted',
    );
  }

  /// Reverts a committed operation by restoring its recorded `before` values.
  ///
  /// Phase 4 rollback path only. Idempotent: a second call is a no-op. Never
  /// deletes a user record that the journal does not prove it wrote, and never
  /// guesses an in-between state — an unverifiable revert throws
  /// [PartialWriteException] and leaves the journal untouched as evidence.
  Future<JournalEntry> revertJournal(String operationId) async {
    _requireWritable();
    final entry = _readJournal(operationId);
    if (entry.state == JournalState.aborted ||
        entry.state == JournalState.failed) {
      return entry;
    }
    if (!_isValidJournalTarget(entry)) {
      throw PlanMismatchException('journal $operationId has an invalid target');
    }
    if (entry.targetKind != 'sidecar' && !Hive.isBoxOpen(entry.targetBox)) {
      throw SyncException(
        SyncErrorCodes.notInitialized,
        'Box "${entry.targetBox}" is closed; cannot revert safely.',
      );
    }
    try {
      await _applySlots(entry.targetBox, entry.before, kind: entry.targetKind);
    } catch (_) {
      throw PartialWriteException(operationId);
    }
    if (!_slotsMatch(entry.targetBox, entry.before, kind: entry.targetKind)) {
      throw PartialWriteException(operationId);
    }
    return _setJournalState(
      operationId,
      JournalState.aborted,
      completionState: 'reverted',
    );
  }

  /// Startup recovery. Idempotent: terminal journal entries are never
  /// replayed, and a second call reports zero recovered operations.
  Future<RecoveryReport> recoverOnStartup() async {
    _requireOpen();
    if (SyncBoxes.isReadOnly) {
      return const RecoveryReport(readOnly: true);
    }
    final journalBox = SyncBoxes.box(SyncBoxes.metadata);
    final keys = sidecarKeys(SyncBoxes.metadata, prefix: 'jrn|');
    var scanned = 0;
    var committed = 0;
    var aborted = 0;
    var failed = 0;
    final failures = <Map<String, Object?>>[];
    for (final key in keys) {
      final raw = journalBox.get(key);
      JournalEntry entry;
      try {
        if (raw is! Map) throw const FormatException('journal not a map');
        entry = JournalEntry.fromMap(raw);
      } catch (_) {
        failed++;
        failures.add({'key': key, 'error': 'unreadable_journal'});
        continue;
      }
      if (entry.isTerminal) continue;
      scanned++;
      final outcome = await _recoverEntry(entry);
      if (outcome.state == JournalState.committed) {
        committed++;
      } else if (outcome.state == JournalState.aborted) {
        aborted++;
      } else {
        failed++;
        failures.add({
          'operationId': entry.operationId,
          'error': outcome.lastError ?? 'unresolved',
        });
      }
    }
    final requeued = (await queue.recover()).requeued;
    final pruned = await _pruneJournals();
    return RecoveryReport(
      scanned: scanned,
      committed: committed,
      aborted: aborted,
      failed: failed,
      requeued: requeued,
      prunedJournals: pruned,
      failures: failures,
    );
  }

  /// Repairs "metadata queued, queue missing" without a startup full scan.
  ///
  /// R2 (Doc 15 B4.4): a record claimed `queued` must never stay in that
  /// state without an active job, otherwise later code could believe an
  /// upload was scheduled. This is bounded and explicit (manual/periodic),
  /// not part of app launch.
  Future<int> repairQueuedWithoutJobs({int limit = 500}) async {
    _requireWritable();
    final jobs = await queue.activeJobSummary();
    final queuedIds = <String>{
      for (final entry in jobs.entries)
        if (entry.value > 0) entry.key,
    };
    var repaired = 0;
    for (final key in sidecarKeys(SyncBoxes.metadata, prefix: 'rec|')) {
      if (repaired >= limit) break;
      final raw = SyncBoxes.box(SyncBoxes.metadata).get(key);
      if (raw is! Map) continue;
      final meta = RecordMeta.fromMap(raw);
      if (meta.syncStatus != SyncState.queued) continue;
      if (queuedIds.contains(meta.canonicalId)) continue;
      await updateSyncState(
        meta.box,
        meta.canonicalId,
        from: SyncState.queued,
        to: SyncState.dirty,
        expectedRev: meta.rev,
      );
      repaired++;
    }
    return repaired;
  }

  // -------------------------------------------------------------------------
  // Read-only reconcile / audit (user boxes never written)
  // -------------------------------------------------------------------------

  /// Creates/updates metadata for records whose values can be hashed
  /// deterministically in Phase 3. Typed Hive models are recorded with
  /// `hashDeferred = true` (Phase 5 serialization will hash them); no
  /// unstable representation is ever hashed.
  Future<ReconcileReport> reconcileMetadata({
    List<String>? boxes,
    int maxRecords = 2000,
    Duration slice = const Duration(milliseconds: 20),
  }) async {
    _requireWritable();
    final targets = boxes ?? SyncModules.syncableBoxes;
    final skippedBoxes = <String>[];
    final scannedBoxes = <String>[];
    final cursors = <String, String?>{};
    final stopwatch = Stopwatch()..start();
    var scanned = 0;
    var created = 0;
    var updated = 0;
    var unchanged = 0;
    var duplicates = 0;
    var missingId = 0;
    var unsupported = 0;
    var hasMore = false;

    for (final boxName in targets) {
      if (!Hive.isBoxOpen(boxName)) {
        skippedBoxes.add(boxName);
        continue;
      }
      final userBox = hiveUserBox(boxName);
      final keys = userBox.keys.toList();
      scannedBoxes.add(boxName);
      // Resume after the last committed cursor when it still exists.
      final cursorTag = getModuleMeta(boxName).lastScanCursor;
      var startIndex = 0;
      if (cursorTag != null) {
        final index = keys.indexWhere(
          (key) => encodeKeyPart(localKeyTag(key)) == cursorTag,
        );
        if (index >= 0) startIndex = index + 1;
      }
      final seen = <String>{};
      var batch = 0;
      String? lastTag;
      for (var index = startIndex; index < keys.length; index++) {
        final localKey = keys[index];
        if (scanned >= maxRecords) {
          hasMore = true;
          if (lastTag != null) cursors[boxName] = lastTag;
          break;
        }
        lastTag = encodeKeyPart(localKeyTag(localKey));
        final raw = userBox.get(localKey);
        scanned++;
        batch++;
        if (batch >= 500 || stopwatch.elapsed >= slice) {
          batch = 0;
          stopwatch.reset();
          await Future<void>.delayed(Duration.zero);
        }
        final id = SyncRecordIdentity.idOf(raw);
        if (id == null) {
          missingId++;
          continue;
        }
        if (!seen.add(id)) {
          duplicates++;
          continue;
        }
        String? hash;
        var deferred = false;
        if (raw is Map) {
          try {
            hash = SyncCanonical.hash(raw);
          } on UnsupportedValueException {
            deferred = true;
            unsupported++;
          }
        } else {
          deferred = true;
        }
        final existing = getMeta(boxName, id);
        if (existing != null) {
          if (existing.localKey != localKey) {
            // Same id from a different Hive key: never overwrite the
            // existing owner's metadata. The audit reports the collision.
            duplicates++;
            continue;
          }
          if (existing.isFutureSchema) {
            unsupported++;
            continue;
          }
          if (existing.contentHash == null || hash == null) {
            unchanged++;
            continue;
          }
          if (existing.contentHash == hash) {
            unchanged++;
            continue;
          }
          await saveMeta(
            existing.copyWith(
              rev: existing.rev + 1,
              contentHash: hash,
              observedAt: SyncTime.nowIso(),
              syncStatus: SyncState.dirty,
              hashDeferred: deferred,
              clearError: true,
            ),
          );
          updated++;
        } else {
          await saveMeta(
            RecordMeta(
              canonicalId: id,
              box: boxName,
              module: SyncModules.moduleForBox(boxName),
              localKey: localKey,
              rev: 1,
              observedAt: SyncTime.nowIso(),
              createdAt: SyncRecordIdentity.createdAtIso(raw),
              contentHash: hash,
              syncStatus: hash == null ? SyncState.notSynced : SyncState.dirty,
              idSource: SyncRecordIdentity.idSourceOf(id),
              hashDeferred: deferred,
            ),
          );
          created++;
        }
      }
      if (hasMore) break;
    }
    final report = ReconcileReport(
      scanned: scanned,
      created: created,
      updated: updated,
      unchanged: unchanged,
      duplicatesSkipped: duplicates,
      missingId: missingId,
      skippedUnsupported: unsupported,
      skippedBoxes: skippedBoxes,
      hasMore: hasMore,
      nextCursors: cursors,
      durationMs: stopwatch.elapsedMilliseconds,
    );
    await _saveModuleMeta(scannedBoxes, report);
    return report;
  }

  /// Read-only: reports records without metadata. Creates nothing.
  Future<MissingMetaReport> detectMissingMetadata({
    List<String>? boxes,
    int maxRecords = 2000,
    int previewLimit = 200,
  }) async {
    _requireOpen();
    final targets = boxes ?? SyncModules.syncableBoxes;
    final counts = <String, int>{};
    final preview = <Map<String, String>>[];
    final skipped = <String>[];
    var total = 0;
    var scanned = 0;
    for (final boxName in targets) {
      if (!Hive.isBoxOpen(boxName)) {
        skipped.add(boxName);
        continue;
      }
      final userBox = hiveUserBox(boxName);
      final seen = <String>{};
      for (final localKey in userBox.keys) {
        if (scanned >= maxRecords) break;
        final raw = userBox.get(localKey);
        scanned++;
        final id = SyncRecordIdentity.idOf(raw);
        if (id == null || !seen.add(id)) continue;
        if (getMeta(boxName, id) != null) continue;
        total++;
        counts[boxName] = (counts[boxName] ?? 0) + 1;
        if (preview.length < previewLimit) {
          preview.add({
            'box': boxName,
            'canonicalId': id,
            'localKey': localKey.toString(),
          });
        }
      }
    }
    return MissingMetaReport(
      total: total,
      counts: counts,
      preview: preview,
      skippedBoxes: skipped,
    );
  }

  /// Read-only identity audit. Writes only the report into `sync_metadata`.
  Future<IdentityAuditReport> validateIdentity({
    List<String>? boxes,
    int batchSize = 500,
    Duration slice = const Duration(milliseconds: 20),
    bool persist = true,
  }) async {
    _requireOpen();
    final auditor = IdentityAuditor(
      keysOf: (boxName) => hiveUserBox(boxName).keys.toList(),
      valueOf: (boxName, key) => hiveUserBox(boxName).get(key),
      isBoxOpen: Hive.isBoxOpen,
      persistReport: persist ? _persistAuditReport : (_) async {},
    );
    return auditor.run(
      boxes: boxes ?? SyncModules.syncableBoxes,
      batchSize: batchSize,
      slice: slice,
    );
  }

  Future<IdentityAuditReport?> latestIdentityAudit() async {
    _requireOpen();
    final keys = sidecarKeys(SyncBoxes.metadata, prefix: 'audit|identity|');
    if (keys.isEmpty) return null;
    final raw = readSidecarMap(SyncBoxes.metadata, keys.last);
    if (raw == null) return null;
    return IdentityAuditReport.fromMap(raw);
  }

  // -------------------------------------------------------------------------
  // Phase 4 — plan / reference scan / run state (still no user-box writes)
  // -------------------------------------------------------------------------

  /// Read-only reference integrity scan over the declared relations.
  Future<ReferenceIntegrityReport> scanReferences({
    List<String>? boxes,
    int maxIssues = 2000,
  }) async {
    _requireOpen();
    final graph = ReferenceGraph(
      isBoxOpen: Hive.isBoxOpen,
      keysOf: (box) => hiveUserBox(box).keys.toList(),
      valueOf: (box, key) => hiveUserBox(box).get(key),
      maxIssues: maxIssues,
    );
    return graph.scan(boxes: boxes ?? SyncModules.syncableBoxes);
  }

  /// Builds a deterministic plan. Reads user boxes; writes nothing.
  Future<ReconcilePlan> buildReconcilePlan({
    IdentityAuditReport? audit,
    List<String>? boxes,
    bool assumeChildrenBelongToOwner = false,
    int maxEntries = 20000,
  }) async {
    _requireOpen();
    final report = audit ?? await _runIdentityAudit(boxes: boxes);
    final planner = ReconcilePlanner(
      audit: report,
      isBoxOpen: Hive.isBoxOpen,
      keysOf: (box) => hiveUserBox(box).keys.toList(),
      valueOf: (box, key) => hiveUserBox(box).get(key),
      maxEntries: maxEntries,
      assumeChildrenBelongToOwner: assumeChildrenBelongToOwner,
    );
    return planner.build();
  }

  /// Read-only audit helper shared by [buildReconcilePlan].
  Future<IdentityAuditReport> _runIdentityAudit({List<String>? boxes}) {
    final auditor = IdentityAuditor(
      keysOf: (box) => hiveUserBox(box).keys.toList(),
      valueOf: (box, key) => hiveUserBox(box).get(key),
      isBoxOpen: Hive.isBoxOpen,
      persistReport: (_) async {},
    );
    return auditor.run(boxes: boxes ?? SyncModules.syncableBoxes);
  }

  Map<String, Object?>? readReconcileState() =>
      readSidecarMap(SyncBoxes.metadata, reconcileStateKey);

  Future<void> writeReconcileState(Map<String, Object?> state) {
    return writeSidecar(
      targetBox: SyncBoxes.metadata,
      operationType: 'reconcileState',
      canonicalRecordId: state['runId']?.toString(),
      after: {reconcileStateKey: JournalSlot.of(state)},
    );
  }

  // -------------------------------------------------------------------------
  // Devices (schema only; self record is local)
  // -------------------------------------------------------------------------

  Future<DeviceRecord> ensureSelfDevice() async {
    _requireWritable();
    final deviceBox = SyncBoxes.box(SyncBoxes.devices);
    final selfRaw = deviceBox.get(selfDeviceKey);
    if (selfRaw is Map) {
      final id = selfRaw['deviceId'];
      if (id is String && id.isNotEmpty) {
        final raw = deviceBox.get(deviceKey(id));
        if (raw is Map) return DeviceRecord.fromMap(raw);
        final now = SyncTime.nowIso();
        final record = DeviceRecord(
          deviceId: id,
          deviceTag: _deviceTag(id),
          platform: Platform.operatingSystem,
          appVersion: 'unknown',
          firstSeenAt: now,
          lastSeenAt: now,
        );
        await writeSidecar(
          targetBox: SyncBoxes.devices,
          operationType: 'deviceEnroll',
          after: {deviceKey(id): JournalSlot.of(record.toMap())},
          canonicalRecordId: id,
        );
        return record;
      }
    }
    final id = _uuid.v4();
    final now = SyncTime.nowIso();
    final record = DeviceRecord(
      deviceId: id,
      deviceTag: _deviceTag(id),
      platform: Platform.operatingSystem,
      appVersion: 'unknown',
      firstSeenAt: now,
      lastSeenAt: now,
    );
    await writeSidecar(
      targetBox: SyncBoxes.devices,
      operationType: 'deviceEnroll',
      after: {
        selfDeviceKey: JournalSlot.of({'deviceId': id}),
        deviceKey(id): JournalSlot.of(record.toMap()),
      },
      canonicalRecordId: id,
    );
    return record;
  }

  DeviceRecord? readSelfDevice() {
    _requireOpen();
    final selfRaw = readSidecarMap(SyncBoxes.devices, selfDeviceKey);
    final id = selfRaw?['deviceId'];
    if (id is! String) return null;
    final raw = readSidecarMap(SyncBoxes.devices, deviceKey(id));
    return raw == null ? null : DeviceRecord.fromMap(raw);
  }

  String _deviceTag(String deviceId) =>
      SyncCanonical.hash({'deviceId': deviceId}).substring(0, 8);

  // -------------------------------------------------------------------------
  // Internals
  // -------------------------------------------------------------------------

  JournalSlot _readSlot(
    String targetBox,
    String key, {
    String kind = 'sidecar',
  }) {
    if (kind == 'sidecar') {
      final box = SyncBoxes.box(targetBox);
      if (!box.containsKey(key)) return JournalSlot.absent();
      final raw = box.get(key);
      if (raw == null) return JournalSlot.absent();
      return JournalSlot.of(raw);
    }
    // User box (map or model): slot keys are encoded Hive keys.
    if (!Hive.isBoxOpen(targetBox)) {
      throw SyncException(
        SyncErrorCodes.notInitialized,
        'Box "$targetBox" is closed; cannot read journal slot.',
      );
    }
    final box = hiveUserBox(targetBox);
    final localKey = decodeUserSlotKey(key);
    if (!box.containsKey(localKey)) return JournalSlot.absent();
    final raw = box.get(localKey);
    if (raw == null) return JournalSlot.absent();
    if (kind == 'model') {
      return JournalSlot.of({'id': SyncRecordIdentity.idOf(raw)});
    }
    return JournalSlot.of(raw);
  }

  JournalSlot? _readSlotSafe(
    String targetBox,
    String key, {
    String kind = 'sidecar',
  }) {
    try {
      return _readSlot(targetBox, key, kind: kind);
    } catch (_) {
      return null;
    }
  }

  Future<void> _applySlots(
    String targetBox,
    Map<String, JournalSlot> slots, {
    String kind = 'sidecar',
  }) async {
    if (kind == 'sidecar') {
      final box = SyncBoxes.box(targetBox);
      for (final entry in slots.entries) {
        if (entry.value.present) {
          await box.put(entry.key, entry.value.value);
        } else if (box.containsKey(entry.key)) {
          await box.delete(entry.key);
        }
      }
      return;
    }
    if (!Hive.isBoxOpen(targetBox)) {
      throw SyncException(
        SyncErrorCodes.notInitialized,
        'Box "$targetBox" is closed; refusing a journaled user write.',
      );
    }
    final box = hiveUserBox(targetBox);
    for (final entry in slots.entries) {
      final localKey = decodeUserSlotKey(entry.key);
      if (!entry.value.present) {
        if (box.containsKey(localKey)) await box.delete(localKey);
        continue;
      }
      if (kind == 'model') {
        final value = entry.value.value;
        final id = value is Map ? value['id'] : null;
        if (id is! String || id.isEmpty) {
          throw const UnsupportedValueException(
            'model journal slot has no id projection',
          );
        }
        await _writeModelId(box, localKey, id);
        continue;
      }
      await box.put(localKey, entry.value.value);
    }
  }

  Future<void> _writeModelId(
    Box<dynamic> box,
    Object localKey,
    String id,
  ) async {
    final raw = box.get(localKey);
    if (raw == null) {
      throw const UnsupportedValueException('typed model disappeared');
    }
    try {
      final dynamic model = raw;
      model.id = id;
      if (model is HiveObject) {
        await model.save();
      } else {
        await box.put(localKey, raw);
      }
    } catch (error) {
      throw UnsupportedValueException(
        'typed model id is not writable (${error.runtimeType})',
      );
    }
  }

  bool _slotsMatch(
    String targetBox,
    Map<String, JournalSlot> slots, {
    String kind = 'sidecar',
  }) {
    for (final entry in slots.entries) {
      final actual = _readSlotSafe(targetBox, entry.key, kind: kind);
      if (actual == null) return false;
      if (!entry.value.matches(actual.value, actualPresent: actual.present)) {
        return false;
      }
    }
    return true;
  }

  JournalEntry _readJournal(String operationId) {
    final raw = SyncBoxes.box(SyncBoxes.metadata).get(journalKey(operationId));
    if (raw is! Map) throw CorruptRecordException(operationId);
    return JournalEntry.fromMap(raw);
  }

  Future<JournalEntry> _setJournalState(
    String operationId,
    JournalState state, {
    String? lastError,
    String? completionState,
    int? attempts,
    int? crashCount,
  }) async {
    final current = _readJournal(operationId);
    final now = SyncTime.nowIso();
    final updated = current.copyWith(
      state: state,
      attempts: attempts,
      crashCount: crashCount,
      updatedAt: now,
      lastError: lastError,
      completionState:
          completionState ??
          (isTerminalJournalState(state) ? journalStateToWire(state) : null),
    );
    await SyncBoxes.box(SyncBoxes.metadata)
        .put(journalKey(operationId), updated.toMap());
    return updated;
  }

  Future<JournalEntry> _recoverEntry(JournalEntry entry) async {
    final attempts = entry.attempts + 1;
    final crashCount = entry.crashCount + 1;
    if (attempts > JournalLimits.maxAttempts) {
      return _setJournalState(
        entry.operationId,
        JournalState.failed,
        lastError: 'max_attempts',
        attempts: attempts,
        crashCount: crashCount,
      );
    }
    if (crashCount > JournalLimits.maxCrashRetries) {
      return _setJournalState(
        entry.operationId,
        JournalState.failed,
        lastError: 'crash_budget_exhausted',
        attempts: attempts,
        crashCount: crashCount,
      );
    }
    if (!_isValidJournalTarget(entry)) {
      return _setJournalState(
        entry.operationId,
        JournalState.failed,
        lastError: 'invalid_target',
        attempts: attempts,
        crashCount: crashCount,
      );
    }
    if (entry.targetKind != 'sidecar' && !Hive.isBoxOpen(entry.targetBox)) {
      // A closed user box cannot be verified or rolled forward. Fail closed and
      // keep the journal as evidence instead of guessing.
      return _setJournalState(
        entry.operationId,
        JournalState.failed,
        lastError: 'target_box_closed',
        attempts: attempts,
        crashCount: crashCount,
      );
    }
    // Persist the attempt before touching targets so a crash loop is bounded.
    await _setJournalState(
      entry.operationId,
      entry.state,
      attempts: attempts,
      crashCount: crashCount,
    );

    var allBefore = true;
    var allAfter = true;
    var unknown = false;
    for (final key in entry.targetKeys) {
      final actual = _readSlotSafe(
        entry.targetBox,
        key,
        kind: entry.targetKind,
      );
      if (actual == null) {
        unknown = true;
        break;
      }
      final before = entry.before[key] ?? JournalSlot.absent();
      final after = entry.after[key] ?? JournalSlot.absent();
      final matchesBefore = before.matches(
        actual.value,
        actualPresent: actual.present,
      );
      final matchesAfter = after.matches(
        actual.value,
        actualPresent: actual.present,
      );
      if (!matchesBefore) allBefore = false;
      if (!matchesAfter) allAfter = false;
      if (!matchesBefore && !matchesAfter) {
        unknown = true;
        break;
      }
    }
    if (unknown) {
      // Fail closed: never guess, never delete, keep evidence.
      return _setJournalState(
        entry.operationId,
        JournalState.failed,
        lastError: 'unknown_state',
        attempts: attempts,
        crashCount: crashCount,
      );
    }
    if (allAfter) {
      return _setJournalState(
        entry.operationId,
        JournalState.committed,
        completionState: 'committed',
        attempts: attempts,
        crashCount: crashCount,
      );
    }
    if (allBefore) {
      return _setJournalState(
        entry.operationId,
        JournalState.aborted,
        completionState: 'aborted',
        attempts: attempts,
        crashCount: crashCount,
      );
    }
    // Partial write where every key is a known before/after value: roll
    // forward from the recorded after snapshot. Bounded and idempotent.
    try {
      await _applySlots(entry.targetBox, entry.after, kind: entry.targetKind);
    } catch (_) {
      return _setJournalState(
        entry.operationId,
        JournalState.failed,
        lastError: 'recovery_apply_failed',
        attempts: attempts,
        crashCount: crashCount,
      );
    }
    if (!_slotsMatch(entry.targetBox, entry.after, kind: entry.targetKind)) {
      return _setJournalState(
        entry.operationId,
        JournalState.failed,
        lastError: 'recovery_verify_failed',
        attempts: attempts,
        crashCount: crashCount,
      );
    }
    return _setJournalState(
      entry.operationId,
      JournalState.committed,
      completionState: 'committed',
      attempts: attempts,
      crashCount: crashCount,
    );
  }

  Future<int> _pruneJournals() async {
    final journalBox = SyncBoxes.box(SyncBoxes.metadata);
    final keys = sidecarKeys(SyncBoxes.metadata, prefix: 'jrn|');
    final committed = <MapEntry<String, JournalEntry>>[];
    final aborted = <MapEntry<String, JournalEntry>>[];
    final now = DateTime.now().toUtc();
    for (final key in keys) {
      final raw = journalBox.get(key);
      if (raw is! Map) continue;
      JournalEntry entry;
      try {
        entry = JournalEntry.fromMap(raw);
      } catch (_) {
        continue;
      }
      if (entry.state == JournalState.committed) {
        committed.add(MapEntry(key, entry));
      } else if (entry.state == JournalState.aborted) {
        aborted.add(MapEntry(key, entry));
      }
    }
    var pruned = 0;
    if (committed.length > JournalLimits.committedKeep) {
      committed.sort((a, b) => a.value.createdAt.compareTo(b.value.createdAt));
      final remove = committed.length - JournalLimits.committedKeep;
      for (var i = 0; i < remove; i++) {
        await journalBox.delete(committed[i].key);
        pruned++;
      }
    }
    for (final entry in aborted) {
      final created = DateTime.tryParse(entry.value.createdAt);
      if (created == null) continue;
      if (now.difference(created.toUtc()) > JournalLimits.abortedRetention) {
        await journalBox.delete(entry.key);
        pruned++;
      }
    }
    return pruned;
  }

  Future<void> _persistAuditReport(IdentityAuditReport report) async {
    _requireWritable();
    await writeSidecar(
      targetBox: SyncBoxes.metadata,
      operationType: 'auditWrite',
      canonicalRecordId: report.runId,
      after: {auditKey(report.runId): JournalSlot.of(report.toMap())},
    );
    final keys = sidecarKeys(SyncBoxes.metadata, prefix: 'audit|identity|');
    if (keys.length <= auditRetention) return;
    for (final key in keys.take(keys.length - auditRetention)) {
      await SyncBoxes.box(SyncBoxes.metadata).delete(key);
    }
  }

  Future<void> _saveModuleMeta(
    List<String> boxes,
    ReconcileReport report,
  ) async {
    final now = SyncTime.nowIso();
    final slots = <String, JournalSlot>{};
    for (final boxName in boxes) {
      if (!Hive.isBoxOpen(boxName)) continue;
      final existing = getModuleMeta(boxName);
      final cursor = report.nextCursors[boxName];
      final updated = existing.copyWith(
        recordCount: hiveUserBox(boxName).length,
        lastScanAt: now,
        scanState: cursor == null ? 'idle' : 'paused',
        lastScanCursor: cursor,
        clearCursor: cursor == null,
      );
      slots[moduleStatKey(boxName)] = JournalSlot.of(updated.toMap());
    }
    final entries = slots.entries.toList();
    for (var i = 0; i < entries.length; i += 8) {
      await writeSidecar(
        targetBox: SyncBoxes.metadata,
        operationType: 'moduleStat',
        after: {
          for (final entry in entries.skip(i).take(8)) entry.key: entry.value,
        },
      );
    }
  }

  String auditRunId() =>
      '${DateTime.now().toUtc().millisecondsSinceEpoch.toString().padLeft(16, '0')}_${_uuid.v4()}';
}

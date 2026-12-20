/// Phase 3 — adapter-free sync models and deterministic codecs.
///
/// All sidecar values are plain `Map<String, Object?>` trees. No Hive
/// `TypeAdapter` is registered, so existing models/adapters stay untouched.
/// Unknown fields read from disk are preserved in [_raw] and re-emitted on
/// write, which keeps forward compatibility without migrations.
library;

import 'dart:convert';

import 'package:lifeos/services/hash.dart';

import 'sync_status.dart';

/// Sidecar schema versions. Bump only with an explicit migration phase.
abstract final class SyncSchema {
  static const int version = 1;
  static const int maxValueBytes = 65536;
  static const int maxDepth = 8;

  static const String boxMetaKey = 'meta|schema';
  static const String foundationConfigKey = 'cfg|foundation';
}

/// Deterministic, bounded, JSON-safe value normalization + hashing.
///
/// Rules (Phase 3):
/// - only null, bool, finite num, String, List, and String-keyed Map;
/// - DateTime / Uint8List / typed models / NaN / Infinity are rejected —
///   they are never silently stringified;
/// - max 8 levels deep and max 64 KiB canonical UTF-8;
/// - map keys are sorted, so equal values produce equal hashes.
abstract final class SyncCanonical {
  static Object? normalize(Object? value, [int depth = 0]) {
    if (depth > SyncSchema.maxDepth) {
      throw const UnsupportedValueException('nesting deeper than 8 levels');
    }
    if (value == null) return null;
    if (value is bool || value is String) return value;
    if (value is int) return value;
    if (value is double) {
      if (!value.isFinite) {
        throw const UnsupportedValueException('non-finite double');
      }
      return value;
    }
    if (value is List) {
      if (value.length > 4096) {
        throw const UnsupportedValueException('list too large');
      }
      return <Object?>[for (final item in value) normalize(item, depth + 1)];
    }
    if (value is Map) {
      if (value.length > 1024) {
        throw const UnsupportedValueException('map too large');
      }
      final out = <String, Object?>{};
      for (final entry in value.entries) {
        final key = entry.key;
        if (key is! String) {
          throw const UnsupportedValueException('non-string map key');
        }
        out[key] = normalize(entry.value, depth + 1);
      }
      return out;
    }
    throw UnsupportedValueException('unsupported type ${value.runtimeType}');
  }

  /// Canonical JSON: sorted keys, no whitespace, UTF-8 bounded.
  static String encode(Object? value) {
    final normalized = normalize(value);
    final buffer = StringBuffer();
    _write(normalized, buffer);
    final text = buffer.toString();
    final bytes = utf8.encode(text).length;
    if (bytes > SyncSchema.maxValueBytes) {
      throw PayloadTooLargeException(bytes, SyncSchema.maxValueBytes);
    }
    return text;
  }

  static String hash(Object? value) => Sha256.hashHex(encode(value));

  static void _write(Object? value, StringBuffer out) {
    if (value == null) {
      out.write('null');
      return;
    }
    if (value is bool || value is int || value is double) {
      out.write(value.toString());
      return;
    }
    if (value is String) {
      out.write(jsonEncode(value));
      return;
    }
    if (value is List) {
      out.write('[');
      for (var i = 0; i < value.length; i++) {
        if (i > 0) out.write(',');
        _write(value[i], out);
      }
      out.write(']');
      return;
    }
    if (value is Map<String, Object?>) {
      final keys = value.keys.toList()..sort();
      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        out.write(jsonEncode(keys[i]));
        out.write(':');
        _write(value[keys[i]], out);
      }
      out.write('}');
      return;
    }
    throw UnsupportedValueException(
      'unsupported normalized type ${value.runtimeType}',
    );
  }
}

/// Job types. Phase 3 enqueues only the `phase3` subset and never touches
/// the network; the remaining names are reserved for later phases so a
/// persisted job from a newer build fails closed instead of being guessed.
abstract final class SyncJobTypes {
  static const String journalReplay = 'journalReplay';
  static const String metadataReconcile = 'metadataReconcile';
  static const String identityAudit = 'identityAudit';
  static const String queueCompact = 'queueCompact';
  static const String metadataBackfill = 'metadataBackfill';

  static const Set<String> phase3 = {
    journalReplay,
    metadataReconcile,
    identityAudit,
    queueCompact,
    metadataBackfill,
  };

  static const Set<String> known = {
    journalReplay,
    metadataReconcile,
    identityAudit,
    queueCompact,
    metadataBackfill,
    'recordUpsert',
    'recordDelete',
    'mediaUpload',
    'mediaDownload',
    'mediaMigrate',
    'manifestRefresh',
    'restoreApply',
  };

  static bool isKnown(String type) => known.contains(type);
  static bool isPhase3(String type) => phase3.contains(type);

  static int priorityOf(String type) => switch (type) {
    journalReplay => 0,
    metadataReconcile || metadataBackfill => 1,
    identityAudit => 2,
    queueCompact => 3,
    _ => 4,
  };
}

/// Box → logical module mapping (Doc 03 §5). Phase 5 replaces this with the
/// full `ModuleRegistry`; Phase 3 only needs a stable label.
abstract final class SyncModules {
  static const Map<String, String> boxModules = {
    'expenses': 'money',
    'money_settings': 'money',
    'debts': 'money',
    'prices': 'money',
    'market_items': 'money',
    'shopping_list': 'money',
    'inventory': 'money',
    'tasks': 'tasks',
    'task_profiles': 'tasks',
    'task_covers': 'tasks',
    'task_templates': 'tasks',
    'task_filters': 'tasks',
    'task_versions': 'tasks',
    'task_trash': 'tasks',
    'task_lists': 'tasks',
    'goals': 'tasks',
    'projects': 'tasks',
    'focus_sessions': 'tasks',
    'activity_events': 'tasks',
    'ai_plan_drafts': 'tasks',
    'reminder_records': 'tasks',
    'notes': 'notes',
    'note_meta': 'notes',
    'notes_media': 'notes',
    'notes_versions': 'notes',
    'ai_trees': 'notes',
    'bazar': 'notes',
    'habits': 'habits',
    'inbox': 'inbox',
    'deen_settings': 'deen_personal',
    'salah_log': 'deen_personal',
    'amal_log': 'deen_personal',
    'amal_routines': 'deen_personal',
    'tasbih_session': 'deen_personal',
    'deen_meta': 'deen_personal',
    'memorization': 'deen_personal',
    'deen_arabic': 'deen_personal',
    'deen_review': 'deen_personal',
    'collection_categories': 'collections',
    'collection_items': 'collections',
    'collection_templates': 'collections',
    'collection_meta': 'collections',
    'settings': 'settings',
    'qr_history': 'history',
    'nova_history': 'history',
    'life_tools': 'life_tools',
  };

  /// Hard exclusions (Doc 03 §5.1). Never scanned by Phase 3.
  static const Set<String> localOnly = {
    'clipboard',
    'content_data',
    'content_meta',
    'learned_fixes',
  };

  static const List<String> syncableBoxes = [
    'expenses',
    'money_settings',
    'debts',
    'prices',
    'market_items',
    'shopping_list',
    'inventory',
    'tasks',
    'task_profiles',
    'task_covers',
    'task_templates',
    'task_filters',
    'task_versions',
    'task_trash',
    'task_lists',
    'goals',
    'projects',
    'focus_sessions',
    'activity_events',
    'ai_plan_drafts',
    'reminder_records',
    'notes',
    'note_meta',
    'notes_media',
    'notes_versions',
    'ai_trees',
    'bazar',
    'habits',
    'inbox',
    'deen_settings',
    'salah_log',
    'amal_log',
    'amal_routines',
    'tasbih_session',
    'deen_meta',
    'memorization',
    'deen_arabic',
    'deen_review',
    'collection_categories',
    'collection_items',
    'collection_templates',
    'collection_meta',
    'settings',
    'qr_history',
    'nova_history',
    'life_tools',
  ];

  static String moduleForBox(String box) => boxModules[box] ?? box;
  static bool isSyncable(String box) =>
      boxModules.containsKey(box) && !localOnly.contains(box);
}

/// UTC ISO-8601 helpers (matches Doc 03 §6; no local offsets).
abstract final class SyncTime {
  static String nowIso() => DateTime.now().toUtc().toIso8601String();
  static String iso(DateTime value) => value.toUtc().toIso8601String();
}

/// Stable Hive-key tagging. Used by reconciliation plans and journals so an
/// `int` key (`3`) and a string key (`"3"`) can never be confused.
abstract final class SyncLocalKey {
  static String tag(Object key) => key is int ? 'i:$key' : 's:$key';

  static Object decode(String tag) {
    if (tag.startsWith('i:')) {
      final parsed = int.tryParse(tag.substring(2));
      if (parsed != null) return parsed;
    }
    return tag.startsWith('s:') ? tag.substring(2) : tag;
  }
}

/// Identity extraction that never writes and never assumes a model type.
abstract final class SyncRecordIdentity {
  static final RegExp _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  static final RegExp _millis = RegExp(r'^\d{10,}$');

  /// Reads `id` from a Map or from a typed model via dynamic access inside a
  /// guard. Returns `null` when absent, empty, or unreadable.
  static String? idOf(Object? raw) {
    if (raw is Map) {
      final id = raw['id'];
      return id is String && id.trim().isNotEmpty ? id : null;
    }
    try {
      final dynamic model = raw;
      final id = model.id;
      return id is String && id.trim().isNotEmpty ? id : null;
    } catch (_) {
      return null;
    }
  }

  /// Reads `createdAt` for deterministic owner proposals. Returns `null` when
  /// unavailable; callers must not invent a timestamp.
  static DateTime? createdAtOf(Object? raw) {
    Object? value;
    if (raw is Map) {
      value = raw['createdAt'];
    } else {
      try {
        final dynamic model = raw;
        value = model.createdAt;
      } catch (_) {
        return null;
      }
    }
    return _asUtc(value);
  }

  static String? createdAtIso(Object? raw) {
    final date = createdAtOf(raw);
    return date == null ? null : SyncTime.iso(date);
  }

  static String idSourceOf(String id) {
    if (_uuid.hasMatch(id)) return 'uuid';
    if (_millis.hasMatch(id)) return 'legacy-millis';
    return 'synthetic';
  }

  static bool looksLikeUuid(String id) => _uuid.hasMatch(id);
  static bool looksLikeMillis(String id) => _millis.hasMatch(id);

  /// True when this value's `id` can be assigned in place.
  ///
  /// The probe writes the **current** id back, so a writable model is left
  /// unchanged and a `final` field throws before anything is modified. Maps are
  /// always writable (reconciliation builds a new map). Models without an id
  /// return `false`: assigning a missing id to a typed model is refused.
  static bool canWriteId(Object? raw) {
    final id = idOf(raw);
    if (id == null) return false;
    if (raw is Map) return true;
    try {
      final dynamic model = raw;
      model.id = id;
      return true;
    } catch (_) {
      return false;
    }
  }

  static DateTime? _asUtc(Object? value) {
    if (value is DateTime) return value.toUtc();
    if (value is int) {
      if (value < 100000000000) return null;
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
    }
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      return parsed?.toUtc();
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Record metadata
// ---------------------------------------------------------------------------

/// Per-record sidecar metadata (`rec|<box>|<canonicalId>` value).
///
/// `contentHash` is `null` when the source value type cannot be hashed
/// deterministically in Phase 3 (typed Hive models are serialized in
/// Phase 5). Such records carry `hashDeferred = true` and never claim
/// `synced`.
class RecordMeta {
  RecordMeta({
    required this.canonicalId,
    required this.box,
    required this.module,
    required this.localKey,
    required this.rev,
    required this.observedAt,
    this.createdAt,
    this.contentHash,
    this.syncStatus = SyncState.dirty,
    this.deviceId,
    this.entityUpdatedAt,
    this.lastSyncedRev,
    this.lastSyncedHash,
    this.baseHash,
    this.versionVector = const {},
    this.baseFieldHashes = const {},
    this.deleted = false,
    this.deletedAt,
    this.gcBlocked = false,
    this.lastError,
    this.lastSyncedAt,
    this.reconcileRunId,
    this.idSource,
    this.hashDeferred = false,
    this.schemaVersion = SyncSchema.version,
    Map<String, Object?>? extras,
  }) : _extras = extras ?? const {},
       _raw = null;

  RecordMeta._fromRaw(Map<String, Object?> raw, this._raw)
    : _extras = raw,
      canonicalId = _str(raw['canonicalId']) ?? '',
      box = _str(raw['box']) ?? '',
      module = _str(raw['module']) ?? '',
      localKey = raw['localKey'] ?? '',
      rev = _int(raw['rev']) ?? 0,
      observedAt = _str(raw['observedAt']) ?? '',
      createdAt = _str(raw['createdAt']),
      contentHash = _str(raw['contentHash']),
      syncStatus =
          syncStateFromWire(_str(raw['syncStatus'])) ?? SyncState.error,
      deviceId = _str(raw['deviceId']),
      entityUpdatedAt = _str(raw['entityUpdatedAt']),
      lastSyncedRev = _int(raw['lastSyncedRev']),
      lastSyncedHash = _str(raw['lastSyncedHash']),
      baseHash = _str(raw['baseHash']),
      versionVector = _intMap(raw['versionVector']),
      baseFieldHashes = _stringMap(raw['baseFieldHashes']),
      deleted = raw['deleted'] == true,
      deletedAt = _str(raw['deletedAt']),
      gcBlocked = raw['gcBlocked'] == true,
      lastError = _str(raw['lastError']),
      lastSyncedAt = _str(raw['lastSyncedAt']),
      reconcileRunId = _str(raw['reconcileRunId']),
      idSource = _str(raw['idSource']),
      hashDeferred = raw['hashDeferred'] == true,
      schemaVersion = _int(raw['schemaVersion']) ?? SyncSchema.version;

  final String canonicalId;
  final String box;
  final String module;
  final Object localKey;
  final int rev;
  final String observedAt;
  final String? createdAt;
  final String? contentHash;
  final SyncState syncStatus;
  final String? deviceId;
  final String? entityUpdatedAt;
  final int? lastSyncedRev;
  final String? lastSyncedHash;
  final String? baseHash;
  final Map<String, int> versionVector;
  final Map<String, String> baseFieldHashes;
  final bool deleted;
  final String? deletedAt;
  final bool gcBlocked;
  final String? lastError;
  final String? lastSyncedAt;
  final String? reconcileRunId;
  final String? idSource;
  final bool hashDeferred;
  final int schemaVersion;
  final Map<String, Object?> _extras;

  /// Original stored map (unknown fields preserved on write).
  final Map<String, Object?>? _raw;

  bool get isFutureSchema => schemaVersion > SyncSchema.version;

  bool get isTombstone => deleted;

  static const Set<String> _knownFields = {
    'canonicalId',
    'box',
    'module',
    'localKey',
    'rev',
    'observedAt',
    'createdAt',
    'contentHash',
    'syncStatus',
    'deviceId',
    'entityUpdatedAt',
    'lastSyncedRev',
    'lastSyncedHash',
    'baseHash',
    'versionVector',
    'baseFieldHashes',
    'deleted',
    'deletedAt',
    'gcBlocked',
    'lastError',
    'lastSyncedAt',
    'reconcileRunId',
    'idSource',
    'hashDeferred',
    'schemaVersion',
  };

  factory RecordMeta.fromMap(Map<dynamic, dynamic> raw) {
    final map = _stringKeyed(raw);
    final meta = RecordMeta._fromRaw(map, map);
    if (meta.canonicalId.isEmpty || meta.box.isEmpty) {
      throw const FormatException('RecordMeta missing canonicalId/box');
    }
    return meta;
  }

  Map<String, Object?> toMap() {
    final out = <String, Object?>{
      for (final entry in (_raw ?? const <String, Object?>{}).entries)
        if (!_knownFields.contains(entry.key)) entry.key: entry.value,
      for (final entry in _extras.entries)
        if (!_knownFields.contains(entry.key)) entry.key: entry.value,
      'canonicalId': canonicalId,
      'box': box,
      'module': module,
      'localKey': localKey,
      'rev': rev,
      'observedAt': observedAt,
      'createdAt': createdAt,
      'contentHash': contentHash,
      'syncStatus': syncStateToWire(syncStatus),
      'deviceId': deviceId,
      'entityUpdatedAt': entityUpdatedAt,
      'lastSyncedRev': lastSyncedRev,
      'lastSyncedHash': lastSyncedHash,
      'baseHash': baseHash,
      'versionVector': versionVector,
      'baseFieldHashes': baseFieldHashes,
      'deleted': deleted,
      'deletedAt': deletedAt,
      'gcBlocked': gcBlocked,
      'lastError': lastError,
      'lastSyncedAt': lastSyncedAt,
      'reconcileRunId': reconcileRunId,
      'idSource': idSource,
      'hashDeferred': hashDeferred,
      'schemaVersion': schemaVersion,
    };
    return out;
  }

  RecordMeta copyWith({
    String? canonicalId,
    String? box,
    String? module,
    Object? localKey,
    int? rev,
    String? observedAt,
    String? createdAt,
    String? contentHash,
    SyncState? syncStatus,
    String? deviceId,
    String? entityUpdatedAt,
    int? lastSyncedRev,
    String? lastSyncedHash,
    String? baseHash,
    Map<String, int>? versionVector,
    Map<String, String>? baseFieldHashes,
    bool? deleted,
    String? deletedAt,
    bool? gcBlocked,
    String? lastError,
    bool clearError = false,
    String? lastSyncedAt,
    String? reconcileRunId,
    String? idSource,
    bool? hashDeferred,
    int? schemaVersion,
    Map<String, Object?>? extras,
  }) {
    return RecordMeta(
      canonicalId: canonicalId ?? this.canonicalId,
      box: box ?? this.box,
      module: module ?? this.module,
      localKey: localKey ?? this.localKey,
      rev: rev ?? this.rev,
      observedAt: observedAt ?? this.observedAt,
      createdAt: createdAt ?? this.createdAt,
      contentHash: contentHash ?? this.contentHash,
      syncStatus: syncStatus ?? this.syncStatus,
      deviceId: deviceId ?? this.deviceId,
      entityUpdatedAt: entityUpdatedAt ?? this.entityUpdatedAt,
      lastSyncedRev: lastSyncedRev ?? this.lastSyncedRev,
      lastSyncedHash: lastSyncedHash ?? this.lastSyncedHash,
      baseHash: baseHash ?? this.baseHash,
      versionVector: versionVector ?? this.versionVector,
      baseFieldHashes: baseFieldHashes ?? this.baseFieldHashes,
      deleted: deleted ?? this.deleted,
      deletedAt: deletedAt ?? this.deletedAt,
      gcBlocked: gcBlocked ?? this.gcBlocked,
      lastError: clearError ? null : (lastError ?? this.lastError),
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      reconcileRunId: reconcileRunId ?? this.reconcileRunId,
      idSource: idSource ?? this.idSource,
      hashDeferred: hashDeferred ?? this.hashDeferred,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      extras: extras ?? _extras,
    );
  }
}

/// `stat|<box>` module scan summary.
class ModuleMeta {
  ModuleMeta({
    required this.box,
    required this.module,
    this.recordCount = 0,
    this.lastScanCursor,
    this.lastScanAt,
    this.scanState = 'idle',
    this.schemaVersion = SyncSchema.version,
    Map<String, Object?>? extras,
  }) : _extras = extras ?? const {};

  final String box;
  final String module;
  final int recordCount;
  final String? lastScanCursor;
  final String? lastScanAt;
  final String scanState;
  final int schemaVersion;
  final Map<String, Object?> _extras;

  factory ModuleMeta.fromMap(Map<dynamic, dynamic> raw) {
    final map = _stringKeyed(raw);
    return ModuleMeta(
      box: _str(map['box']) ?? '',
      module: _str(map['module']) ?? '',
      recordCount: _int(map['recordCount']) ?? 0,
      lastScanCursor: _str(map['lastScanCursor']),
      lastScanAt: _str(map['lastScanAt']),
      scanState: _str(map['scanState']) ?? 'idle',
      schemaVersion: _int(map['schemaVersion']) ?? SyncSchema.version,
      extras: map,
    );
  }

  Map<String, Object?> toMap() => {
    ..._extras,
    'box': box,
    'module': module,
    'recordCount': recordCount,
    'lastScanCursor': lastScanCursor,
    'lastScanAt': lastScanAt,
    'scanState': scanState,
    'schemaVersion': schemaVersion,
  };

  ModuleMeta copyWith({
    int? recordCount,
    String? lastScanCursor,
    String? lastScanAt,
    String? scanState,
    bool clearCursor = false,
  }) => ModuleMeta(
    box: box,
    module: module,
    recordCount: recordCount ?? this.recordCount,
    lastScanCursor: clearCursor
        ? null
        : (lastScanCursor ?? this.lastScanCursor),
    lastScanAt: lastScanAt ?? this.lastScanAt,
    scanState: scanState ?? this.scanState,
    schemaVersion: schemaVersion,
    extras: _extras,
  );
}

// ---------------------------------------------------------------------------
// Journal
// ---------------------------------------------------------------------------

/// One journaled key slot: whether the key exists, its bounded value, and the
/// deterministic hash of that value.
///
/// Storing the bounded value (not only the hash) is what makes recovery able
/// to reconstruct an interrupted operation; the hash is the verification
/// anchor. Slots are limited to [SyncSchema.maxValueBytes] each and the whole
/// entry to [JournalLimits.maxEntryBytes].
class JournalSlot {
  const JournalSlot({required this.present, this.value, this.hash});

  final bool present;
  final Object? value;
  final String? hash;

  factory JournalSlot.absent() => const JournalSlot(present: false);

  factory JournalSlot.of(Object? value) {
    final normalized = SyncCanonical.normalize(value);
    return JournalSlot(
      present: true,
      value: normalized,
      hash: SyncCanonical.hash(normalized),
    );
  }

  factory JournalSlot.fromMap(Map<dynamic, dynamic> raw) {
    final map = _stringKeyed(raw);
    final present = map['present'] == true;
    if (!present) return JournalSlot.absent();
    final value = SyncCanonical.normalize(map['value']);
    final computed = SyncCanonical.hash(value);
    final stored = map['hash'];
    if (stored is String && stored.isNotEmpty && stored != computed) {
      // Corruption/tampering: never recover from a value that no longer
      // matches its recorded anchor.
      throw const FormatException('journal slot hash mismatch');
    }
    return JournalSlot(present: true, value: value, hash: computed);
  }

  Map<String, Object?> toMap() => {
    'present': present,
    'value': value,
    'hash': hash,
  };

  bool matches(Object? actual, {required bool actualPresent}) {
    if (!present) return !actualPresent;
    if (!actualPresent) return false;
    try {
      return SyncCanonical.hash(actual) == hash;
    } catch (_) {
      return false;
    }
  }
}

/// Journal limits (Doc 15 B4). The entry cap is sized so one 64 KiB queue
/// payload plus its before snapshot still fits; multi-key writes that would
/// exceed it are rejected fail-closed.
abstract final class JournalLimits {
  static const int maxEntryBytes = 262144;
  static const int maxKeys = 8;
  static const int maxAttempts = 5;
  static const int maxCrashRetries = 3;
  static const int committedKeep = 200;
  static const Duration abortedRetention = Duration(hours: 24);
}

/// Write-ahead intent (`jrn|<operationId>`). Terminal entries are immutable
/// audit records; non-terminal entries are replayed on startup.
class JournalEntry {
  JournalEntry({
    required this.operationId,
    required this.operationType,
    required this.targetBox,
    required this.state,
    required this.before,
    required this.after,
    required this.createdAt,
    required this.updatedAt,
    this.canonicalRecordId,
    this.targetKind = 'sidecar',
    this.attempts = 0,
    this.crashCount = 0,
    this.completionState,
    this.lastError,
    this.expectedRev,
    this.schemaVersion = SyncSchema.version,
    Map<String, Object?>? extras,
  }) : _extras = extras ?? const {};

  final String operationId;
  final String operationType;
  final String targetBox;

  /// `sidecar` (Phase 3) or `user` (Phase 4 record remap). Additive and
  /// backward compatible: entries written before Phase 4 have no field and
  /// default to `sidecar`.
  final String targetKind;
  final String? canonicalRecordId;
  final JournalState state;
  final int attempts;
  final int crashCount;
  final String createdAt;
  final String updatedAt;
  final String? completionState;
  final String? lastError;
  final int? expectedRev;
  final Map<String, JournalSlot> before;
  final Map<String, JournalSlot> after;
  final int schemaVersion;
  final Map<String, Object?> _extras;

  /// Extra journaled fields (e.g. `runId` for a reconciliation record).
  Map<String, Object?> get extras => Map.unmodifiable(_extras);

  bool get isTerminal => isTerminalJournalState(state);

  List<String> get targetKeys {
    final keys = <String>{...before.keys, ...after.keys}.toList()..sort();
    return keys;
  }

  factory JournalEntry.fromMap(Map<dynamic, dynamic> raw) {
    final map = _stringKeyed(raw);
    final state = journalStateFromWire(_str(map['state']));
    if (state == null) {
      throw const FormatException('JournalEntry has unknown state');
    }
    final opId = _str(map['operationId']);
    if (opId == null || opId.isEmpty) {
      throw const FormatException('JournalEntry missing operationId');
    }
    final schemaVersion = _int(map['schemaVersion']) ?? SyncSchema.version;
    if (schemaVersion > SyncSchema.version) {
      throw const FormatException('JournalEntry schema is newer');
    }
    return JournalEntry(
      operationId: opId,
      operationType: _str(map['operationType']) ?? 'unknown',
      targetBox: _str(map['targetBox']) ?? '',
      targetKind: _str(map['targetKind']) ?? 'sidecar',
      canonicalRecordId: _str(map['canonicalRecordId']),
      state: state,
      attempts: _int(map['attempts']) ?? 0,
      crashCount: _int(map['crashCount']) ?? 0,
      createdAt: _str(map['createdAt']) ?? '',
      updatedAt: _str(map['updatedAt']) ?? '',
      completionState: _str(map['completionState']),
      lastError: _str(map['lastError']),
      expectedRev: _int(map['expectedRev']),
      before: _slots(map['before']),
      after: _slots(map['after']),
      schemaVersion: schemaVersion,
      extras: map,
    );
  }

  Map<String, Object?> toMap() => {
    ..._extras,
    'operationId': operationId,
    'operationType': operationType,
    'targetBox': targetBox,
    'targetKind': targetKind,
    'canonicalRecordId': canonicalRecordId,
    'state': journalStateToWire(state),
    'attempts': attempts,
    'crashCount': crashCount,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'completionState': completionState,
    'lastError': lastError,
    'expectedRev': expectedRev,
    'targetKeys': targetKeys,
    'before': {
      for (final entry in before.entries) entry.key: entry.value.toMap(),
    },
    'after': {
      for (final entry in after.entries) entry.key: entry.value.toMap(),
    },
    'schemaVersion': schemaVersion,
  };

  JournalEntry copyWith({
    JournalState? state,
    int? attempts,
    int? crashCount,
    String? updatedAt,
    String? completionState,
    String? lastError,
    bool clearError = false,
  }) => JournalEntry(
    operationId: operationId,
    operationType: operationType,
    targetBox: targetBox,
    targetKind: targetKind,
    canonicalRecordId: canonicalRecordId,
    state: state ?? this.state,
    attempts: attempts ?? this.attempts,
    crashCount: crashCount ?? this.crashCount,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    completionState: completionState ?? this.completionState,
    lastError: clearError ? null : (lastError ?? this.lastError),
    expectedRev: expectedRev,
    before: before,
    after: after,
    schemaVersion: schemaVersion,
    extras: _extras,
  );
}

// ---------------------------------------------------------------------------
// Queue job
// ---------------------------------------------------------------------------

/// Persistent local queue job (`job|<seq>|<operationId>` value).
class QueueJob {
  QueueJob({
    required this.operationId,
    required this.seq,
    required this.type,
    required this.targetBox,
    required this.dedupKey,
    required this.payloadHash,
    required this.state,
    required this.createdAt,
    required this.updatedAt,
    this.canonicalId,
    this.priority = 1,
    this.payload = const {},
    this.attempts = 0,
    this.crashCount = 0,
    this.maxAttempts = JournalLimits.maxAttempts,
    this.notBefore,
    this.lastError,
    this.completedAt,
    this.journalOperationId,
    this.batchId,
    this.rerunRequested = false,
    this.schemaVersion = SyncSchema.version,
    Map<String, Object?>? extras,
  }) : _extras = extras ?? const {};

  final String operationId;
  final int seq;
  final String type;
  final String targetBox;
  final String? canonicalId;
  final String dedupKey;
  final String payloadHash;
  final Map<String, Object?> payload;
  final QueueState state;
  final int priority;
  final int attempts;
  final int crashCount;
  final int maxAttempts;
  final String createdAt;
  final String updatedAt;
  final String? notBefore;
  final String? lastError;
  final String? completedAt;
  final String? journalOperationId;
  final String? batchId;
  final bool rerunRequested;
  final int schemaVersion;
  final Map<String, Object?> _extras;

  bool get isActive => isActiveQueueState(state);

  factory QueueJob.fromMap(Map<dynamic, dynamic> raw) {
    final map = _stringKeyed(raw);
    final state = queueStateFromWire(_str(map['state']));
    final opId = _str(map['operationId']);
    final seq = _int(map['seq']);
    final schemaVersion = _int(map['schemaVersion']) ?? SyncSchema.version;
    if (state == null || opId == null || seq == null) {
      throw const FormatException('QueueJob missing fields');
    }
    if (schemaVersion > SyncSchema.version) {
      throw const FormatException('QueueJob schema is newer');
    }
    return QueueJob(
      operationId: opId,
      seq: seq,
      type: _str(map['type']) ?? 'unknown',
      targetBox: _str(map['targetBox']) ?? '',
      canonicalId: _str(map['canonicalId']),
      dedupKey: _str(map['dedupKey']) ?? '',
      payloadHash: _str(map['payloadHash']) ?? '',
      payload: _mapValue(map['payload']),
      state: state,
      priority: _int(map['priority']) ?? 1,
      attempts: _int(map['attempts']) ?? 0,
      crashCount: _int(map['crashCount']) ?? 0,
      maxAttempts: _int(map['maxAttempts']) ?? JournalLimits.maxAttempts,
      createdAt: _str(map['createdAt']) ?? '',
      updatedAt: _str(map['updatedAt']) ?? '',
      notBefore: _str(map['notBefore']),
      lastError: _str(map['lastError']),
      completedAt: _str(map['completedAt']),
      journalOperationId: _str(map['journalOperationId']),
      batchId: _str(map['batchId']),
      rerunRequested: map['rerunRequested'] == true,
      schemaVersion: schemaVersion,
      extras: map,
    );
  }

  Map<String, Object?> toMap() => {
    ..._extras,
    'operationId': operationId,
    'seq': seq,
    'type': type,
    'targetBox': targetBox,
    'canonicalId': canonicalId,
    'dedupKey': dedupKey,
    'payloadHash': payloadHash,
    'payload': payload,
    'state': queueStateToWire(state),
    'priority': priority,
    'attempts': attempts,
    'crashCount': crashCount,
    'maxAttempts': maxAttempts,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'notBefore': notBefore,
    'lastError': lastError,
    'completedAt': completedAt,
    'journalOperationId': journalOperationId,
    'batchId': batchId,
    'rerunRequested': rerunRequested,
    'schemaVersion': schemaVersion,
  };

  QueueJob copyWith({
    int? seq,
    QueueState? state,
    int? attempts,
    int? crashCount,
    String? updatedAt,
    String? notBefore,
    bool clearNotBefore = false,
    String? lastError,
    bool clearError = false,
    String? completedAt,
    String? journalOperationId,
    String? batchId,
    bool? rerunRequested,
  }) => QueueJob(
    operationId: operationId,
    seq: seq ?? this.seq,
    type: type,
    targetBox: targetBox,
    canonicalId: canonicalId,
    dedupKey: dedupKey,
    payloadHash: payloadHash,
    payload: payload,
    state: state ?? this.state,
    priority: priority,
    attempts: attempts ?? this.attempts,
    crashCount: crashCount ?? this.crashCount,
    maxAttempts: maxAttempts,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    notBefore: clearNotBefore ? null : (notBefore ?? this.notBefore),
    lastError: clearError ? null : (lastError ?? this.lastError),
    completedAt: completedAt ?? this.completedAt,
    journalOperationId: journalOperationId ?? this.journalOperationId,
    batchId: batchId ?? this.batchId,
    rerunRequested: rerunRequested ?? this.rerunRequested,
    schemaVersion: schemaVersion,
    extras: _extras,
  );
}

// ---------------------------------------------------------------------------
// Conflicts & devices (schema only in Phase 3)
// ---------------------------------------------------------------------------

class ConflictEntry {
  ConflictEntry({
    required this.conflictId,
    required this.box,
    required this.canonicalId,
    required this.localHash,
    required this.remoteHash,
    required this.conflictClass,
    required this.state,
    required this.createdAt,
    this.baseHash,
    this.resolvedAt,
    this.resolution,
    this.copyOf,
    this.schemaVersion = SyncSchema.version,
    Map<String, Object?>? extras,
  }) : _extras = extras ?? const {};

  final String conflictId;
  final String box;
  final String canonicalId;
  final String? localHash;
  final String? remoteHash;
  final String? baseHash;
  final String conflictClass;
  final String state;
  final String createdAt;
  final String? resolvedAt;
  final String? resolution;
  final String? copyOf;
  final int schemaVersion;
  final Map<String, Object?> _extras;

  factory ConflictEntry.fromMap(Map<dynamic, dynamic> raw) {
    final map = _stringKeyed(raw);
    return ConflictEntry(
      conflictId: _str(map['conflictId']) ?? '',
      box: _str(map['box']) ?? '',
      canonicalId: _str(map['canonicalId']) ?? '',
      localHash: _str(map['localHash']),
      remoteHash: _str(map['remoteHash']),
      baseHash: _str(map['baseHash']),
      conflictClass: _str(map['class']) ?? 'unknown',
      state: _str(map['state']) ?? 'open',
      createdAt: _str(map['createdAt']) ?? '',
      resolvedAt: _str(map['resolvedAt']),
      resolution: _str(map['resolution']),
      copyOf: _str(map['copyOf']),
      schemaVersion: _int(map['schemaVersion']) ?? SyncSchema.version,
      extras: map,
    );
  }

  Map<String, Object?> toMap() => {
    ..._extras,
    'conflictId': conflictId,
    'box': box,
    'canonicalId': canonicalId,
    'localHash': localHash,
    'remoteHash': remoteHash,
    'baseHash': baseHash,
    'class': conflictClass,
    'state': state,
    'createdAt': createdAt,
    'resolvedAt': resolvedAt,
    'resolution': resolution,
    'copyOf': copyOf,
    'schemaVersion': schemaVersion,
  };
}

class DeviceRecord {
  DeviceRecord({
    required this.deviceId,
    required this.deviceTag,
    required this.platform,
    required this.appVersion,
    required this.firstSeenAt,
    required this.lastSeenAt,
    this.deviceName,
    this.state = 'active',
    this.lastManifestGeneration,
    this.tombstoneAckGeneration,
    this.lastGcEpochSeen,
    this.enrollEpoch,
    this.revokedAt,
    this.revokedReason,
    this.reEnrolledAt,
    this.trustNote,
    this.schemaVersion = SyncSchema.version,
    Map<String, Object?>? extras,
  }) : _extras = extras ?? const {};

  final String deviceId;
  final String deviceTag;
  final String? deviceName;
  final String platform;
  final String appVersion;
  final String firstSeenAt;
  final String lastSeenAt;
  final String state;
  final int? lastManifestGeneration;
  final int? tombstoneAckGeneration;
  final int? lastGcEpochSeen;
  final int? enrollEpoch;
  final String? revokedAt;
  final String? revokedReason;
  final String? reEnrolledAt;
  final String? trustNote;
  final int schemaVersion;
  final Map<String, Object?> _extras;

  factory DeviceRecord.fromMap(Map<dynamic, dynamic> raw) {
    final map = _stringKeyed(raw);
    return DeviceRecord(
      deviceId: _str(map['deviceId']) ?? '',
      deviceTag: _str(map['deviceTag']) ?? '',
      deviceName: _str(map['deviceName']),
      platform: _str(map['platform']) ?? 'unknown',
      appVersion: _str(map['appVersion']) ?? 'unknown',
      firstSeenAt: _str(map['firstSeenAt']) ?? '',
      lastSeenAt: _str(map['lastSeenAt']) ?? '',
      state: _str(map['state']) ?? 'active',
      lastManifestGeneration: _int(map['lastManifestGeneration']),
      tombstoneAckGeneration: _int(map['tombstoneAckGeneration']),
      lastGcEpochSeen: _int(map['lastGcEpochSeen']),
      enrollEpoch: _int(map['enrollEpoch']),
      revokedAt: _str(map['revokedAt']),
      revokedReason: _str(map['revokedReason']),
      reEnrolledAt: _str(map['reEnrolledAt']),
      trustNote: _str(map['trustNote']),
      schemaVersion: _int(map['schemaVersion']) ?? SyncSchema.version,
      extras: map,
    );
  }

  Map<String, Object?> toMap() => {
    ..._extras,
    'deviceId': deviceId,
    'deviceTag': deviceTag,
    'deviceName': deviceName,
    'platform': platform,
    'appVersion': appVersion,
    'firstSeenAt': firstSeenAt,
    'lastSeenAt': lastSeenAt,
    'state': state,
    'lastManifestGeneration': lastManifestGeneration,
    'tombstoneAckGeneration': tombstoneAckGeneration,
    'lastGcEpochSeen': lastGcEpochSeen,
    'enrollEpoch': enrollEpoch,
    'revokedAt': revokedAt,
    'revokedReason': revokedReason,
    'reEnrolledAt': reEnrolledAt,
    'trustNote': trustNote,
    'schemaVersion': schemaVersion,
  };
}

// ---------------------------------------------------------------------------
// Reports
// ---------------------------------------------------------------------------

/// Result of `recoverOnStartup()`. `failed > 0` means evidence was preserved
/// for manual inspection; nothing is deleted automatically.
class RecoveryReport {
  const RecoveryReport({
    this.readOnly = false,
    this.scanned = 0,
    this.committed = 0,
    this.aborted = 0,
    this.failed = 0,
    this.requeued = 0,
    this.prunedJournals = 0,
    this.failures = const [],
  });

  final bool readOnly;
  final int scanned;
  final int committed;
  final int aborted;
  final int failed;
  final int requeued;
  final int prunedJournals;
  final List<Map<String, Object?>> failures;

  bool get ok => failed == 0;

  Map<String, Object?> toMap() => {
    'readOnly': readOnly,
    'scanned': scanned,
    'committed': committed,
    'aborted': aborted,
    'failed': failed,
    'requeued': requeued,
    'prunedJournals': prunedJournals,
    'failures': failures,
  };
}

class ReconcileReport {
  const ReconcileReport({
    this.scanned = 0,
    this.created = 0,
    this.updated = 0,
    this.unchanged = 0,
    this.duplicatesSkipped = 0,
    this.missingId = 0,
    this.skippedUnsupported = 0,
    this.skippedBoxes = const [],
    this.hasMore = false,
    this.nextCursors = const {},
    this.durationMs = 0,
  });

  final int scanned;
  final int created;
  final int updated;
  final int unchanged;
  final int duplicatesSkipped;
  final int missingId;
  final int skippedUnsupported;
  final List<String> skippedBoxes;
  final bool hasMore;
  final Map<String, String?> nextCursors;
  final int durationMs;

  Map<String, Object?> toMap() => {
    'scanned': scanned,
    'created': created,
    'updated': updated,
    'unchanged': unchanged,
    'duplicatesSkipped': duplicatesSkipped,
    'missingId': missingId,
    'skippedUnsupported': skippedUnsupported,
    'skippedBoxes': skippedBoxes,
    'hasMore': hasMore,
    'nextCursors': nextCursors,
    'durationMs': durationMs,
  };
}

class MissingMetaReport {
  const MissingMetaReport({
    this.total = 0,
    this.counts = const {},
    this.preview = const [],
    this.skippedBoxes = const [],
  });

  final int total;
  final Map<String, int> counts;
  final List<Map<String, String>> preview;
  final List<String> skippedBoxes;

  Map<String, Object?> toMap() => {
    'total': total,
    'counts': counts,
    'preview': preview,
    'skippedBoxes': skippedBoxes,
  };
}

class DuplicateIdGroup {
  const DuplicateIdGroup({
    required this.box,
    required this.canonicalId,
    required this.localKeys,
    required this.proposedOwnerKey,
    this.reason = 'duplicate',
  });

  final String box;
  final String canonicalId;
  final List<String> localKeys;
  final String proposedOwnerKey;
  final String reason;

  Map<String, Object?> toMap() => {
    'box': box,
    'canonicalId': canonicalId,
    'localKeys': localKeys,
    'proposedOwnerKey': proposedOwnerKey,
    'reason': reason,
  };

  factory DuplicateIdGroup.fromMap(Map<dynamic, dynamic> raw) {
    final map = _stringKeyed(raw);
    return DuplicateIdGroup(
      box: _str(map['box']) ?? '',
      canonicalId: _str(map['canonicalId']) ?? '',
      localKeys: [
        for (final key in (map['localKeys'] as List? ?? const []))
          key.toString(),
      ],
      proposedOwnerKey: _str(map['proposedOwnerKey']) ?? '',
      reason: _str(map['reason']) ?? 'duplicate',
    );
  }
}

/// Read-only identity audit (never rewrites ids or user records).
class IdentityAuditReport {
  const IdentityAuditReport({
    required this.runId,
    required this.startedAt,
    required this.finishedAt,
    required this.boxes,
    this.skippedBoxes = const [],
    this.totalRecords = 0,
    this.recordCounts = const {},
    this.duplicateGroups = const [],
    this.missingIdCounts = const {},
    this.uuidIdCount = 0,
    this.millisIdCount = 0,
    this.otherIdCount = 0,
    this.truncated = false,
    this.schemaVersion = SyncSchema.version,
  });

  final String runId;
  final String startedAt;
  final String finishedAt;
  final List<String> boxes;
  final List<String> skippedBoxes;
  final int totalRecords;
  final Map<String, int> recordCounts;
  final List<DuplicateIdGroup> duplicateGroups;
  final Map<String, int> missingIdCounts;
  final int uuidIdCount;
  final int millisIdCount;
  final int otherIdCount;
  final bool truncated;
  final int schemaVersion;

  int get duplicateGroupCount => duplicateGroups.length;
  int get missingIdTotal =>
      missingIdCounts.values.fold(0, (sum, value) => sum + value);

  Map<String, Object?> toMap() => {
    'runId': runId,
    'startedAt': startedAt,
    'finishedAt': finishedAt,
    'boxes': boxes,
    'skippedBoxes': skippedBoxes,
    'totalRecords': totalRecords,
    'recordCounts': recordCounts,
    'duplicateGroups': [for (final group in duplicateGroups) group.toMap()],
    'missingIdCounts': missingIdCounts,
    'uuidIdCount': uuidIdCount,
    'millisIdCount': millisIdCount,
    'otherIdCount': otherIdCount,
    'truncated': truncated,
    'schemaVersion': schemaVersion,
  };

  factory IdentityAuditReport.fromMap(Map<dynamic, dynamic> raw) {
    final map = _stringKeyed(raw);
    return IdentityAuditReport(
      runId: _str(map['runId']) ?? '',
      startedAt: _str(map['startedAt']) ?? '',
      finishedAt: _str(map['finishedAt']) ?? '',
      boxes: [
        for (final box in (map['boxes'] as List? ?? const [])) box.toString(),
      ],
      skippedBoxes: [
        for (final box in (map['skippedBoxes'] as List? ?? const []))
          box.toString(),
      ],
      totalRecords: _int(map['totalRecords']) ?? 0,
      recordCounts: _intMap(map['recordCounts']),
      duplicateGroups: [
        for (final group in (map['duplicateGroups'] as List? ?? const []))
          if (group is Map) DuplicateIdGroup.fromMap(group),
      ],
      missingIdCounts: _intMap(map['missingIdCounts']),
      uuidIdCount: _int(map['uuidIdCount']) ?? 0,
      millisIdCount: _int(map['millisIdCount']) ?? 0,
      otherIdCount: _int(map['otherIdCount']) ?? 0,
      truncated: map['truncated'] == true,
      schemaVersion: _int(map['schemaVersion']) ?? SyncSchema.version,
    );
  }
}

class BootstrapReport {
  const BootstrapReport({
    required this.enabled,
    this.opened = false,
    this.recovery,
  });

  final bool enabled;
  final bool opened;
  final RecoveryReport? recovery;

  Map<String, Object?> toMap() => {
    'enabled': enabled,
    'opened': opened,
    'recovery': recovery?.toMap(),
  };
}

// ---------------------------------------------------------------------------
// Small conversion helpers
// ---------------------------------------------------------------------------

Map<String, Object?> _stringKeyed(Map<dynamic, dynamic> raw) {
  final out = <String, Object?>{};
  for (final entry in raw.entries) {
    out[entry.key.toString()] = entry.value;
  }
  return out;
}

String? _str(Object? value) => value is String ? value : null;

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

Map<String, int> _intMap(Object? value) {
  if (value is! Map) return const {};
  final out = <String, int>{};
  for (final entry in value.entries) {
    final parsed = _int(entry.value);
    if (parsed != null) out[entry.key.toString()] = parsed;
  }
  return out;
}

Map<String, String> _stringMap(Object? value) {
  if (value is! Map) return const {};
  final out = <String, String>{};
  for (final entry in value.entries) {
    final parsed = _str(entry.value);
    if (parsed != null) out[entry.key.toString()] = parsed;
  }
  return out;
}

Map<String, Object?> _mapValue(Object? value) {
  if (value is! Map) return const {};
  final out = <String, Object?>{};
  for (final entry in value.entries) {
    out[entry.key.toString()] = entry.value;
  }
  return out;
}

Map<String, JournalSlot> _slots(Object? value) {
  if (value is! Map) return const {};
  final out = <String, JournalSlot>{};
  for (final entry in value.entries) {
    if (entry.value is Map) {
      out[entry.key.toString()] = JournalSlot.fromMap(
        entry.value as Map<dynamic, dynamic>,
      );
    }
  }
  return out;
}

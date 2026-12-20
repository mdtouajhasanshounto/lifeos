/// Production [DownloadTargetPort]: applies downloaded records into the
/// real Hive boxes.
///
/// Identity: envelope id → local Hive key is remembered in the
/// `sync_metadata` sidecar (`dlidx|…`), together with the last applied
/// hash/rev (`dlmeta|…`). That makes re-downloads idempotent, lets updates
/// land on the same local record, and lets [read] report `dirty` when the
/// local record was edited after the last download (re-encode + hash
/// compare) so the engine skips it instead of overwriting local work.
///
/// Decode is default-deny per box: typed models (Note/Expense/Habit/Task/
/// InboxItem) are rebuilt field by field, key-value boxes restore their
/// `{key, value}` pair, child boxes restore under their inherited key, and
/// `notes_media` paths are resolved on this device (never from the wire).
library;

import '../hive_box_access.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:hive/hive.dart';

import '../../../models/expense.dart';
import '../../../models/habit.dart';
import '../../../models/inbox_item.dart';
import '../../../models/note.dart';
import '../../../models/task.dart';
import '../download/download_models.dart';
import '../media/media_manager.dart' show mediaMissingPlaceholder;
import '../module_registry.dart';
import '../serialization/modules/history.dart';
import '../serialization/modules/notes.dart' show decodeNotesMediaRecord;
import '../serialization/record_envelope.dart';
import '../sync_boxes.dart';
import '../sync_models.dart' hide JournalEntry;
import '../sync_status.dart';

class HiveDownloadTarget implements DownloadTargetPort {
  HiveDownloadTarget({
    String Function(Map<String, Object?> item)? mediaPathForItem,
  }) : _mediaPathForItem = mediaPathForItem ?? ((_) => mediaMissingPlaceholder);

  /// Resolves a notes_media item to this device's durable path (or the
  /// media-missing placeholder until the media download lands).
  final String Function(Map<String, Object?> item) _mediaPathForItem;

  int _nextCounter = 0;

  Box<dynamic> get _meta => SyncBoxes.box(SyncBoxes.metadata);

  static String _indexKey(String module, String envelopeId) =>
      'dlidx|$module|$envelopeId';
  static String _metaKey(String module, String envelopeId) =>
      'dlmeta|$module|$envelopeId';

  @override
  Future<String?> localKeyOf(String module, String from) async {
    final stored = _meta.get(_indexKey(module, from));
    if (stored is String && stored.contains('|')) return stored;
    // First download on a phone that already has the data (e.g. it uploaded
    // before): find the record by identity instead of duplicating it.
    for (final spec in ModuleRegistry.specs.where((s) => s.module == module)) {
      if (!Hive.isBoxOpen(spec.box)) continue;
      final box = hiveUserBox(spec.box);
      switch (spec.idStrategy) {
        case IdStrategy.keyInherited:
          if (box.containsKey(from)) return '${spec.box}|s:$from';
        case IdStrategy.synthetic:
          final prefix = '${spec.box}:';
          if (from.startsWith(prefix)) {
            final key = from.substring(prefix.length);
            if (box.containsKey(key)) return '${spec.box}|s:$key';
          }
        case IdStrategy.embedded:
          for (final key in box.keys) {
            final raw = box.get(key);
            if (raw == null) continue;
            if (_embeddedIdOf(spec.box, raw) == from) {
              return '${spec.box}|${SyncLocalKey.tag(key)}';
            }
          }
      }
    }
    return null;
  }

  String? _embeddedIdOf(String boxName, Object raw) {
    if (boxName == 'qr_history' && raw is Map) {
      final text = raw['text'];
      final time = raw['time'];
      if (text is String && time is String) {
        return qrHistoryRecordId(text: text, time: time);
      }
      return null;
    }
    return SyncRecordIdentity.idOf(raw);
  }

  @override
  Future<String> nextKey(String module) async =>
      'new|${module}_${_nextCounter++}';

  @override
  Future<RecordSnapshot?> read(String module, String key) async {
    final parsed = _parseKey(key);
    if (parsed == null) return null;
    final (boxName, localKey) = parsed;
    if (!Hive.isBoxOpen(boxName)) return null;
    final box = hiveUserBox(boxName);
    final raw = box.get(localKey);
    if (raw == null) return null;
    final spec = ModuleRegistry.specOf(boxName);
    if (spec == null) return null;

    // Re-encode through the same allowlist the uploader uses: the snapshot
    // value is exactly the wire shape, so rollback put() restores cleanly
    // and the hash is comparable with the envelope hash.
    final outcome = spec.encoder(localKey, raw);
    if (outcome is! RecordDraft) return null;
    final envelopeId = _envelopeIdOf(spec, localKey, raw, outcome);
    final localHash = RecordEnvelope.build(
      box: boxName,
      id: envelopeId,
      idSource: IdSources.embedded,
      updatedAt: outcome.updatedAt ?? '1970-01-01T00:00:00.000Z',
      schemaVersion: spec.schemaVersion,
      data: outcome.data,
    ).hash;

    final meta = _meta.get(_metaKey(module, envelopeId));
    var rev = 0;
    var hash = '';
    var dirty = false;
    if (meta is Map) {
      rev = (meta['rev'] as num?)?.toInt() ?? 0;
      hash = meta['hash']?.toString() ?? '';
      dirty = hash.isNotEmpty && hash != localHash;
      if (!dirty) hash = localHash;
    } else {
      hash = localHash;
    }
    return RecordSnapshot(
      from: envelopeId,
      key: key,
      rev: rev,
      hash: hash,
      deleted: false,
      lastEditedAt: 0,
      dirty: dirty,
      exists: true,
      value: <String, Object?>{
        'box': boxName,
        'data': outcome.data,
        'media': const <Object?>[],
        'updatedAt': outcome.updatedAt,
      },
    );
  }

  String _envelopeIdOf(
    BoxSpec spec,
    Object localKey,
    Object raw,
    RecordDraft draft,
  ) {
    final override = draft.idOverride;
    if (override != null && override.isNotEmpty) return override;
    return switch (spec.idStrategy) {
      IdStrategy.embedded =>
        _embeddedIdOf(spec.box, raw) ??
            draft.data['id']?.toString() ??
            localKey.toString(),
      IdStrategy.keyInherited => localKey.toString(),
      IdStrategy.synthetic => '${spec.box}:$localKey',
    };
  }

  @override
  Future<void> put(String module, String key, RecordSnapshot value) async {
    final rawValue = value.value;
    if (rawValue is! Map) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Downloaded record has no payload.',
      );
    }
    final boxName = rawValue['box']?.toString();
    final dataRaw = rawValue['data'];
    if (boxName == null || dataRaw is! Map) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Downloaded record is missing box/data.',
      );
    }
    final spec = ModuleRegistry.specOf(boxName);
    if (spec == null || !Hive.isBoxOpen(boxName)) {
      throw SyncException(
        SyncErrorCodes.unsupportedBox,
        'Box "$boxName" is not available for download.',
      );
    }
    final box = hiveUserBox(boxName);
    final data = dataRaw.cast<String, Object?>();

    if (value.deleted) {
      final parsed = _parseKey(key);
      if (parsed != null && parsed.$1 == boxName) {
        await box.delete(parsed.$2);
      }
      await _meta.delete(_indexKey(module, value.from));
      await _meta.delete(_metaKey(module, value.from));
      return;
    }

    final decoded = _decode(spec, value.from, data);
    if (decoded == null) {
      throw SyncException(
        SyncErrorCodes.corruptRecord,
        'Record for box "$boxName" could not be decoded.',
      );
    }
    final (localKey, storedValue) = decoded;

    // Update in place when we already know where this record lives.
    final parsed = _parseKey(key);
    final Object effectiveKey;
    if (parsed != null && parsed.$1 == boxName) {
      effectiveKey = parsed.$2;
      await box.put(effectiveKey, storedValue);
    } else if (localKey != null) {
      effectiveKey = localKey;
      await box.put(effectiveKey, storedValue);
    } else {
      effectiveKey = await box.add(storedValue);
    }

    await _meta.put(
      _indexKey(module, value.from),
      '$boxName|${SyncLocalKey.tag(effectiveKey)}',
    );
    await _meta.put(_metaKey(module, value.from), <String, Object?>{
      'hash': value.hash,
      'rev': value.rev,
      'box': boxName,
    });
  }

  @override
  Future<void> delete(String module, String key) async {
    final parsed = _parseKey(key);
    if (parsed == null) return;
    final (boxName, localKey) = parsed;
    if (Hive.isBoxOpen(boxName)) {
      await hiveUserBox(boxName).delete(localKey);
    }
  }

  (String, Object)? _parseKey(String key) {
    final split = key.indexOf('|');
    if (split <= 0) return null;
    final boxName = key.substring(0, split);
    if (boxName == 'new') return null;
    return (boxName, SyncLocalKey.decode(key.substring(split + 1)));
  }

  /// Envelope data → (Hive key or null for auto-add, stored value).
  (Object?, Object?)? _decode(
    BoxSpec spec,
    String envelopeId,
    Map<String, Object?> data,
  ) {
    // Shape-drift wrapped record: restore the original value as-is.
    if (data['__lifeos_wrapped'] == true && data.containsKey('value')) {
      return (envelopeId, _deepCopy(data['value']));
    }
    switch (spec.box) {
      case 'notes':
        final note = _decodeNote(data);
        return note == null ? null : (null, note);
      case 'expenses':
        final expense = _decodeExpense(data);
        return expense == null ? null : (null, expense);
      case 'habits':
        final habit = _decodeHabit(data);
        return habit == null ? null : (null, habit);
      case 'inbox':
        final item = _decodeInbox(data);
        return item == null ? null : (null, item);
      case 'tasks':
        final task = _decodeTask(data);
        return task == null ? null : (null, task);
      case 'qr_history':
        final record = decodeQrHistoryRecord(data);
        return record == null ? null : (null, record);
      case 'nova_history':
        final record = decodeNovaHistoryRecord(data);
        return record == null ? null : (null, record);
      case 'notes_media':
        final noteId = data['noteId']?.toString() ?? envelopeId;
        return (
          noteId,
          decodeNotesMediaRecord(data, pathForItem: _mediaPathForItem),
        );
      case 'notes_versions':
        final noteId = data['noteId']?.toString() ?? envelopeId;
        return (noteId, _deepCopy(data['versions'] ?? const <Object?>[]));
      case 'salah_log':
        return (
          data['date']?.toString() ?? envelopeId,
          _deepCopy(data['prayers']),
        );
      case 'amal_log':
        return (
          data['date']?.toString() ?? envelopeId,
          _deepCopy(data['entry']),
        );
      case 'amal_routines':
        return ('v1', _deepCopy(data['items'] ?? const <Object?>[]));
      case 'memorization':
        final itemId = data['itemId']?.toString() ?? envelopeId;
        final rest = Map<String, Object?>.from(data)..remove('itemId');
        return (itemId, _deepCopy(rest));
    }
    // Key-value aggregate boxes: {key, value}.
    if (spec.idStrategy == IdStrategy.synthetic &&
        data.containsKey('key') &&
        data.containsKey('value')) {
      return (data['key'].toString(), _deepCopy(data['value']));
    }
    // Child boxes keyed by parent id: data is the stored map.
    if (spec.idStrategy == IdStrategy.keyInherited) {
      return (envelopeId, _deepCopy(data));
    }
    // Embedded-id map boxes (debts, prices, collections, task children…).
    return (null, _deepCopy(data));
  }

  Object? _deepCopy(Object? value) {
    if (value is Map) {
      // Tagged values JSON could not represent (see CanonicalJson).
      switch (value['__lifeos_type']) {
        case 'bytes':
          final encoded = value['base64'];
          if (encoded is String) {
            try {
              return base64Decode(encoded);
            } catch (_) {
              return value['value'];
            }
          }
        case 'double':
          return switch (value['value']) {
            'NaN' => double.nan,
            'Infinity' => double.infinity,
            '-Infinity' => double.negativeInfinity,
            _ => null,
          };
        case 'bigint':
          return int.tryParse(value['value']?.toString() ?? '');
        case 'set':
          final items = value['items'];
          return items is List
              ? <Object?>{for (final v in items) _deepCopy(v)}
              : null;
      }
      return <String, Object?>{
        for (final entry in value.entries)
          entry.key.toString(): _deepCopy(entry.value),
      };
    }
    if (value is List) return <Object?>[for (final v in value) _deepCopy(v)];
    return value;
  }

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;
  static String _str(Object? value, [String fallback = '']) =>
      value?.toString() ?? fallback;
  static double _double(Object? value) => (value as num?)?.toDouble() ?? 0;
  static int _int(Object? value) => (value as num?)?.toInt() ?? 0;
  static bool _bool(Object? value) => value == true;
  static List<String> _strings(Object? value) => <String>[
    if (value is List)
      for (final v in value) v.toString(),
  ];

  Note? _decodeNote(Map<String, Object?> d) {
    final id = d['id']?.toString();
    final created = _date(d['createdAt']);
    if (id == null || created == null) return null;
    return Note(
      id: id,
      title: _str(d['title']),
      content: _str(d['content']),
      category: d['category']?.toString(),
      createdAt: created,
      updatedAt: _date(d['updatedAt']) ?? created,
      isPinned: _bool(d['isPinned']),
      isArchived: _bool(d['isArchived']),
      tags: _strings(d['tags']),
    );
  }

  Expense? _decodeExpense(Map<String, Object?> d) {
    final id = d['id']?.toString();
    final date = _date(d['date']);
    if (id == null || date == null) return null;
    return Expense(
      id: id,
      title: _str(d['title']),
      amount: _double(d['amount']),
      category: _str(d['category'], 'other'),
      date: date,
      isIncome: _bool(d['isIncome']),
      note: d['note']?.toString(),
    );
  }

  Habit? _decodeHabit(Map<String, Object?> d) {
    final id = d['id']?.toString();
    final created = _date(d['createdAt']);
    if (id == null || created == null) return null;
    return Habit(
      id: id,
      name: _str(d['name']),
      icon: _str(d['icon']),
      completedDates: <DateTime>[
        if (d['completedDates'] is List)
          for (final v in d['completedDates'] as List)
            if (_date(v) != null) _date(v)!,
      ],
      createdAt: created,
    );
  }

  InboxItem? _decodeInbox(Map<String, Object?> d) {
    final id = d['id']?.toString();
    final received = _date(d['receivedAt']);
    if (id == null || received == null) return null;
    return InboxItem(
      id: id,
      // Local media path never travels; restored inbox items are text-only.
      path: null,
      text: d['text']?.toString(),
      receivedAt: received,
      ocrText: d['ocrText']?.toString(),
      kind: d['kind']?.toString(),
      processed: _bool(d['processed']),
    );
  }

  Task? _decodeTask(Map<String, Object?> d) {
    final id = d['id']?.toString();
    final created = _date(d['createdAt']);
    if (id == null || created == null) return null;
    List<Map<String, dynamic>>? maps(Object? value) => value is List
        ? <Map<String, dynamic>>[
            for (final v in value)
              if (v is Map) v.cast<String, dynamic>(),
          ]
        : null;
    return Task(
      id: id,
      title: _str(d['title']),
      description: d['description']?.toString(),
      priority: _int(d['priority']),
      createdAt: created,
      deadline: _date(d['deadline']),
      isCompleted: _bool(d['isCompleted']),
      estimatedMinutes: _int(d['estimatedMinutes']),
      actualMinutes: _int(d['actualMinutes']),
      category: d['category']?.toString(),
      parentId: d['parentId']?.toString(),
      order: _int(d['order']),
      items: maps(d['items']),
      expectedCost: (d['expectedCost'] as num?)?.toDouble(),
      completedAt: _date(d['completedAt']),
      location: d['location']?.toString(),
      archived: _bool(d['archived']),
      recurrence: d['recurrence'] is Map
          ? (d['recurrence'] as Map).cast<String, dynamic>()
          : null,
      history: maps(d['history']),
      expenseSaved: _bool(d['expenseSaved']),
      listId: d['listId']?.toString(),
      status: d['status']?.toString(),
      tags: d['tags'] is List ? _strings(d['tags']) : null,
      updatedAt: _date(d['updatedAt']) ?? created,
      seriesId: d['seriesId']?.toString(),
      dependencyIds: d['dependencyIds'] is List
          ? _strings(d['dependencyIds'])
          : null,
      templateId: d['templateId']?.toString(),
    );
  }
}

/// Applied-generation/shard-hash persistence in the `sync_metadata` sidecar.
class HiveDownloadMetadataPort implements DownloadMetadataPort {
  static const String _generationKey = 'dl_applied_generation';
  static const String _hashesKey = 'dl_shard_hashes';

  Box<dynamic> get _meta => SyncBoxes.box(SyncBoxes.metadata);

  @override
  Future<int> generation() async =>
      (_meta.get(_generationKey) as num?)?.toInt() ?? 0;

  @override
  Future<AppliedRecordMeta?> getMeta() async {
    final generation = await this.generation();
    if (generation <= 0) return null;
    final hashes = _meta.get(_hashesKey);
    return AppliedRecordMeta(
      shardHashes: <String, String>{
        if (hashes is Map)
          for (final entry in hashes.entries)
            entry.key.toString(): entry.value.toString(),
      },
      lastAppliedGeneration: generation,
    );
  }

  @override
  Future<void> saveApplied({
    required int generation,
    required Map<String, String> shardHashes,
  }) async {
    await _meta.put(_hashesKey, Map<String, String>.from(shardHashes));
    await _meta.put(_generationKey, generation);
  }
}

/// In-memory apply journal. A crash mid-apply leaves shard hashes unsaved,
/// so the next download re-classifies every record against the per-record
/// hash metadata and converges — no payload is ever journaled to disk.
class InMemoryDownloadJournalPort implements DownloadJournalPort {
  DownloadJournal? _journal;

  @override
  Future<DownloadJournal?> pending() async => _journal;

  @override
  Future<void> stage(DownloadJournal journal) async => _journal = journal;

  @override
  Future<void> setPhase(DownloadJournalPhase phase) async {
    final journal = _journal;
    if (journal == null) return;
    _journal = DownloadJournal(
      batchId: journal.batchId,
      generation: journal.generation,
      manifestHash: journal.manifestHash,
      phase: phase,
      appliedShardHashes: journal.appliedShardHashes,
      entries: journal.entries,
    );
  }

  @override
  Future<void> addEntry(JournalEntry entry) async {
    final journal = _journal;
    if (journal == null) return;
    _journal = DownloadJournal(
      batchId: journal.batchId,
      generation: journal.generation,
      manifestHash: journal.manifestHash,
      phase: journal.phase,
      appliedShardHashes: journal.appliedShardHashes,
      entries: <JournalEntry>[...journal.entries, entry],
    );
  }

  @override
  Future<void> markApplied() => setPhase(DownloadJournalPhase.committed);

  @override
  Future<void> discard() async => _journal = null;
}

/// No watcher suppression needed: auto sync is single-flight and the upload
/// change detector compares content hashes, so downloaded records do not
/// bounce back as uploads.
class NoOpDownloadWatcherSuppression implements DownloadWatcherSuppression {
  const NoOpDownloadWatcherSuppression();

  @override
  Future<void> acquire() async {}

  @override
  Future<void> release() async {}
}

/// Download key gate backed by the passphrase/remembered-unlock gate.
class GateDownloadKeyGate implements DownloadKeyGate {
  GateDownloadKeyGate(this._current);

  final ({String keyId, List<int> masterKey})? Function() _current;

  @override
  Future<DownloadKeyMaterial> require() async {
    final material = _current();
    if (material == null) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Unlock backup before downloading.',
      );
    }
    return DownloadKeyMaterial(
      keyId: material.keyId,
      decryptor: Uint8List.fromList(material.masterKey),
    );
  }
}

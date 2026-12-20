/// Phase 5 — notes module serializers.
library;

import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/models/note.dart';

const Set<String> noteAllowlist = {
  'id',
  'title',
  'content',
  'category',
  'createdAt',
  'updatedAt',
  'isPinned',
  'isArchived',
  'tags',
};

RecordOutcome _encodeNote(Object key, Object raw) {
  final note = asModel<Note>(raw);
  if (note == null) {
    return encodeMapRecord(key, raw, allowlist: noteAllowlist);
  }
  return RecordDraft(
    data: <String, Object?>{
      'id': note.id,
      'title': note.title,
      'content': note.content,
      if (note.category != null) 'category': note.category,
      'createdAt': note.createdAt,
      'updatedAt': note.updatedAt,
      'isPinned': note.isPinned,
      'isArchived': note.isArchived,
      'tags': note.tags,
    },
    updatedAt: SyncTime.iso(note.updatedAt),
  );
}

RecordOutcome _encodeNoteMeta(Object key, Object raw) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'note_meta value is not a map.',
    );
  }
  final projection = projectMap(
    raw,
    allowlist: const {
      'tags',
      'links',
      'private',
      'color',
      'scriptSerial',
      'scriptDone',
    },
    excludedReasons: const {'_vault': PrivacyPolicy.reasonVaultPin},
  );
  return RecordDraft(
    data: projection.data,
    links: <String, Object?>{'parentId': key.toString()},
    excluded: projection.excluded,
  );
}

RecordOutcome _encodeNoteVersions(Object key, Object raw) {
  if (raw is! List) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'notes_versions value is not a list.',
    );
  }
  String? updatedAt;
  if (raw.isNotEmpty && raw.first is Map) {
    updatedAt = updatedAtOf(raw.first);
  }
  return RecordDraft(
    data: <String, Object?>{
      'noteId': key.toString(),
      'versions': pruneNested(raw),
    },
    updatedAt: updatedAt,
    links: <String, Object?>{'parentId': key.toString()},
  );
}

RecordOutcome _encodeAiTree(Object key, Object raw) {
  final name = key.toString();
  if (name.startsWith('c_')) {
    // Clipboard-derived trees never leave the device (Decision 3).
    return RecordExcluded(PrivacyPolicy.reasonClipboardTree, detail: name);
  }
  if (!name.startsWith('n_') && !name.startsWith('t_')) {
    return RecordExcluded(
      PrivacyPolicy.reasonUnknownField,
      detail: 'ai_trees:$name',
    );
  }
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'ai_trees value is not a map.',
    );
  }
  final projection = projectMap(
    raw,
    allowlist: const {
      'title',
      'titleEmoji',
      'fixCount',
      'wasEmpty',
      'nodes',
      'source',
    },
  );
  return RecordDraft(
    data: projection.data,
    links: <String, Object?>{'parentId': name.substring(2)},
    excluded: projection.excluded,
  );
}

final List<BoxSpec> noteSpecs = <BoxSpec>[
  BoxSpec(
    box: 'notes',
    module: 'notes',
    schemaVersion: 1,
    privacyPolicyId: 'notes.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: noteAllowlist,
    encoder: _encodeNote,
  ),
  BoxSpec(
    box: 'note_meta',
    module: 'notes',
    schemaVersion: 1,
    privacyPolicyId: 'notes.v1',
    idStrategy: IdStrategy.keyInherited,
    allowlist: const {
      'tags',
      'links',
      'private',
      'color',
      'scriptSerial',
      'scriptDone',
    },
    excludedFields: const {'_vault': PrivacyPolicy.reasonVaultPin},
    encoder: _encodeNoteMeta,
  ),
  BoxSpec(
    box: 'notes_versions',
    module: 'notes',
    schemaVersion: 1,
    privacyPolicyId: 'notes.v1',
    idStrategy: IdStrategy.keyInherited,
    allowlist: const {'noteId', 'versions'},
    encoder: _encodeNoteVersions,
  ),
  BoxSpec(
    box: 'ai_trees',
    module: 'notes',
    schemaVersion: 1,
    privacyPolicyId: 'notes.v1',
    idStrategy: IdStrategy.keyInherited,
    allowlist: const {
      'title',
      'titleEmoji',
      'fixCount',
      'wasEmpty',
      'nodes',
      'source',
    },
    encoder: _encodeAiTree,
  ),
  BoxSpec(
    box: 'notes_media',
    module: 'notes',
    schemaVersion: 1,
    privacyPolicyId: 'notes.v1',
    idStrategy: IdStrategy.keyInherited,
    allowlist: notesMediaAllowlist,
    excludedFields: const {'path': PrivacyPolicy.reasonLocalPath},
    encoder: _encodeNotesMedia,
  ),
  BoxSpec(
    box: 'bazar',
    module: 'notes',
    schemaVersion: 1,
    privacyPolicyId: 'notes.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    encoder: (key, raw) => encodeKeyValueRecord(
      key,
      raw,
      allowedKeys: const {
        'products',
        'deletedProducts',
        'lists',
        'priceHistory',
      },
    ),
  ),
];

/// Metadata only: type + file name/ext + content hash. The local `path`
/// never leaves the device; the file bytes travel separately through the
/// encrypted, content-addressed media manager (keyed by `sha256`), and on
/// restore the path is rewritten to the new phone's durable media path.
const Set<String> notesMediaAllowlist = {'noteId', 'items'};

const Set<String> notesMediaItemAllowlist = {
  'type',
  'name',
  'ext',
  'sha256',
  'bytes',
};

RecordOutcome _encodeNotesMedia(Object key, Object raw) {
  if (raw is! List) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'notes_media value is not a list.',
    );
  }
  final items = <Map<String, Object?>>[];
  var droppedPaths = 0;
  for (final entry in raw) {
    if (entry is! Map) continue;
    final type = entry['type']?.toString() ?? 'file';
    final path = entry['path']?.toString();
    if (path != null && path.isNotEmpty) droppedPaths++;
    final name =
        entry['name']?.toString() ??
        (path == null ? null : path.split(RegExp(r'[\\/]')).last);
    final ext =
        entry['ext']?.toString() ??
        (name == null || !name.contains('.')
            ? null
            : name.split('.').last.toLowerCase());
    final sha = entry['sha256']?.toString();
    final bytes = entry['bytes'];
    items.add(<String, Object?>{
      'type': type,
      if (name != null && name.isNotEmpty) 'name': name,
      if (ext != null && ext.isNotEmpty) 'ext': ext,
      if (sha != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) 'sha256': sha,
      if (bytes is num) 'bytes': bytes.toInt(),
    });
  }
  return RecordDraft(
    data: <String, Object?>{'noteId': key.toString(), 'items': items},
    links: <String, Object?>{'parentId': key.toString()},
    excluded: <FieldExclusion>[
      if (droppedPaths > 0)
        const FieldExclusion('items[].path', PrivacyPolicy.reasonLocalPath),
    ],
  );
}

/// Decode side (restore/download): envelope `data` → the list shape the
/// notes screen stores, with each item's `path` resolved on *this* device
/// through [pathForItem] (durable media path for its sha, or the
/// media-missing placeholder). The sha is kept so later syncs can dedupe.
List<Map<String, String>> decodeNotesMediaRecord(
  Map<dynamic, dynamic> data, {
  required String Function(Map<String, Object?> item) pathForItem,
}) {
  final rawItems = data['items'];
  if (rawItems is! List) return const <Map<String, String>>[];
  final out = <Map<String, String>>[];
  for (final entry in rawItems) {
    if (entry is! Map) continue;
    final item = <String, Object?>{
      for (final field in notesMediaItemAllowlist)
        if (entry[field] != null) field: entry[field],
    };
    out.add(<String, String>{
      'type': item['type']?.toString() ?? 'file',
      'path': pathForItem(item),
      if (item['sha256'] != null) 'sha256': item['sha256'].toString(),
      if (item['name'] != null) 'name': item['name'].toString(),
    });
  }
  return out;
}

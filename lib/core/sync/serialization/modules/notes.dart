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
    allowlist: const {'tags', 'links', 'private'},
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
    allowlist: const {'tags', 'links', 'private'},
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
  const BoxSpec(
    box: 'notes_media',
    module: 'notes',
    schemaVersion: 1,
    privacyPolicyId: 'notes.v1',
    idStrategy: IdStrategy.keyInherited,
    allowlist: <String>{},
    deferredReason: 'media_deferred_phase_12',
    encoder: _deferredNotesMedia,
  ),
];

RecordOutcome _deferredNotesMedia(Object key, Object raw) =>
    const RecordExcluded('media_deferred_phase_12');

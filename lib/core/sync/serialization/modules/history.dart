/// Backup & Sync completion — QR scan history + NOVA calculator history.
///
/// Both boxes hold the user's own data, so they sync like every other user
/// box. The allowlists are default-deny: only the fields below ever leave
/// the device, and the payload is encrypted before upload.
///
/// QR entries have no embedded id (Hive auto-int keys, `{text, time}`), so
/// the record id is derived deterministically from content
/// (`qr:<time>:<fnv1a(text)>`). The same scan restored on a new phone
/// re-derives the same id, so re-uploads dedupe instead of duplicating.
library;

import 'dart:convert';

import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/sync_status.dart';

const Set<String> qrHistoryAllowlist = {'text', 'time'};

const Set<String> novaHistoryAllowlist = {
  'id',
  'category',
  'expr',
  'result',
  'unit',
  'steps',
  'at',
};

/// FNV-1a 32-bit, hex. Stable across devices/runs (unlike [Object.hashCode]).
String stableContentTag(String value) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(value)) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

/// Deterministic record id for one QR history entry.
String qrHistoryRecordId({required String text, required String time}) =>
    'qr:$time:${stableContentTag(text)}';

RecordOutcome _encodeQrHistory(Object key, Object raw) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'qr_history value is not a map.',
    );
  }
  final text = raw['text'];
  final time = raw['time'];
  if (text is! String || text.isEmpty || time is! String || time.isEmpty) {
    return const RecordExcluded('qr_history_entry_incomplete');
  }
  final projection = projectMap(raw, allowlist: qrHistoryAllowlist);
  return RecordDraft(
    data: projection.data,
    updatedAt: updatedAtOf(<String, Object?>{'at': time}),
    idOverride: qrHistoryRecordId(text: text, time: time),
    excluded: projection.excluded,
  );
}

RecordOutcome _encodeNovaHistory(Object key, Object raw) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'nova_history value is not a map.',
    );
  }
  final projection = projectMap(raw, allowlist: novaHistoryAllowlist);
  if (projection.data['id'] == null) {
    return const RecordExcluded('nova_history_entry_without_id');
  }
  return RecordDraft(
    data: projection.data,
    updatedAt: updatedAtOf(raw),
    excluded: projection.excluded,
  );
}

final List<BoxSpec> historySpecs = <BoxSpec>[
  BoxSpec(
    box: 'qr_history',
    module: 'history',
    schemaVersion: 1,
    privacyPolicyId: 'history.v1',
    // Identity comes from [RecordDraft.idOverride] (content-derived).
    idStrategy: IdStrategy.embedded,
    allowlist: qrHistoryAllowlist,
    encoder: _encodeQrHistory,
  ),
  BoxSpec(
    box: 'nova_history',
    module: 'history',
    schemaVersion: 1,
    privacyPolicyId: 'history.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: novaHistoryAllowlist,
    encoder: _encodeNovaHistory,
  ),
];

/// Decode side (restore/download): envelope `data` → the exact map shape
/// the app stores in Hive. Unknown fields are dropped (default-deny both
/// ways); returns `null` for a record that cannot be a history entry.
Map<String, Object?>? decodeQrHistoryRecord(Map<dynamic, dynamic> data) {
  final text = data['text'];
  final time = data['time'];
  if (text is! String || text.isEmpty || time is! String || time.isEmpty) {
    return null;
  }
  return <String, Object?>{'text': text, 'time': time};
}

Map<String, Object?>? decodeNovaHistoryRecord(Map<dynamic, dynamic> data) {
  final id = data['id'];
  if (id is! String || id.isEmpty) return null;
  final steps = data['steps'];
  return <String, Object?>{
    'id': id,
    'category': data['category']?.toString() ?? '',
    'expr': data['expr']?.toString() ?? '',
    'result': data['result']?.toString() ?? '',
    'unit': data['unit']?.toString(),
    'steps': <String>[
      if (steps is List)
        for (final step in steps) step.toString(),
    ],
    'at': data['at']?.toString() ?? '',
  };
}

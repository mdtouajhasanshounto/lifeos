/// Phase 5 — inbox module serializer.
///
/// Only explicitly saved (`processed == true`) items are exported. The local
/// media `path` is never exported; media migration is Phase 12.
library;

import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/models/inbox_item.dart';

const Set<String> inboxAllowlist = {
  'id',
  'text',
  'ocrText',
  'kind',
  'receivedAt',
  'processed',
};

RecordOutcome _encodeInbox(Object key, Object raw) {
  final item = asModel<InboxItem>(raw);
  if (item != null) {
    if (!item.processed) {
      return RecordExcluded(
        PrivacyPolicy.reasonUnprocessedInbox,
        detail: item.id,
      );
    }
    return RecordDraft(
      data: <String, Object?>{
        'id': item.id,
        if (item.text != null) 'text': item.text,
        if (item.ocrText != null) 'ocrText': item.ocrText,
        if (item.kind != null) 'kind': item.kind,
        'receivedAt': item.receivedAt,
        'processed': true,
      },
      updatedAt: SyncTime.iso(item.receivedAt),
      excluded: <FieldExclusion>[
        if (item.path != null && item.path!.isNotEmpty)
          const FieldExclusion('path', PrivacyPolicy.reasonLocalPath),
      ],
    );
  }
  if (raw is Map && raw['processed'] != true) {
    return RecordExcluded(
      PrivacyPolicy.reasonUnprocessedInbox,
      detail: raw['id']?.toString(),
    );
  }
  final projection = projectMap(
    raw is Map ? raw : const <String, Object?>{},
    allowlist: inboxAllowlist,
    excludedReasons: const {'path': PrivacyPolicy.reasonLocalPath},
  );
  return RecordDraft(
    data: projection.data,
    updatedAt: updatedAtOf(raw),
    excluded: projection.excluded,
  );
}

final List<BoxSpec> inboxSpecs = <BoxSpec>[
  BoxSpec(
    box: 'inbox',
    module: 'inbox',
    schemaVersion: 1,
    privacyPolicyId: 'inbox.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: inboxAllowlist,
    excludedFields: const {'path': PrivacyPolicy.reasonLocalPath},
    encoder: _encodeInbox,
  ),
];

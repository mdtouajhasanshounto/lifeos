/// Phase 5 — Collection Studio serializers.
///
/// Local cover/design image paths are excluded (they are absolute device
/// paths). URL-shaped metadata values have secret query parameters stripped.
library;

import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/sync_status.dart';

const Set<String> _categoryAllowlist = {
  'schemaVersion',
  'id',
  'name',
  'iconKey',
  'colorValue',
  'isBuiltin',
  'sortOrder',
  'archived',
  'fields',
  'defaultTemplateId',
  'createdAt',
  'updatedAt',
};

const Set<String> _itemAllowlist = {
  'schemaVersion',
  'id',
  'categoryId',
  'title',
  'subtitle',
  'description',
  'metadata',
  'tags',
  'rating',
  'favorite',
  'status',
  'startDate',
  'completionDate',
  'review',
  'notes',
  'createdAt',
  'updatedAt',
  'cardTemplateId',
  'cardDesign',
  'verification',
  'sessions',
  'quotes',
};

const Set<String> _templateAllowlist = {
  'schemaVersion',
  'id',
  'name',
  'categoryKey',
  'builtinKey',
  'isBuiltin',
  'description',
  'design',
  'updatedAt',
};

RecordOutcome _encodeCategory(Object key, Object raw) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'collection_categories value is not a map.',
    );
  }
  final projection = projectMap(raw, allowlist: _categoryAllowlist);
  return RecordDraft(
    data: projection.data,
    updatedAt: updatedAtOf(raw),
    excluded: projection.excluded,
  );
}

RecordOutcome _encodeItem(Object key, Object raw) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'collection_items value is not a map.',
    );
  }
  final exclusions = <FieldExclusion>[];
  final projection = projectMap(
    raw,
    allowlist: _itemAllowlist,
    excludedReasons: const {'coverImagePath': PrivacyPolicy.reasonLocalPath},
  );
  exclusions.addAll(projection.excluded);
  final data = <String, Object?>{};
  for (final entry in projection.data.entries) {
    switch (entry.key) {
      case 'cardDesign':
        data[entry.key] = _scrubLocalPaths(
          entry.value,
          exclusions,
          'cardDesign',
        );
      case 'metadata':
        data[entry.key] = _redactUrls(entry.value, exclusions, 'metadata');
      case 'verification':
        final verification = entry.value;
        if (verification is Map) {
          final copy = <String, Object?>{
            for (final e in verification.entries) e.key.toString(): e.value,
          };
          final url = copy['url'];
          if (url is String && PrivacyPolicy.hasSecretQuery(url)) {
            copy['url'] = PrivacyPolicy.redactUrlSecrets(url);
            exclusions.add(
              const FieldExclusion('verification.url', 'url_query_redacted'),
            );
          }
          data[entry.key] = copy;
        } else {
          data[entry.key] = verification;
        }
      default:
        data[entry.key] = entry.value;
    }
  }
  return RecordDraft(
    data: data,
    updatedAt: updatedAtOf(raw),
    excluded: exclusions,
  );
}

RecordOutcome _encodeTemplate(Object key, Object raw) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'collection_templates value is not a map.',
    );
  }
  final exclusions = <FieldExclusion>[];
  final projection = projectMap(raw, allowlist: _templateAllowlist);
  exclusions.addAll(projection.excluded);
  final data = <String, Object?>{};
  for (final entry in projection.data.entries) {
    if (entry.key == 'design') {
      data[entry.key] = _scrubLocalPaths(entry.value, exclusions, 'design');
    } else {
      data[entry.key] = entry.value;
    }
  }
  return RecordDraft(
    data: data,
    updatedAt: updatedAtOf(raw),
    excluded: exclusions,
  );
}

/// Removes absolute local file paths from a design tree (cover art, layer
/// images). Only path keys are removed; secrets still hit the final guard.
Object? _scrubLocalPaths(
  Object? value,
  List<FieldExclusion> exclusions,
  String path,
) {
  if (value is Map) {
    final out = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key.toString();
      final childPath = '$path.$key';
      if (key == 'imagePath' ||
          key == 'backgroundImagePath' ||
          key == 'coverImagePath' ||
          key == 'path') {
        exclusions.add(
          FieldExclusion(childPath, PrivacyPolicy.reasonLocalPath),
        );
        continue;
      }
      out[key] = _scrubLocalPaths(entry.value, exclusions, childPath);
    }
    return out;
  }
  if (value is List) {
    return <Object?>[
      for (var i = 0; i < value.length; i++)
        _scrubLocalPaths(value[i], exclusions, '$path[$i]'),
    ];
  }
  return value;
}

Object? _redactUrls(
  Object? value,
  List<FieldExclusion> exclusions,
  String path,
) {
  if (value is String) return value;
  if (value is Map) {
    final out = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key.toString();
      final child = entry.value;
      final childPath = '$path.$key';
      if (child is String &&
          PrivacyPolicy.looksLikeUrl(key, child) &&
          PrivacyPolicy.hasSecretQuery(child)) {
        out[key] = PrivacyPolicy.redactUrlSecrets(child);
        exclusions.add(FieldExclusion(childPath, 'url_query_redacted'));
      } else {
        out[key] = _redactUrls(child, exclusions, childPath);
      }
    }
    return out;
  }
  if (value is List) {
    return <Object?>[
      for (var i = 0; i < value.length; i++)
        _redactUrls(value[i], exclusions, '$path[$i]'),
    ];
  }
  return value;
}

final List<BoxSpec> collectionSpecs = <BoxSpec>[
  BoxSpec(
    box: 'collection_categories',
    module: 'collections',
    schemaVersion: 1,
    privacyPolicyId: 'collections.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _categoryAllowlist,
    encoder: _encodeCategory,
  ),
  BoxSpec(
    box: 'collection_items',
    module: 'collections',
    schemaVersion: 1,
    privacyPolicyId: 'collections.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _itemAllowlist,
    excludedFields: const {'coverImagePath': PrivacyPolicy.reasonLocalPath},
    encoder: _encodeItem,
  ),
  BoxSpec(
    box: 'collection_templates',
    module: 'collections',
    schemaVersion: 1,
    privacyPolicyId: 'collections.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _templateAllowlist,
    encoder: _encodeTemplate,
  ),
  BoxSpec(
    box: 'collection_meta',
    module: 'collections',
    schemaVersion: 1,
    privacyPolicyId: 'collections.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    encoder: (key, raw) =>
        encodeKeyValueRecord(key, raw, allowedKeys: const {'schema_version'}),
  ),
];

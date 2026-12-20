/// Phase 5 — deen module serializers.
///
/// `deen_settings.lat/lng/location_name` are always excluded (Decision 3).
/// Public content caches (`content_meta`/`content_data`) are hard-excluded at
/// the box level and never reach a module serializer.
library;

import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/sync_status.dart';

const Map<String, String> _deenSettingExclusions = {
  'lat': PrivacyPolicy.reasonPreciseLocation,
  'lng': PrivacyPolicy.reasonPreciseLocation,
  'latitude': PrivacyPolicy.reasonPreciseLocation,
  'longitude': PrivacyPolicy.reasonPreciseLocation,
  'location_name': PrivacyPolicy.reasonLocationName,
  'locationName': PrivacyPolicy.reasonLocationName,
};

RecordOutcome _encodeSalahLog(Object key, Object raw) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'salah_log value is not a map.',
    );
  }
  return RecordDraft(
    data: <String, Object?>{
      'date': key.toString(),
      'prayers': pruneNested(raw),
    },
    updatedAt: updatedAtOf(raw),
  );
}

RecordOutcome _encodeAmalLog(Object key, Object raw) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'amal_log value is not a map.',
    );
  }
  return RecordDraft(
    data: <String, Object?>{'date': key.toString(), 'entry': pruneNested(raw)},
    updatedAt: updatedAtOf(raw),
  );
}

RecordOutcome _encodeAmalRoutines(Object key, Object raw) {
  if (key.toString() != 'v1') {
    return RecordExcluded(
      PrivacyPolicy.reasonUnknownField,
      detail: 'amal_routines:$key',
    );
  }
  if (raw is! List) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'amal_routines value is not a list.',
    );
  }
  return RecordDraft(
    data: <String, Object?>{'key': 'v1', 'items': pruneNested(raw)},
  );
}

RecordOutcome _encodeMemorization(Object key, Object raw) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'memorization value is not a map.',
    );
  }
  final projection = projectMap(
    raw,
    allowlist: const {'level', 'nextReview', 'streak', 'wrong', 'lastReview'},
  );
  return RecordDraft(
    data: <String, Object?>{'itemId': key.toString(), ...projection.data},
    updatedAt: updatedAtOf(raw),
    links: <String, Object?>{'parentId': key.toString()},
    excluded: projection.excluded,
  );
}

final List<BoxSpec> deenSpecs = <BoxSpec>[
  BoxSpec(
    box: 'deen_settings',
    module: 'deen_personal',
    schemaVersion: 1,
    privacyPolicyId: 'deen.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    excludedFields: _deenSettingExclusions,
    encoder: (key, raw) => encodeKeyValueRecord(
      key,
      raw,
      allowedKeys: const {
        'method',
        'asr',
        'highLat',
        'tzMinutes',
        'offsets',
        'customTimes',
        'notifEnabled',
        'notifToggles',
        'adhkarReminder',
        // স্মার্ট অ্যালার্ম পছন্দ + ঘুমের হিসাব।
        'alarm_center',
      },
      excludedReasons: _deenSettingExclusions,
    ),
  ),
  BoxSpec(
    box: 'salah_log',
    module: 'deen_personal',
    schemaVersion: 1,
    privacyPolicyId: 'deen.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'date', 'prayers'},
    encoder: _encodeSalahLog,
  ),
  BoxSpec(
    box: 'amal_log',
    module: 'deen_personal',
    schemaVersion: 1,
    privacyPolicyId: 'deen.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'date', 'entry'},
    encoder: _encodeAmalLog,
  ),
  BoxSpec(
    box: 'amal_routines',
    module: 'deen_personal',
    schemaVersion: 1,
    privacyPolicyId: 'deen.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'items'},
    encoder: _encodeAmalRoutines,
  ),
  BoxSpec(
    box: 'tasbih_session',
    module: 'deen_personal',
    schemaVersion: 1,
    privacyPolicyId: 'deen.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    encoder: (key, raw) => encodeKeyValueRecord(
      key,
      raw,
      allowedKeys: const {
        'current',
        'runs',
        'counters',
        'categories',
        'history',
        'settings',
        'migratedV2',
      },
    ),
  ),
  BoxSpec(
    box: 'deen_meta',
    module: 'deen_personal',
    schemaVersion: 1,
    privacyPolicyId: 'deen.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    encoder: (key, raw) => encodeKeyValueRecord(
      key,
      raw,
      allowedPrefixes: const {
        'shibir_',
        'syllabus_',
        'book_',
        'hadith_read',
        'autoadd_',
        'quran_seen_',
      },
      allowedKeys: const {
        'bookmarks',
        'daily_learn_date',
        'last_recall',
        'today_learn',
        'memorize_plan',
        'namaz_shikkha',
        'zakat',
        'special_days',
        'asma_learned',
        'jumua_amal',
        'ramadan',
        'ramadan_moon',
      },
    ),
  ),
  BoxSpec(
    box: 'memorization',
    module: 'deen_personal',
    schemaVersion: 1,
    privacyPolicyId: 'deen.v1',
    idStrategy: IdStrategy.keyInherited,
    allowlist: const {
      'itemId',
      'level',
      'nextReview',
      'streak',
      'wrong',
      'lastReview',
    },
    encoder: _encodeMemorization,
  ),
  BoxSpec(
    box: 'deen_arabic',
    module: 'deen_personal',
    schemaVersion: 1,
    privacyPolicyId: 'deen.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    encoder: (key, raw) => encodeKeyValueRecord(
      key,
      raw,
      allowedKeys: const {
        'known',
        'hard',
        'mem',
        'pathDone',
        'pathDays',
        'pathWeak',
        'pathUnlocked',
      },
    ),
  ),
  BoxSpec(
    box: 'deen_review',
    module: 'deen_personal',
    schemaVersion: 1,
    privacyPolicyId: 'deen.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    encoder: (key, raw) =>
        encodeKeyValueRecord(key, raw, allowedKeys: const {'items'}),
  ),
];

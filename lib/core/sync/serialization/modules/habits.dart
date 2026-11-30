/// Phase 5 — habits module serializer.
library;

import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/models/habit.dart';

const Set<String> habitAllowlist = {
  'id',
  'name',
  'icon',
  'completedDates',
  'createdAt',
};

RecordOutcome _encodeHabit(Object key, Object raw) {
  final habit = asModel<Habit>(raw);
  if (habit == null) {
    return encodeMapRecord(key, raw, allowlist: habitAllowlist);
  }
  return RecordDraft(
    data: <String, Object?>{
      'id': habit.id,
      'name': habit.name,
      'icon': habit.icon,
      'completedDates': <Object?>[
        for (final date in habit.completedDates) SyncTime.iso(date),
      ],
      'createdAt': habit.createdAt,
    },
    updatedAt: SyncTime.iso(habit.createdAt),
  );
}

final List<BoxSpec> habitSpecs = <BoxSpec>[
  BoxSpec(
    box: 'habits',
    module: 'habits',
    schemaVersion: 1,
    privacyPolicyId: 'habits.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: habitAllowlist,
    encoder: _encodeHabit,
  ),
];

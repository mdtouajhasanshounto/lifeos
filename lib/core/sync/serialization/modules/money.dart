/// Phase 5 — money module serializers.
library;

import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/models/expense.dart';

const Set<String> _expenseAllowlist = {
  'id',
  'title',
  'amount',
  'category',
  'date',
  'isIncome',
  'note',
};

const Map<String, String> _expenseExcluded = {};

RecordOutcome _encodeExpense(Object key, Object raw) {
  final expense = asModel<Expense>(raw);
  if (expense == null) {
    return encodeMapRecord(
      key,
      raw,
      allowlist: _expenseAllowlist,
      excludedReasons: _expenseExcluded,
    );
  }
  return RecordDraft(
    data: <String, Object?>{
      'id': expense.id,
      'title': expense.title,
      'amount': expense.amount,
      'category': expense.category,
      'date': expense.date,
      'isIncome': expense.isIncome,
      if (expense.note != null) 'note': expense.note,
    },
    updatedAt: SyncTime.iso(expense.date),
  );
}

final List<BoxSpec> moneySpecs = <BoxSpec>[
  BoxSpec(
    box: 'expenses',
    module: 'money',
    schemaVersion: 1,
    privacyPolicyId: 'money.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _expenseAllowlist,
    encoder: _encodeExpense,
  ),
  BoxSpec(
    box: 'debts',
    module: 'money',
    schemaVersion: 1,
    privacyPolicyId: 'money.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: const {
      'id',
      'name',
      'amount',
      'kind',
      'date',
      'note',
      'settled',
    },
    encoder: (key, raw) => encodeMapRecord(
      key,
      raw,
      allowlist: const {
        'id',
        'name',
        'amount',
        'kind',
        'date',
        'note',
        'settled',
      },
    ),
  ),
  BoxSpec(
    box: 'prices',
    module: 'money',
    schemaVersion: 1,
    privacyPolicyId: 'money.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: const {'id', 'item', 'qty', 'unit', 'total', 'time', 'src'},
    encoder: (key, raw) => encodeMapRecord(
      key,
      raw,
      allowlist: const {'id', 'item', 'qty', 'unit', 'total', 'time', 'src'},
    ),
  ),
  BoxSpec(
    box: 'shopping_list',
    module: 'money',
    schemaVersion: 1,
    privacyPolicyId: 'money.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: const {'id', 'name', 'qty', 'unit', 'done', 'addedAt'},
    encoder: (key, raw) => encodeMapRecord(
      key,
      raw,
      allowlist: const {'id', 'name', 'qty', 'unit', 'done', 'addedAt'},
    ),
  ),
  BoxSpec(
    box: 'inventory',
    module: 'money',
    schemaVersion: 1,
    privacyPolicyId: 'money.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: const {'id', 'name', 'stock', 'unit', 'updatedAt'},
    encoder: (key, raw) => encodeMapRecord(
      key,
      raw,
      allowlist: const {'id', 'name', 'stock', 'unit', 'updatedAt'},
    ),
  ),
  BoxSpec(
    box: 'money_settings',
    module: 'money',
    schemaVersion: 1,
    privacyPolicyId: 'money.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    encoder: (key, raw) => encodeKeyValueRecord(
      key,
      raw,
      allowedKeys: const {'anomaly_note', 'budgets'},
    ),
  ),
  BoxSpec(
    box: 'market_items',
    module: 'money',
    schemaVersion: 1,
    privacyPolicyId: 'money.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    encoder: (key, raw) =>
        encodeKeyValueRecord(key, raw, allowedKeys: const {'custom'}),
  ),
];

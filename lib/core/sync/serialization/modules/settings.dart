/// Phase 5 — settings module serializer.
///
/// Only user-facing preferences are exported. `last_clipboard_text` is always
/// excluded (clipboard leak, Doc 03 §5.2).
library;

import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';

const Map<String, String> _settingsExclusions = {
  'last_clipboard_text': PrivacyPolicy.reasonClipboard,
};

final List<BoxSpec> settingsSpecs = <BoxSpec>[
  BoxSpec(
    box: 'settings',
    module: 'settings',
    schemaVersion: 1,
    privacyPolicyId: 'settings.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    excludedFields: _settingsExclusions,
    encoder: (key, raw) => encodeKeyValueRecord(
      key,
      raw,
      allowedKeys: const {'theme_index', 'home_mode', 'show_fish', 'budgets'},
      excludedReasons: _settingsExclusions,
    ),
  ),
];

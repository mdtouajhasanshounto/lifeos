/// নতুন feature bundle (জীবনের tools) serializer.
///
/// Sync হয়: ওষুধ, পানি, জন্মদিন, subscription, সঞ্চয়, কাজা, রমজান।
/// Sync হয় না (গোপন): document vault (`vault_docs`, `vault_lock`),
/// জরুরি তথ্য (`emergency`), অ্যাপ lock (`app_lock` — PIN hash)।
library;

import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';

const Map<String, String> _lifeToolsExclusions = {
  'vault_docs': 'vault_document_excluded',
  'vault_lock': PrivacyPolicy.reasonVaultPin,
  'emergency': 'emergency_info_excluded',
  'app_lock': PrivacyPolicy.reasonVaultPin,
};

final List<BoxSpec> lifeToolsSpecs = <BoxSpec>[
  BoxSpec(
    box: 'life_tools',
    module: 'life_tools',
    schemaVersion: 1,
    privacyPolicyId: 'life_tools.v1',
    idStrategy: IdStrategy.synthetic,
    allowlist: const {'key', 'value'},
    excludedFields: _lifeToolsExclusions,
    encoder: (key, raw) => encodeKeyValueRecord(
      key,
      raw,
      allowedKeys: const {
        'medicines',
        'water',
        'birthdays',
        'subscriptions',
        'savings_goals',
        'qaza',
        'qaza_history',
        'ramadan',
      },
      excludedReasons: _lifeToolsExclusions,
    ),
  ),
];

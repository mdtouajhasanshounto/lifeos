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
      allowedKeys: const {
        // ব্যবহারকারীর নিজের নাম (মূল পর্দার শুভেচ্ছা)।
        'user_name',
        'shibir_enabled',
        'shibir_reminder',
        'theme_index',
        'home_mode',
        'show_fish',
        'budgets',
        'bg_preset',
        'bg_custom',
        'bg_pattern',
        // AI পছন্দ (online চালু/বন্ধ + provider) — কোনো API key নয়,
        // শুধু ব্যবহারকারীর পছন্দ; নতুন ফোনে একইভাবে ফিরে আসে।
        'ai_online_enabled',
        'ai_provider',
        // Design pack, কাগজ/কালি/মার্জিনের রং, font ও ভাষার পছন্দ।
        'design_pack',
        'paper_color',
        'ink_color',
        'margin_color',
        'title_font',
        'body_font',
        'app_language',
        'digit_style',
        // লোগো/splash পর্দার style পছন্দ।
        'splash_style',
        // জুমুআ theme-এর switch ও রঙ জুটি।
        'friday_theme_enabled',
        'friday_color_pair',
        // রমজান theme-এর switch ও রঙ জুটি।
        'ramadan_theme_enabled',
        'ramadan_color_pair',
      },
      excludedReasons: _settingsExclusions,
    ),
  ),
];

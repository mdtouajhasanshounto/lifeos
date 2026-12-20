import 'package:flutter/material.dart';

import '../screens/ai_settings_screen.dart';
import '../services/ai_enhancer.dart';
import '../services/ai_settings.dart';
import '../theme/app_theme.dart';

/// যেখানে AI লাগবে, key না থাকলে বার্তা + AI পেজে যাওয়ার বোতাম।
/// প্রস্তুত থাকলে true; না থাকলে বার্তা দেখিয়ে false।
Future<bool> ensureAiReady(
  BuildContext context, {
  String feature = 'এই কাজে',
}) async {
  final readiness = await AiEnhancer.readiness();
  if (readiness == AiReadiness.ready) return true;
  if (!context.mounted) return false;
  await showAiKeyGate(context, readiness, feature: feature);
  return false;
}

Future<void> showAiKeyGate(
  BuildContext context,
  AiReadiness readiness, {
  String feature = 'এই কাজে',
}) async {
  final c = AppTheme.of(context);
  final provider = AiEnhancer.providerName(AiSettings.provider);
  final message = readiness == AiReadiness.onlineOff
      ? '$feature AI লাগবে, কিন্তু Online AI বন্ধ আছে। '
            'AI পেজ থেকে চালু করে নিজের key বসান।'
      : '$feature AI লাগবে, কিন্তু $provider key বসানো হয়নি। '
            'নিজের key বসালেই চলবে — key ফোনের সুরক্ষিত জায়গায় '
            'থাকবে, backup-এ যাবে না।';
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      decoration: BoxDecoration(
        color: c.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.key_rounded, color: c.highPriority, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'AI key লাগবে',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            message,
            style: TextStyle(
              fontSize: 14,
              height: 1.55,
              color: c.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const AiSettingsScreen(),
                      ),
                    );
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: c.highPriority,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'AI পেজে যান',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.textPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('এখন নয়'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

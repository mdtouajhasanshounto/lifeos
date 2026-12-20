import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/app_info.dart';
import 'package:lifeos/services/update_check.dart';
import 'package:lifeos/theme/app_theme.dart';

/// অ্যাপ খোলার পর পেছনে একবার (দিনে একবার) নতুন সংস্করণ দেখে;
/// থাকলে ছোট্ট dialog — download পেজ, পরে, বা এই সংস্করণ বাদ।
/// ব্যর্থ হলে কিছুই দেখায় না।
class UpdatePromptGate extends StatefulWidget {
  final Widget child;
  const UpdatePromptGate({super.key, required this.child});

  @override
  State<UpdatePromptGate> createState() => _UpdatePromptGateState();
}

class _UpdatePromptGateState extends State<UpdatePromptGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    // Splash/onboarding পার হওয়ার সময়টুকু দাও, তারপর জানাও।
    await Future<void>.delayed(const Duration(seconds: 3));
    if (!mounted) return;
    final settings = Hive.box('settings');
    final info = await UpdateCheck.autoCheck(settings);
    if (!mounted || info == null) return;
    await showUpdateDialog(context, info);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// নতুন সংস্করণের dialog — About-এর হাতে check থেকেও এটাই আসে।
Future<void> showUpdateDialog(BuildContext context, UpdateInfo info) {
  final c = AppTheme.of(context);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: c.cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Row(
        children: [
          Icon(Icons.system_update_rounded, color: c.glow, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'নতুন সংস্করণ এসেছে',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
          ),
        ],
      ),
      content: Text(
        'LifeOS ${info.version} তৈরি — আপনার কাছে আছে '
        '${AppInfo.version}। Download করে uninstall না করে '
        'install করলেই data থেকে যাবে।',
        style: TextStyle(fontSize: 13.5, height: 1.5, color: c.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await UpdateCheck.skipVersion(Hive.box('settings'), info.version);
            if (dialogContext.mounted) Navigator.of(dialogContext).pop();
          },
          child: const Text('এই সংস্করণ বাদ দিন'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('পরে'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            AppInfo.openUrl(info.url);
          },
          style: FilledButton.styleFrom(
            backgroundColor: c.glow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text('Download'),
        ),
      ],
    ),
  );
}

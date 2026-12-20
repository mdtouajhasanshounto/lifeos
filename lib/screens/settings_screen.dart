import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/core/sync/ui/sync_route.dart' show openBackupSync;
import 'package:lifeos/features/task_manager/screens/taskflow_reminders_screen.dart';
import 'package:lifeos/phonex/app_lock_screen.dart';
import 'package:lifeos/phonex/phonex_screen.dart';
import 'package:lifeos/screens/deen/deen_home_screen.dart';
import 'package:lifeos/screens/deen/salah_screen.dart';
import 'package:lifeos/screens/ai_settings_screen.dart';
import 'package:lifeos/screens/onboarding_screen.dart';
import 'package:lifeos/services/app_info.dart';
import 'package:lifeos/services/update_check.dart';
import 'package:lifeos/widgets/update_prompt.dart';
import 'package:lifeos/screens/deen/shibir_report_screen.dart';
import 'package:lifeos/services/shibir_report.dart';
import 'package:lifeos/services/adhkar_progress.dart';
import 'package:lifeos/services/ai_settings.dart';
import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/user_name.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/friday_theme.dart';
import 'package:lifeos/theme/ramadan_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/dot_matrix.dart';
import 'package:lifeos/widgets/multi_box_listenable.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';
import 'package:lifeos/widgets/theme_engine_screen.dart';
import 'package:lifeos/features/life_tools/app_lock_gate.dart';
import 'package:lifeos/features/life_tools/life_tools_hub.dart';
import 'package:lifeos/features/life_tools/life_tools_screens2.dart';

/// একটাই Settings পর্দা — খোঁজা + ভাগ করা চিকন কার্ড।
/// ছড়িয়ে থাকা settings (More, theme engine, নামাজ, sync) এখান থেকে
/// পৌঁছানো যায়; পুরনো route আগের মতোই আছে। বদলালেই সঙ্গে সঙ্গে save।
/// Settings খোঁজায় মিল আছে কিনা।
bool settingsMatches(String query, String title, String keywords) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return title.toLowerCase().contains(q) || keywords.toLowerCase().contains(q);
}

class SettingsScreen extends StatefulWidget {
  final ValueNotifier<int> themeIndex;
  const SettingsScreen({super.key, required this.themeIndex});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsEntry {
  final IconData icon;
  final String title;
  final String keywords;
  final CardDecor decor;
  final String Function(Box<dynamic> settings) status;
  final Widget Function(BuildContext context) page;
  const _SettingsEntry({
    required this.icon,
    required this.title,
    required this.keywords,
    required this.decor,
    required this.status,
    required this.page,
  });
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _query = '';

  List<_SettingsEntry> get _entries => [
    _SettingsEntry(
      icon: Icons.person_outline_rounded,
      title: 'আমার নাম',
      keywords: 'নাম name শুভেচ্ছা greeting profile',
      decor: CardDecor.flower,
      status: (_) => UserName.name.isEmpty
          ? 'নাম বসানো হয়নি · সাধারণ শুভেচ্ছা'
          : UserName.name,
      page: (_) => const _UserNamePage(),
    ),
    _SettingsEntry(
      icon: Icons.assignment_outlined,
      title: 'শিবির রিপোর্ট',
      keywords: 'শিবির shibir রিপোর্ট report ফরম পরিকল্পনা দায়িত্বশীল',
      decor: CardDecor.leaf,
      status: (_) => ShibirStore.enabled
          ? 'চালু · Workspace ও দ্বীনে দেখাবে'
          : 'বন্ধ · চালু করলেই দেখাবে',
      page: (_) => const _ShibirPage(),
    ),
    _SettingsEntry(
      icon: Icons.palette_outlined,
      title: 'Theme ও Design',
      keywords: 'theme design glass খাতা notebook কালো বিন্দু dot রং font কাগজ কালি splash লোগো স্ক্রিন',
      decor: CardDecor.flower,
      status: (box) {
        final d = DesignSettings.read(box);
        final pack = switch (d.pack) {
          DesignPack.notebook => 'হাতে লেখা খাতা',
          DesignPack.dot => 'কালো বিন্দু',
          DesignPack.glass => 'Glass',
        };
        return '$pack · ${DesignSettings.fontById(d.titleFontId).label}';
      },
      page: (_) => _ThemeDesignPage(themeIndex: widget.themeIndex),
    ),
    _SettingsEntry(
      icon: Icons.mosque_rounded,
      title: 'নামাজ ও দ্বীন',
      keywords: 'নামাজ সালাত alarm অবস্থান auto silent আরবি font মাযহাব',
      decor: CardDecor.leaf,
      status: (_) =>
          '${DeenStore.placeName ?? 'অবস্থান বসানো হয়নি'} · '
          '${DeenStore.alarmFullScreen ? 'full-screen alarm' : 'heads-up'}',
      page: (_) => const _PrayerDeenPage(),
    ),
    _SettingsEntry(
      icon: Icons.notifications_rounded,
      title: 'Notification',
      keywords: 'notification reminder রিমাইন্ডার অনুমতি exact alarm',
      decor: CardDecor.butterfly,
      status: (_) => DeenStore.notifEnabled
          ? 'নামাজের notification চালু'
          : 'নামাজের notification বন্ধ',
      page: (_) => const _NotificationPage(),
    ),
    _SettingsEntry(
      icon: Icons.lock_rounded,
      title: 'নিরাপত্তা',
      keywords: 'app lock pin নিরাপত্তা phonex privacy',
      decor: CardDecor.leaf,
      status: (_) => AppLockConfig.enabled
          ? 'অ্যাপ lock চালু · App Lock, PhoneX'
          : 'অ্যাপ lock বন্ধ · App Lock, PhoneX',
      page: (_) => const _SecurityPage(),
    ),
    _SettingsEntry(
      icon: Icons.cloud_done_rounded,
      title: 'Backup & Sync',
      keywords: 'backup sync github restore খাতা',
      decor: CardDecor.flower,
      status: (_) => 'encrypted GitHub backup',
      page: (_) => const _BackupSyncPage(),
    ),
    _SettingsEntry(
      icon: Icons.auto_awesome_rounded,
      title: 'AI',
      keywords: 'ai gemini gpt online',
      decor: CardDecor.butterfly,
      status: (_) => AiSettings.onlineEnabled
          ? 'Online চালু · ${AiSettings.provider == AiSettings.openai ? 'GPT' : 'Gemini'}'
          : 'Offline বট',
      page: (_) => const _AiPage(),
    ),
    _SettingsEntry(
      icon: Icons.health_and_safety_rounded,
      title: 'জীবনের tools',
      keywords:
          'ওষুধ পানি জন্মদিন vault subscription সঞ্চয় জরুরি কাজা রমজান widget',
      decor: CardDecor.flower,
      status: (_) => 'ওষুধ, সঞ্চয়, কাজা, vault, জরুরি কার্ড',
      page: (_) => const LifeToolsHubScreen(),
    ),
    _SettingsEntry(
      icon: Icons.language_rounded,
      title: 'ভাষা ও সংখ্যা',
      keywords: 'ভাষা language বাংলা english সংখ্যা digit',
      decor: CardDecor.bird,
      status: (box) =>
          '${box.get('app_language', defaultValue: 'bn') == 'en' ? 'English' : 'বাংলা'} · '
          '${box.get('digit_style', defaultValue: 'bn') == 'en' ? '123' : '১২৩'}',
      page: (_) => const _LanguagePage(),
    ),
    _SettingsEntry(
      icon: Icons.info_outline_rounded,
      title: 'About',
      keywords: 'about version সংস্করণ lifeos',
      decor: CardDecor.leaf,
      status: (_) => 'LifeOS ${AppInfo.version}',
      page: (_) => const _AboutPage(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final entries = _entries
        .where((e) => settingsMatches(_query, e.title, e.keywords))
        .toList();
    return AppBackground(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(title: 'Settings', subtitle: 'সব সেটিংস এক জায়গায়'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Settings খুঁজুন…',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  filled: true,
                  fillColor: c.notebook
                      ? c.cardColor
                      : Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.07),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: c.textSecondary.withValues(alpha: 0.25),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: c.textSecondary.withValues(alpha: 0.25),
                    ),
                  ),
                  isDense: true,
                ),
              ),
            ),
            Expanded(
              child: entries.isEmpty
                  ? Center(
                      child: Text(
                        'কিছু পাওয়া যায়নি',
                        style: TextStyle(color: c.textSecondary),
                      ),
                    )
                  // status আসে settings ছাড়াও deen_settings (নামাজ/
                  // notification) ও life_tools (app lock) থেকে — সব
                  // শুনতে হবে, নইলে বদল সঙ্গে সঙ্গে দেখায় না।
                  : MultiBoxListenable.boxes(
                      names: const ['settings', 'deen_settings', 'life_tools'],
                      builder: (context) => ListView.separated(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 9),
                        itemBuilder: (context, i) {
                          final e = entries[i];
                          return SlimGlassCard(
                            icon: e.icon,
                            title: e.title,
                            subtitle: e.status(Hive.box('settings')),
                            accent: c.glow,
                            decor: e.decor,
                            order: i,
                            onTap: () async {
                              await Navigator.of(context)
                                  .push(MaterialPageRoute(builder: e.page));
                              // ফিরে এলে status নতুন করে পড়ো।
                              if (mounted) setState(() {});
                            },
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  final String subtitle;
  const _Header({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// ভেতরের পর্দার কাঠামো — header + scroll তালিকা।
class _SettingsPage extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> children;
  const _SettingsPage({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(title: title, subtitle: subtitle),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _sectionTitle(BuildContext context, String text) {
  final c = AppTheme.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
        color: c.textSecondary,
      ),
    ),
  );
}

/// বেছে নেওয়ার chip — হালকা radius, পুরো গোল নয়।
Widget _choiceChip(
  BuildContext context, {
  required String label,
  required bool selected,
  required VoidCallback onTap,
  Color? swatch,
  String? fontFamily,
}) {
  final c = AppTheme.of(context);
  return GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: selected
            ? c.glow.withValues(alpha: c.notebook ? 0.18 : 0.22)
            : (c.notebook
                  ? c.cardColor
                  : Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.06)),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected ? c.glow : c.textSecondary.withValues(alpha: 0.3),
          width: selected ? 1.6 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (swatch != null) ...[
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: swatch,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: c.textSecondary.withValues(alpha: 0.4),
                ),
              ),
            ),
            const SizedBox(width: 7),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              color: c.textPrimary,
              fontFamily: fontFamily,
            ),
          ),
          if (selected) ...[
            const SizedBox(width: 5),
            Icon(Icons.check_rounded, size: 14, color: c.glow),
          ],
        ],
      ),
    ),
  );
}

Widget _linkCard(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
  int order = 0,
  CardDecor decor = CardDecor.flower,
}) {
  final c = AppTheme.of(context);
  return Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: SlimGlassCard(
      icon: icon,
      title: title,
      subtitle: subtitle,
      accent: c.glow,
      decor: decor,
      order: order,
      onTap: onTap,
    ),
  );
}

// ─── Theme ও Design ────────────────────────────────────────────────────────

/// নিজের নাম বসানো — মূল পর্দার শুভেচ্ছায় দেখায়। নাম না থাকলে
/// সাধারণ শুভেচ্ছা, কারও নাম নয়।
class _UserNamePage extends StatefulWidget {
  const _UserNamePage();

  @override
  State<_UserNamePage> createState() => _UserNamePageState();
}

class _UserNamePageState extends State<_UserNamePage> {
  late final _ctrl = TextEditingController(text: UserName.name);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await UserName.save(_ctrl.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          UserName.name.isEmpty ? 'নাম সরানো হয়েছে' : 'নাম save হয়েছে',
        ),
      ),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return _SettingsPage(
      title: 'আমার নাম',
      subtitle: 'মূল পর্দার শুভেচ্ছায় দেখাবে',
      children: [
        _sectionTitle(context, 'নাম'),
        TextField(
          controller: _ctrl,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          style: TextStyle(color: c.textPrimary),
          decoration: InputDecoration(
            hintText: 'আপনার নাম লিখুন',
            hintStyle: TextStyle(color: c.textSecondary),
            prefixIcon: Icon(
              Icons.person_outline_rounded,
              color: c.textSecondary,
            ),
            filled: true,
            fillColor: c.cardColor.withValues(alpha: 0.6),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Save'),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: () async {
                _ctrl.clear();
                await _save();
              },
              child: const Text('নাম সরাও'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'নাম না বসালে মূল পর্দায় শুধু "আসসালামু আলাইকুম" দেখাবে। '
          'নাম backup sync-এও যাবে।',
          style: TextStyle(fontSize: 12, color: c.textSecondary, height: 1.5),
        ),
      ],
    );
  }
}

// ─── শিবির রিপোর্ট ─────────────────────────────────────────────────────────
class _ShibirPage extends StatefulWidget {
  const _ShibirPage();

  @override
  State<_ShibirPage> createState() => _ShibirPageState();
}

class _ShibirPageState extends State<_ShibirPage> {
  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return _SettingsPage(
      title: 'শিবির রিপোর্ট',
      subtitle: 'ব্যক্তিগত রিপোর্ট ফরম, পরিকল্পনা, দায়িত্বশীলের সই',
      children: [
        _sectionTitle(context, 'চালু / বন্ধ'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            'শিবির রিপোর্ট দেখাও',
            style: TextStyle(color: c.textPrimary),
          ),
          subtitle: Text(
            'বন্ধ থাকলে Workspace বা দ্বীন পর্দায় এই option দেখাবে না। '
            'আগের data মুছবে না।',
            style: TextStyle(color: c.textSecondary, fontSize: 12),
          ),
          value: ShibirStore.enabled,
          onChanged: (v) async {
            await ShibirStore.setEnabled(v);
            await DeenNotifications.scheduleShibirReminder();
            if (mounted) setState(() {});
          },
        ),
        if (ShibirStore.enabled) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'রাতে মনে করানো',
              style: TextStyle(color: c.textPrimary),
            ),
            subtitle: Text(
              'রাত ৯:৩০-এ আজকের রিপোর্ট পূরণের reminder',
              style: TextStyle(color: c.textSecondary, fontSize: 12),
            ),
            value: ShibirStore.reminderEnabled,
            onChanged: (v) async {
              await ShibirStore.setReminder(v);
              await DeenNotifications.scheduleShibirReminder();
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ShibirReportScreen()),
            ),
            icon: const Icon(Icons.assignment_outlined),
            label: const Text('রিপোর্ট খুলুন'),
          ),
        ],
      ],
    );
  }
}

class _ThemeDesignPage extends StatelessWidget {
  final ValueNotifier<int> themeIndex;
  const _ThemeDesignPage({required this.themeIndex});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return _SettingsPage(
      title: 'Theme ও Design',
      subtitle: 'Glass / হাতে লেখা খাতা / কালো বিন্দু, রং, font',
      children: [
        ValueListenableBuilder(
          valueListenable: Hive.box('settings').listenable(
            keys: [
              ...DesignSettings.keys,
              ...FridayTheme.keys,
              ...RamadanTheme.keys,
            ],
          ),
          builder: (context, Box<dynamic> box, _) {
            final d = DesignSettings.read(box);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle(context, 'DESIGN PACK'),
                Row(
                  children: [
                    Expanded(
                      child: _PackPreview(
                        title: 'Glass',
                        subtitle: 'স্বচ্ছ কার্ড, আলোর ভাব',
                        selected: d.pack == DesignPack.glass,
                        pack: DesignPack.glass,
                        onTap: () =>
                            DesignSettings.savePack(box, DesignPack.glass),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _PackPreview(
                        title: 'হাতে লেখা খাতা',
                        subtitle: 'কাগজ, টানা লাইন, কালি',
                        selected: d.pack == DesignPack.notebook,
                        pack: DesignPack.notebook,
                        paper: d.paper,
                        ink: d.ink,
                        margin: d.margin,
                        onTap: () =>
                            DesignSettings.savePack(box, DesignPack.notebook),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _PackPreview(
                        key: const Key('pack-dot'),
                        title: 'কালো বিন্দু',
                        subtitle: 'কালো কার্ড, লাল বিন্দু',
                        selected: d.pack == DesignPack.dot,
                        pack: DesignPack.dot,
                        onTap: () =>
                            DesignSettings.savePack(box, DesignPack.dot),
                      ),
                    ),
                  ],
                ),
                _sectionTitle(context, 'থিমের রং'),
                ValueListenableBuilder<int>(
                  valueListenable: themeIndex,
                  builder: (context, current, _) => Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < AppColors.themes.length; i++)
                        _choiceChip(
                          context,
                          label: AppColors.themeNames[i],
                          swatch: AppColors.themes[i].primary,
                          selected: i == current,
                          onTap: () => themeIndex.value = i,
                        ),
                    ],
                  ),
                ),
                _sectionTitle(context, 'জুমুআর THEME'),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'শুক্রবারের unique theme',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'বৃহস্পতিবার মাগরিব থেকে শুক্রবার মাগরিব '
                            'নিজে চালু হবে। অন্য দিনে set করা যাবে না।',
                            style: TextStyle(
                              fontSize: 12,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: FridayTheme.enabled(box),
                      onChanged: (v) => box.put(FridayTheme.enabledKey, v),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < FridayTheme.pairs.length; i++)
                      _choiceChip(
                        context,
                        label: FridayTheme.pairs[i].name,
                        swatch: FridayTheme.pairs[i].accent,
                        selected:
                            ((box.get(
                                  FridayTheme.colorKey,
                                  defaultValue: 0,
                                ) as num?)?.toInt() ??
                                0) ==
                            i,
                        onTap: () => box.put(FridayTheme.colorKey, i),
                      ),
                  ],
                ),
                _sectionTitle(context, 'রমজানের THEME'),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'রমজানের unique theme',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'রমজান মাসে নিজে চালু হবে (আগের সন্ধ্যা '
                            'মাগরিব থেকে শেষ ইফতার পর্যন্ত)। '
                            'রমজানের শুক্রবারে এই theme-ই থাকবে।',
                            style: TextStyle(
                              fontSize: 12,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: RamadanTheme.enabled(box),
                      onChanged: (v) => box.put(RamadanTheme.enabledKey, v),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < RamadanTheme.pairs.length; i++)
                      _choiceChip(
                        context,
                        label: RamadanTheme.pairs[i].name,
                        swatch: RamadanTheme.pairs[i].accent,
                        selected:
                            ((box.get(
                                  RamadanTheme.colorKey,
                                  defaultValue: 0,
                                ) as num?)?.toInt() ??
                                0) ==
                            i,
                        onTap: () => box.put(RamadanTheme.colorKey, i),
                      ),
                  ],
                ),
                _sectionTitle(context, 'লোগো স্ক্রিন (SPLASH)'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in SplashStyle.values)
                      _choiceChip(
                        context,
                        label: SplashSettings.labels[s]!,
                        selected: SplashSettings.read(box) == s,
                        onTap: () => SplashSettings.save(box, s),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'অ্যাপ খুললে প্রথমে এই পর্দাটা দেখাবে। '
                  'Theme অনুযায়ী রাখলে Glass pack-এ Glass, '
                  'খাতা pack-এ খাতা, কালো বিন্দু pack-এ কালো বিন্দু '
                  'style আসবে।',
                  style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                ),
                if (d.pack == DesignPack.notebook) ...[
                  _sectionTitle(context, 'কাগজের রং'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final choice in DesignSettings.paperColors)
                        _choiceChip(
                          context,
                          label: choice.name,
                          swatch: choice.color,
                          selected: d.paper == choice.color,
                          onTap: () =>
                              box.put('paper_color', choice.color.toARGB32()),
                        ),
                    ],
                  ),
                  _sectionTitle(context, 'কালির রং'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final choice in DesignSettings.inkColors)
                        _choiceChip(
                          context,
                          label: choice.name,
                          swatch: choice.color,
                          selected: d.ink == choice.color,
                          onTap: () =>
                              box.put('ink_color', choice.color.toARGB32()),
                        ),
                    ],
                  ),
                  _sectionTitle(context, 'মার্জিনের রং'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final choice in DesignSettings.marginColors)
                        _choiceChip(
                          context,
                          label: choice.name,
                          swatch: choice.color,
                          selected: d.margin == choice.color,
                          onTap: () =>
                              box.put('margin_color', choice.color.toARGB32()),
                        ),
                    ],
                  ),
                ],
                _sectionTitle(context, 'BACKGROUND ও DESIGN'),
                _linkCard(
                  context,
                  icon: Icons.palette_outlined,
                  title: 'Theme Engine',
                  subtitle: 'background রং, pattern ও design pack',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ThemeEngineScreen(themeIndex: themeIndex),
                    ),
                  ),
                ),
                _sectionTitle(context, 'TITLE FONT'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in DesignSettings.fonts)
                      _choiceChip(
                        context,
                        label: f.label,
                        fontFamily: f.family,
                        selected: d.titleFontId == f.id,
                        onTap: () => box.put('title_font', f.id),
                      ),
                  ],
                ),
                _sectionTitle(context, 'ভেতরের লেখার FONT'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in DesignSettings.fonts)
                      _choiceChip(
                        context,
                        label: f.label,
                        fontFamily: f.family,
                        selected: d.bodyFontId == f.id,
                        onTap: () => box.put('body_font', f.id),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  DesignSettings.fontById(d.titleFontId).sample,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                    fontFamily: d.titleFamily,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'ভেতরের লেখা এমন দেখাবে — ${DesignSettings.fontById(d.bodyFontId).sample}',
                  style: TextStyle(
                    fontSize: 13,
                    color: c.textSecondary,
                    fontFamily: d.bodyFamily,
                  ),
                ),
                _sectionTitle(context, 'আরবি FONT'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _choiceChip(
                      context,
                      label: 'Amiri',
                      selected: DeenStore.arabicFont == 'Amiri',
                      onTap: () => DeenStore.saveArabicFont('Amiri'),
                    ),
                    _choiceChip(
                      context,
                      label: 'Scheherazade New',
                      selected: DeenStore.arabicFont == 'ScheherazadeNew',
                      onTap: () => DeenStore.saveArabicFont('ScheherazadeNew'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
                  style: TextStyle(
                    fontSize: 22,
                    color: c.textPrimary,
                    fontFamily: DeenStore.arabicFont,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Pack-এর ছোট্ট নমুনা কার্ড।
class _PackPreview extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final DesignPack pack;
  final Color? paper;
  final Color? ink;
  final Color? margin;
  final VoidCallback onTap;
  const _PackPreview({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.pack,
    required this.onTap,
    this.paper,
    this.ink,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final notebook = pack == DesignPack.notebook;
    final dot = pack == DesignPack.dot;
    final paperColor = paper ?? const Color(0xFFFDF6E3);
    final inkColor = ink ?? const Color(0xFF3D2C1E);
    final fg = notebook
        ? inkColor
        : dot
        ? const Color(0xFFF2F2F5)
        : c.textPrimary;
    final fgSoft = notebook
        ? inkColor.withValues(alpha: 0.65)
        : dot
        ? const Color(0xFFA9ABB5)
        : c.textSecondary;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        height: 118,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: notebook
              ? paperColor
              : dot
              ? const Color(0xFF202127)
              : c.surfaceColor.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? (dot ? const Color(0xFFFF7A6B) : c.glow)
                : c.textSecondary.withValues(alpha: 0.3),
            width: selected ? 2 : 1,
          ),
        ),
        child: Stack(
          children: [
            if (dot)
              const Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: DotGridPainter(
                      color: Color(0x1AFFFFFF),
                      spacing: 12,
                      radius: 1.2,
                    ),
                  ),
                ),
              ),
            if (notebook) ...[
              Positioned(
                left: 14,
                top: 0,
                bottom: 0,
                child: Container(
                  width: 1,
                  color: (margin ?? const Color(0xFFDC7878)).withValues(
                    alpha: 0.6,
                  ),
                ),
              ),
              for (var i = 1; i < 4; i++)
                Positioned(
                  left: 0,
                  right: 0,
                  top: i * 26.0,
                  child: Container(
                    height: 1,
                    color: const Color(0xFF7896C8).withValues(alpha: 0.3),
                  ),
                ),
            ],
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (dot)
                      const DotMatrixText(
                        '01',
                        height: 15,
                        accentColor: Color(0xFFFF7A6B),
                        accentFrom: 1,
                      )
                    else
                      Icon(
                        notebook
                            ? Icons.edit_note_rounded
                            : Icons.blur_on_rounded,
                        size: 20,
                        color: notebook ? inkColor : c.glow,
                      ),
                    const Spacer(),
                    if (selected)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 18,
                        color: dot ? const Color(0xFFFF7A6B) : c.glow,
                      ),
                  ],
                ),
                const Spacer(),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: fgSoft),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─── নামাজ ও দ্বীন ─────────────────────────────────────────────────────────

class _PrayerDeenPage extends StatelessWidget {
  const _PrayerDeenPage();

  void _save({
    bool? fullScreen,
    bool? waqt,
    bool? forbidden,
    bool? ramadan,
    String? autoSilentMode,
    int? autoSilentMinutes,
  }) {
    DeenStore.saveAlarmSettings(
      fullScreen: fullScreen ?? DeenStore.alarmFullScreen,
      waqt: waqt ?? DeenStore.alarmWaqt,
      forbidden: forbidden ?? DeenStore.alarmForbidden,
      ramadan: ramadan ?? DeenStore.alarmRamadan,
      autoSilentMode: autoSilentMode ?? DeenStore.autoSilentMode,
      autoSilentMinutes: autoSilentMinutes ?? DeenStore.autoSilentMinutes,
    );
    unawaited(DeenNotifications.rescheduleAll());
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return _SettingsPage(
      title: 'নামাজ ও দ্বীন',
      subtitle: 'অবস্থান, alarm, auto silent',
      children: [
        _linkCard(
          context,
          icon: Icons.mosque_rounded,
          title: 'নামাজ পর্দা',
          subtitle:
              '${DeenStore.placeName ?? 'অবস্থান বসানো হয়নি'} · সময় ও marking',
          onTap: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const SalahScreen())),
        ),
        _linkCard(
          context,
          icon: Icons.nights_stay_rounded,
          title: 'দ্বীন হোম',
          subtitle: 'কুরআন, দুআ, হাদিস, তাসবিহ',
          decor: CardDecor.leaf,
          order: 1,
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const DeenHomeScreen())),
        ),
        ValueListenableBuilder(
          valueListenable: Hive.box('deen_settings').listenable(),
          builder: (context, Box<dynamic> box, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle(context, 'ALARM'),
              _SwitchRow(
                title: 'Full-screen alarm',
                subtitle: 'বন্ধ থাকলে শুধু উপরে notification',
                value: DeenStore.alarmFullScreen,
                onChanged: (v) => _save(fullScreen: v),
              ),
              _SwitchRow(
                title: 'ওয়াক্তের alarm',
                subtitle: 'প্রতিটা ওয়াক্ত শুরুতে',
                value: DeenStore.alarmWaqt,
                onChanged: (v) => _save(waqt: v),
              ),
              _SwitchRow(
                title: 'নিষিদ্ধ সময়ের alarm',
                subtitle: 'নিষিদ্ধ সময় শুরুতে',
                value: DeenStore.alarmForbidden,
                onChanged: (v) => _save(forbidden: v),
              ),
              _SwitchRow(
                title: 'রমজানের alarm',
                subtitle: 'সেহরি ও ইফতারে',
                value: DeenStore.alarmRamadan,
                onChanged: (v) => _save(ramadan: v),
              ),
              _sectionTitle(context, 'AUTO SILENT'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (value, label) in const [
                    ('off', 'বন্ধ'),
                    ('vibrate', 'শুধু vibrate'),
                    ('silent', 'পুরো silent'),
                  ])
                    _choiceChip(
                      context,
                      label: label,
                      selected: DeenStore.autoSilentMode == value,
                      onTap: () => _save(autoSilentMode: value),
                    ),
                ],
              ),
              if (DeenStore.autoSilentMode != 'off') ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (minutes, label) in const [
                      (15, '১৫ মিনিট'),
                      (30, '৩০ মিনিট'),
                      (0, 'পুরো ওয়াক্ত'),
                    ])
                      _choiceChip(
                        context,
                        label: label,
                        selected: DeenStore.autoSilentMinutes == minutes,
                        onTap: () => _save(autoSilentMinutes: minutes),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'হিসাবের পদ্ধতি ও মাযহাব নামাজ পর্দার settings থেকে বদলানো যাবে।',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: c.notebook
              ? c.cardColor
              : Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: c.notebook
                ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.3)
                : c.textSecondary.withValues(alpha: 0.2),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

// ─── Notification ──────────────────────────────────────────────────────────

class _NotificationPage extends StatelessWidget {
  const _NotificationPage();

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return _SettingsPage(
      title: 'Notification',
      subtitle: 'অনুমতি ও reminder',
      children: [
        FutureBuilder<(bool, bool)>(
          future: () async {
            return (
              await DeenNotifications.notificationsEnabled(),
              await DeenNotifications.exactAllowed(),
            );
          }(),
          builder: (context, snap) {
            final (enabled, exact) = snap.data ?? (false, false);
            return Column(
              children: [
                _linkCard(
                  context,
                  icon: Icons.notifications_rounded,
                  title: 'Notification অনুমতি',
                  subtitle: snap.hasData
                      ? (enabled
                            ? 'চালু আছে ✓'
                            : 'বন্ধ আছে — নামাজ পর্দা থেকে চালু করুন')
                      : 'যাচাই হচ্ছে…',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SalahScreen()),
                  ),
                ),
                _linkCard(
                  context,
                  icon: Icons.alarm_rounded,
                  title: 'Exact alarm',
                  subtitle: snap.hasData
                      ? (exact
                            ? 'ঠিক সময়ে বাজবে ✓'
                            : 'অনুমতি নেই — দেরি হতে পারে')
                      : 'যাচাই হচ্ছে…',
                  decor: CardDecor.butterfly,
                  order: 1,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SalahScreen()),
                  ),
                ),
              ],
            );
          },
        ),
        ValueListenableBuilder(
          valueListenable: Hive.box('deen_settings').listenable(),
          builder: (context, Box<dynamic> box, _) => _SwitchRow(
            title: 'নামাজের notification',
            subtitle: 'প্রতিটা ওয়াক্তে মনে করিয়ে দেবে',
            value: DeenStore.notifEnabled,
            onChanged: (v) {
              DeenStore.saveNotifSettings(
                enabled: v,
                toggles: {
                  for (final p in DeenStore.prayers)
                    p: DeenStore.waqtEnabled(p),
                },
              );
              unawaited(DeenNotifications.rescheduleAll());
            },
          ),
        ),
        ValueListenableBuilder(
          valueListenable: Hive.box('deen_settings').listenable(),
          builder: (context, Box<dynamic> box, _) => _SwitchRow(
            title: 'সকাল-সন্ধ্যার যিকির মনে করানো',
            subtitle: 'ফজর ও আসরের পর, শেষ হয়ে গেলে আর নয়',
            value: AdhkarProgress.reminderEnabled,
            onChanged: (v) {
              AdhkarProgress.saveReminderEnabled(v);
              unawaited(DeenNotifications.rescheduleAll());
            },
          ),
        ),
        const SizedBox(height: 6),
        _linkCard(
          context,
          icon: Icons.fact_check_rounded,
          title: 'কাজের reminder',
          subtitle: 'আসন্ন reminder, snooze, বাদ দেওয়া',
          decor: CardDecor.leaf,
          order: 2,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const Scaffold(
                backgroundColor: Colors.transparent,
                body: SafeArea(child: TaskflowRemindersView()),
              ),
            ),
          ),
        ),
        Text(
          'তাসবিহর daily reminder তাসবিহ পর্দা থেকে বসানো যায়।',
          style: TextStyle(fontSize: 12, color: c.textSecondary),
        ),
      ],
    );
  }
}

// ─── নিরাপত্তা / Backup / AI / ভাষা ─────────────────────────────────────────

class _SecurityPage extends StatelessWidget {
  const _SecurityPage();

  @override
  Widget build(BuildContext context) {
    return _SettingsPage(
      title: 'নিরাপত্তা',
      subtitle: 'App Lock ও PhoneX',
      children: [
        _linkCard(
          context,
          icon: Icons.lock_rounded,
          title: 'App Lock',
          subtitle: 'প্রতি অ্যাপ আলাদা PIN',
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const AppLockScreen())),
        ),
        _linkCard(
          context,
          icon: Icons.fingerprint_rounded,
          title: 'পুরো অ্যাপের lock',
          subtitle: AppLockConfig.enabled
              ? 'চালু আছে — PIN/fingerprint'
              : 'PIN/fingerprint দিয়ে LifeOS তালা দাও',
          decor: CardDecor.butterfly,
          order: 1,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const AppLockSettingsScreen()),
          ),
        ),
        _linkCard(
          context,
          icon: Icons.monitor_heart_rounded,
          title: 'PhoneX',
          subtitle: 'Device intelligence, ব্যাটারি, usage',
          decor: CardDecor.bird,
          order: 2,
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const PhonexScreen())),
        ),
      ],
    );
  }
}

class _BackupSyncPage extends StatelessWidget {
  const _BackupSyncPage();

  @override
  Widget build(BuildContext context) {
    return _SettingsPage(
      title: 'Backup & Sync',
      subtitle: 'সব data GitHub-এ ও offline-এ',
      children: [
        _linkCard(
          context,
          icon: Icons.cloud_done_rounded,
          title: 'Backup & Sync খুলুন',
          subtitle: 'setup, অবস্থা, restore — খাতা design-এ',
          onTap: () => unawaited(openBackupSync(context)),
        ),
      ],
    );
  }
}

class _AiPage extends StatelessWidget {
  const _AiPage();

  @override
  Widget build(BuildContext context) {
    return const _SettingsPage(
      title: 'AI সেটিংস',
      subtitle: 'নিজের API key দিয়ে AI চালান',
      children: [AiSettingsBody()],
    );
  }
}

class _AboutPage extends StatefulWidget {
  const _AboutPage();

  @override
  State<_AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<_AboutPage> {
  bool _checking = false;
  String? _checkResult;

  Future<void> _checkUpdate() async {
    setState(() {
      _checking = true;
      _checkResult = null;
    });
    final info = await UpdateCheck.fetchLatest();
    await UpdateCheck.markChecked(Hive.box('settings'));
    if (!mounted) return;
    setState(() => _checking = false);
    if (info == null) {
      setState(
        () => _checkResult =
            'নতুন সংস্করণ নেই, অথবা internet/repo পাওয়া যায়নি।',
      );
    } else {
      await showUpdateDialog(context, info);
    }
  }

  Widget _linkRow(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final c = AppTheme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: c.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.textSecondary.withValues(alpha: 0.18)),
      ),
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          onTap: onTap,
          leading: Icon(icon, color: c.glow, size: 22),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
          trailing: Icon(
            Icons.open_in_new_rounded,
            size: 16,
            color: c.textSecondary,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return _SettingsPage(
      title: 'About',
      subtitle: 'LifeOS',
      children: [
        const SizedBox(height: 24),
        Icon(Icons.auto_awesome_rounded, color: c.glow, size: 34),
        const SizedBox(height: 10),
        Text(
          'LifeOS',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: 2,
            color: c.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Personal Life Operating System',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: c.textSecondary),
        ),
        const SizedBox(height: 4),
        Text(
          'সংস্করণ ${AppInfo.version}',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11.5,
            color: c.textSecondary.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(height: 22),
        _linkRow(
          context,
          icon: Icons.language_rounded,
          title: 'Website',
          subtitle: AppInfo.websiteUrl,
          onTap: () => AppInfo.openUrl(AppInfo.websiteUrl),
        ),
        _linkRow(
          context,
          icon: Icons.shield_rounded,
          title: 'Privacy',
          subtitle: 'আপনার data কোথায় থাকে',
          onTap: () => AppInfo.openUrl(AppInfo.privacyUrl),
        ),
        _linkRow(
          context,
          icon: Icons.code_rounded,
          title: 'GitHub',
          subtitle: AppInfo.githubUrl,
          onTap: () => AppInfo.openUrl(AppInfo.githubUrl),
        ),
        _linkRow(
          context,
          icon: Icons.replay_rounded,
          title: 'পরিচিতি আবার দেখুন',
          subtitle: 'প্রথমবারের ৪ পর্দা',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (routeContext) => OnboardingScreen(
                onDone: () => Navigator.of(routeContext).pop(),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _checking ? null : _checkUpdate,
            style: FilledButton.styleFrom(
              backgroundColor: c.glow,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: _checking
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update_rounded, size: 18),
            label: Text(_checking ? 'দেখা হচ্ছে…' : 'নতুন সংস্করণ দেখুন'),
          ),
        ),
        if (_checkResult != null) ...[
          const SizedBox(height: 10),
          Text(
            _checkResult!,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: c.textSecondary),
          ),
        ],
      ],
    );
  }
}

class _LanguagePage extends StatelessWidget {
  const _LanguagePage();

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return _SettingsPage(
      title: 'ভাষা ও সংখ্যা',
      subtitle: 'পছন্দ মনে থাকবে ও sync হবে',
      children: [
        ValueListenableBuilder(
          valueListenable: Hive.box('settings')
              .listenable(keys: const ['app_language', 'digit_style']),
          builder: (context, Box<dynamic> box, _) {
            final lang = box.get('app_language', defaultValue: 'bn') as String;
            final digits = box.get('digit_style', defaultValue: 'bn') as String;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle(context, 'ভাষা'),
                Wrap(
                  spacing: 8,
                  children: [
                    _choiceChip(
                      context,
                      label: 'বাংলা',
                      selected: lang == 'bn',
                      onTap: () => box.put('app_language', 'bn'),
                    ),
                    _choiceChip(
                      context,
                      label: 'English',
                      selected: lang == 'en',
                      onTap: () => box.put('app_language', 'en'),
                    ),
                  ],
                ),
                _sectionTitle(context, 'সংখ্যা'),
                Wrap(
                  spacing: 8,
                  children: [
                    _choiceChip(
                      context,
                      label: 'বাংলা সংখ্যা ১২৩',
                      selected: digits == 'bn',
                      onTap: () => box.put('digit_style', 'bn'),
                    ),
                    _choiceChip(
                      context,
                      label: 'English digits 123',
                      selected: digits == 'en',
                      onTap: () => box.put('digit_style', 'en'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'ভাষার পছন্দ সংরক্ষিত থাকে; পুরো অ্যাপের লেখা ধাপে ধাপে এই পছন্দ অনুযায়ী বদলাবে।',
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lifeos/features/collection_studio/screens/collection_studio_screen.dart';
import 'package:lifeos/features/life_tools/app_lock_gate.dart';
import 'package:lifeos/features/life_tools/global_search.dart';
import 'package:lifeos/features/life_tools/home_widget_data.dart';
import 'package:lifeos/features/life_tools/life_tools_screens.dart';
import 'package:lifeos/features/life_tools/life_tools_screens2.dart';
import 'package:lifeos/features/life_tools/life_tools_store.dart';
import 'package:lifeos/features/life_tools/life_tools_ui.dart';
import 'package:lifeos/features/task_manager/screens/task_details_screen.dart';
import 'package:lifeos/screens/deen/dua_screen.dart';
import 'package:lifeos/screens/deen/hadith_screen.dart';
import 'package:lifeos/screens/deen/surah_list_screen.dart';
import 'package:lifeos/screens/deen/surah_reader_screen.dart';
import 'package:lifeos/screens/money_screen.dart';
import 'package:lifeos/screens/notes_screen.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';
import 'package:lifeos/widgets/multi_box_listenable.dart';

/// নতুন feature গুলোর ঘর — Workspace থেকে এখানে আসা যায়,
/// মূল পর্দা ভারী হয় না।
class LifeToolsHubScreen extends StatelessWidget {
  const LifeToolsHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // অন্য পর্দা/sheet-এ বদলালে সঙ্গে সঙ্গে refresh।
    return MultiBoxListenable.boxes(
      names: const ['life_tools'],
      builder: (context) => _buildLive(context),
    );
  }

  Widget _buildLive(BuildContext context) {
    final c = AppTheme.of(context);
    void go(Widget page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

    final meds = LifeTools.listOf('medicines');
    final water = LifeTools.mapOf('water');
    final waterToday =
        ((water['log'] as Map?)?[LifeTools.dayKey(DateTime.now())] as num?)
            ?.toInt() ??
        0;
    final birthdays = LifeTools.listOf('birthdays');
    final subs = LifeTools.listOf('subscriptions');
    final monthly = subs.fold<double>(
      0,
      (sum, s) =>
          sum +
          ReminderMath.monthlyCost(
            (s['amount'] as num?)?.toDouble() ?? 0,
            '${s['cycle'] ?? 'monthly'}',
          ),
    );
    final goals = LifeTools.listOf('savings_goals');
    final qaza = QazaMath.total(LifeTools.mapOf('qaza'));

    final entries = <Widget>[
      SlimGlassCard(
        icon: Icons.medication_rounded,
        title: 'ওষুধ ও পানি',
        subtitle:
            '${LifeTools.bnNum(meds.length)}টা ওষুধ · আজ পানি ${LifeTools.bnNum(waterToday)} গ্লাস',
        accent: c.income,
        decor: CardDecor.leaf,
        order: 1,
        onTap: () => go(const MedicineWaterScreen()),
      ),
      SlimGlassCard(
        icon: Icons.cake_rounded,
        title: 'জন্মদিন ও বিশেষ দিন',
        subtitle: '${LifeTools.bnNum(birthdays.length)}টা তারিখ মনে রাখা',
        accent: c.mediumPriority,
        decor: CardDecor.flower,
        order: 2,
        onTap: () => go(const BirthdaysScreen()),
      ),
      SlimGlassCard(
        icon: Icons.folder_special_rounded,
        title: 'Document Vault',
        subtitle: 'কাগজের ছবি তালা দিয়ে, মেয়াদের সতর্কতা',
        accent: c.primary,
        decor: CardDecor.bird,
        order: 3,
        onTap: () => go(const VaultScreen()),
      ),
      SlimGlassCard(
        icon: Icons.subscriptions_rounded,
        title: 'Subscription হিসাব',
        subtitle:
            'মাসে প্রায় ${LifeTools.bnNum(monthly.toStringAsFixed(0))} টাকা',
        accent: c.secondary,
        decor: CardDecor.butterfly,
        order: 4,
        onTap: () => go(const SubscriptionsScreen()),
      ),
      SlimGlassCard(
        icon: Icons.savings_rounded,
        title: 'সঞ্চয়ের লক্ষ্য',
        subtitle: '${LifeTools.bnNum(goals.length)}টা লক্ষ্য চলছে',
        accent: c.income,
        decor: CardDecor.flower,
        order: 5,
        onTap: () => go(const SavingsScreen()),
      ),
      SlimGlassCard(
        icon: Icons.emergency_rounded,
        title: 'জরুরি তথ্য কার্ড',
        subtitle: 'রক্তের গ্রুপ, জরুরি নম্বর, অ্যালার্জি',
        accent: c.expense,
        decor: CardDecor.leaf,
        order: 6,
        onTap: () => go(const EmergencyCardScreen()),
      ),
      SlimGlassCard(
        icon: Icons.mosque_rounded,
        title: 'কাজা নামাজ হিসাব',
        subtitle: 'মোট বাকি ${LifeTools.bnNum(qaza)} ওয়াক্ত',
        accent: c.glow,
        decor: CardDecor.bird,
        order: 7,
        onTap: () => go(const QazaScreen()),
      ),
      SlimGlassCard(
        icon: Icons.nightlight_round,
        title: 'রমজান পরিকল্পনা',
        subtitle: 'তারাবি টিক, খতম অগ্রগতি, সেহরি-ইফতার',
        accent: c.primary,
        decor: CardDecor.flower,
        order: 8,
        onTap: () => go(const RamadanPlanScreen()),
      ),
      SlimGlassCard(
        icon: Icons.widgets_rounded,
        title: 'Home screen widget',
        subtitle: HomeWidgetData.summaryLine(),
        accent: c.secondary,
        decor: CardDecor.butterfly,
        order: 9,
        onTap: () => go(const WidgetInfoScreen()),
      ),
      SlimGlassCard(
        icon: Icons.lock_rounded,
        title: 'অ্যাপ lock',
        subtitle: AppLockConfig.enabled
            ? 'চালু আছে — PIN${AppLockConfig.useBiometric ? ' + fingerprint' : ''}'
            : 'বন্ধ — PIN/fingerprint দিয়ে চালু করো',
        accent: c.mediumPriority,
        decor: CardDecor.leaf,
        order: 10,
        onTap: () => go(const AppLockSettingsScreen()),
      ),
    ];

    return LifeToolScaffold(
      title: 'জীবনের tools',
      subtitle: 'ওষুধ, সঞ্চয়, কাজা, vault — সব এক জায়গায়',
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          entries[i],
          if (i != entries.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }
}

/// Global search পর্দা — লিখলেই ফলাফল, চাপলে সেই জায়গায়।
class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({super.key});

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<SearchHit> _hits = const [];
  bool _searchingDeen = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() => _hits = const []);
      return;
    }
    setState(() {
      _hits = GlobalSearch.searchLocal(q);
      _searchingDeen = true;
    });
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      final deen = await GlobalSearch.searchDeen(q);
      if (!mounted || _controller.text != q) return;
      setState(() {
        _hits = [..._hits, ...deen]..sort((a, b) => b.score.compareTo(a.score));
        _searchingDeen = false;
      });
    });
  }

  Future<void> _open(SearchHit hit) async {
    final nav = Navigator.of(context);
    switch (hit.kind) {
      case SearchKind.note:
        await nav.push(MaterialPageRoute(builder: (_) => const NotesScreen()));
      case SearchKind.task:
        await nav.push(
          MaterialPageRoute(builder: (_) => TaskDetailsScreen(taskId: hit.id)),
        );
      case SearchKind.expense:
        await nav.push(MaterialPageRoute(builder: (_) => const MoneyScreen()));
      case SearchKind.dua:
        await nav.push(MaterialPageRoute(builder: (_) => const DuaScreen()));
      case SearchKind.hadith:
        await nav.push(MaterialPageRoute(builder: (_) => const HadithScreen()));
      case SearchKind.collection:
        await nav.push(
          MaterialPageRoute(builder: (_) => const CollectionStudioScreen()),
        );
      case SearchKind.surah:
        try {
          final surahs = await DeenSeed.surahs();
          final idx = int.tryParse(hit.id);
          final surah = surahs.where((s) => s.index == idx).firstOrNull;
          if (surah != null && mounted) {
            await nav.push(
              MaterialPageRoute(
                builder: (_) => SurahReaderScreen(surah: surah),
              ),
            );
          }
        } catch (_) {}
        if (mounted) {
          await nav.push(
            MaterialPageRoute(builder: (_) => const SurahListScreen()),
          );
        }
    }
    // Edit/delete করে ফিরলে ফলাফল নতুন করে খোঁজো।
    if (mounted && _controller.text.trim().isNotEmpty) {
      _onChanged(_controller.text);
    }
  }

  IconData _icon(SearchKind kind) => switch (kind) {
    SearchKind.note => Icons.sticky_note_2_rounded,
    SearchKind.task => Icons.fact_check_rounded,
    SearchKind.expense => Icons.account_balance_wallet_rounded,
    SearchKind.dua => Icons.volunteer_activism_rounded,
    SearchKind.hadith => Icons.menu_book_rounded,
    SearchKind.collection => Icons.collections_bookmark_rounded,
    SearchKind.surah => Icons.auto_stories_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return LifeToolScaffold(
      title: 'সব খুঁজুন',
      subtitle: 'নোট, কাজ, হিসাব, দোয়া, হাদিস, collection, সূরা',
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          onChanged: _onChanged,
          decoration: toolField('কী খুঁজছো?', hint: 'যেমন: বাজার, ধৈর্য, কাহফ'),
        ),
        const SizedBox(height: 12),
        if (_controller.text.trim().isEmpty)
          const ToolEmpty('লিখতে শুরু করলেই সব জায়গা থেকে ফলাফল আসবে।')
        else if (_hits.isEmpty && !_searchingDeen)
          const ToolEmpty('কিছু পাওয়া যায়নি। অন্য শব্দে চেষ্টা করো।')
        else ...[
          for (var i = 0; i < _hits.length; i++) ...[
            SlimGlassCard(
              icon: _icon(_hits[i].kind),
              title: _hits[i].title,
              subtitle: '${_hits[i].kindLabel} · ${_hits[i].subtitle}',
              accent: c.glow,
              decor: CardDecor.values[i % CardDecor.values.length],
              order: i,
              onTap: () => _open(_hits[i]),
            ),
            const SizedBox(height: 8),
          ],
          if (_searchingDeen)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ],
    );
  }
}

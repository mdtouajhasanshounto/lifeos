import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/screens/dashboard_screen.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_workspace_screen.dart';
import 'package:lifeos/screens/notes_screen.dart';
import 'package:lifeos/screens/money_screen.dart';
import 'package:lifeos/screens/settings_screen.dart';
import 'package:lifeos/screens/clipboard_inbox_screen.dart';
import 'package:lifeos/screens/screenshot_inbox_screen.dart';
import 'package:lifeos/screens/qr_scanner_screen.dart';
import 'package:lifeos/screens/debts_screen.dart';
import 'package:lifeos/screens/bazar_screen.dart';
import 'package:lifeos/screens/timeline_screen.dart';
import 'package:lifeos/screens/deen/deen_home_screen.dart';
import 'package:lifeos/screens/deen/shibir_report_screen.dart';
import 'package:lifeos/services/shibir_report.dart';
import 'package:lifeos/screens/deen/syllabus_screen.dart';
import 'package:lifeos/phonex/phonex_screen.dart';
import 'package:lifeos/phonex/app_lock_screen.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/command_sheet.dart';
import 'package:lifeos/widgets/dot_matrix.dart';
import 'package:lifeos/widgets/wave_nav_bar.dart';
import 'package:lifeos/core/sync/ui/sync_route.dart' show openBackupSync;
import 'package:lifeos/features/life_tools/life_tools_hub.dart';
import 'package:lifeos/features/life_tools/share_chooser.dart';
import 'package:lifeos/services/shared_inbox.dart';

class MainScreen extends StatefulWidget {
  final ValueNotifier<int> themeIndex;

  const MainScreen({super.key, required this.themeIndex});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;

  /// Workspace পুরো পেজ হিসেবে route-এ খোলা আছে কিনা। খোলা থাকলে
  /// নিচের tab-এর animation/timer freeze থাকে, Command বোতাম লুকায়।
  bool _workspaceOpen = false;

  /// যেসব tab একবার খোলা হয়েছে শুধু সেগুলোই build হয় — আগে
  /// IndexedStack শুরুতেই কাজ/নোট/অর্থ তিনটাই বানিয়ে ফেলত,
  /// সেটাই home খোলা ও scroll-এ lag-এর বড় কারণ ছিল।
  final Set<int> _visitedTabs = {0};

  void _goTab(int i) {
    _closeWorkspace();
    if (i == _currentIndex && _visitedTabs.contains(i)) return;
    setState(() {
      _visitedTabs.add(i);
      _currentIndex = i;
    });
  }

  late final List<Widget> _screens;

  bool _shareSheetOpen = false;

  void _onPendingPhonex() {
    if (!SharedInbox.pendingOpenPhonex.value || !mounted) return;
    SharedInbox.pendingOpenPhonex.value = false;
    _pushScreen(const PhonexScreen());
  }

  void _onPendingShare() {
    final text = SharedInbox.pendingShareText.value;
    if (text == null || _shareSheetOpen || !mounted) return;
    _shareSheetOpen = true;
    SharedInbox.pendingShareText.value = null;
    showShareChooser(context, text).whenComplete(() {
      _shareSheetOpen = false;
    });
  }

  @override
  void initState() {
    super.initState();
    SharedInbox.pendingShareText.addListener(_onPendingShare);
    SharedInbox.pendingOpenPhonex.addListener(_onPendingPhonex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onPendingShare();
      _onPendingPhonex();
    });
    _screens = [
      DashboardScreen(themeIndex: widget.themeIndex, onOpenTab: _goTab),
      // কাজ tab: নতুন সহজ workspace (আজ/ক্যালেন্ডার/বোর্ড/লক্ষ্য/আরও)।
      // পুরনো TasksScreen বাদ দেওয়া হয়েছে (audit ধাপ ৪)।
      const TaskflowWorkspaceScreen(embedded: true),
      const NotesScreen(),
      const MoneyScreen(),
      // More পর্দা বাদ (audit ধাপ ২): Workspace পেজই একমাত্র
      // tools তালিকা; More-এর একক জিনিস Settings/Workspace-এ গেছে।
    ];
  }

  void _openCommandCenter() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const CommandSheet(),
    );
  }

  @override
  void dispose() {
    SharedInbox.pendingShareText.removeListener(_onPendingShare);
    SharedInbox.pendingOpenPhonex.removeListener(_onPendingPhonex);
    super.dispose();
  }

  void _toggleWorkspace() =>
      _workspaceOpen ? _closeWorkspace() : _openWorkspace();

  /// Workspace এখন পাশের panel নয়, পুরো পর্দার পেজ (preview v2):
  /// logo চাপলে route হিসেবে খোলে, back/বন্ধ বোতামে ফিরে আসে,
  /// nav bar মূল পর্দায় আগের মতোই থাকে।
  void _openWorkspace() {
    if (_workspaceOpen) return;
    setState(() => _workspaceOpen = true);
    Navigator.of(context)
        .push(
          PageRouteBuilder(
            transitionDuration: const Duration(milliseconds: 380),
            reverseTransitionDuration: const Duration(milliseconds: 300),
            pageBuilder: (_, _, _) => _WorkspacePage(
              sections: _workspaceSections(AppTheme.of(context)),
              onClose: _closeWorkspace,
              onEntry: (e) => _workspaceGo(e.action),
            ),
            transitionsBuilder: (_, animation, _, child) => SlideTransition(
              position: Tween(begin: const Offset(0, 0.06), end: Offset.zero)
                  .animate(
                    CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeOutCubic,
                    ),
                  ),
              child: FadeTransition(opacity: animation, child: child),
            ),
          ),
        )
        .whenComplete(() {
          // back/বন্ধ/entry — যেভাবেই বন্ধ হোক, অবস্থা মিলিয়ে নাও।
          if (mounted && _workspaceOpen) {
            setState(() => _workspaceOpen = false);
          }
        });
  }

  void _closeWorkspace() {
    if (!_workspaceOpen) return;
    setState(() => _workspaceOpen = false);
    Navigator.of(context).pop();
  }

  /// Option চাপলে আগে Workspace পেজ সরে যাবে, তারপর সেই পর্দা
  /// উঠে আসবে — action গুলো আগের মতোই মূল পর্দা থেকে চলে।
  Future<void> _workspaceGo(VoidCallback action) async {
    _closeWorkspace();
    await Future<void>.delayed(const Duration(milliseconds: 320));
    if (!mounted) return;
    action();
  }

  void _pushScreen(Widget screen) {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 420),
        reverseTransitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (_, _, _) => screen,
        transitionsBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween(begin: const Offset(0, 0.08), end: Offset.zero)
              .animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
          child: FadeTransition(opacity: animation, child: child),
        ),
      ),
    );
  }

  /// সব entry, ভাগ অনুযায়ী (preview v2)। শিরোনাম/subtitle ছোট করা
  /// হয়েছে, পুরোনো নাম [keywords]-এ আছে যাতে খোঁজায় আগের নামেও মেলে।
  List<_WsSection> _workspaceSections(AppColors c) {
    return [
      _WsSection('দ্বীন', [
        _WsEntry(
          icon: Icons.mosque_rounded,
          color: c.income,
          title: 'দ্বীন',
          subtitle: 'নামাজ, কুরআন, হাদিস',
          keywords: 'নামাজ কুরআন দুআ হাদিস তাসবিহ deen prayer quran',
          action: () => _pushScreen(const DeenHomeScreen()),
        ),
        if (ShibirStore.enabled)
          _WsEntry(
            icon: Icons.description_rounded,
            color: c.income,
            title: 'শিবির রিপোর্ট',
            subtitle: 'ফরম, তুলনা, সই',
            keywords: 'দৈনিক ফরম পরিকল্পনা তুলনা সই shibir report',
            action: () => _pushScreen(const ShibirReportScreen()),
          ),
        _WsEntry(
          icon: Icons.school_rounded,
          color: c.secondary,
          title: 'সিলেবাস',
          subtitle: 'বই পড়া, মুখস্থ',
          keywords: 'সিলেবাস বই কর্মী সাথী সদস্য মুখস্থ syllabus book',
          action: () => _pushScreen(const SyllabusScreen()),
        ),
        _WsEntry(
          icon: Icons.collections_bookmark_rounded,
          color: c.secondary,
          title: 'কালেকশন',
          subtitle: 'তাক, পড়ছি, শেষ',
          keywords: 'তাক পড়ছি শেষ সিলেবাস collection shelf book',
          action: () => _pushScreen(const CollectionShelfScreen()),
        ),
      ]),
      _WsSection('কাজের tools', [
        _WsEntry(
          icon: Icons.shopping_cart_rounded,
          color: c.glow,
          title: 'বাজার',
          subtitle: 'তালিকা, দাম, স্টক',
          keywords: 'তালিকা পণ্য দাম স্টক bazar shopping market',
          action: () => _pushScreen(const BazarHomeScreen()),
        ),
        _WsEntry(
          icon: Icons.balance_rounded,
          color: c.income,
          title: 'দেনা-পাওনা',
          subtitle: 'কে নিবে, কত দেবে',
          keywords: 'কে নিবে কত দেবে ai পরামর্শ debts loan',
          action: () => _pushScreen(const DebtsScreen()),
        ),
        _WsEntry(
          icon: Icons.qr_code_2_rounded,
          color: c.glow,
          title: 'QR স্ক্যানার',
          subtitle: 'স্ক্যান, ইতিহাস',
          keywords: 'স্ক্যান গ্যালারি ইতিহাস qr scanner',
          action: () => _pushScreen(const QrScannerScreen()),
        ),
        _WsEntry(
          icon: Icons.image_search_rounded,
          color: c.primary,
          title: 'Screenshot',
          subtitle: 'বিল থেকে খরচ, নোট',
          keywords: 'screenshot inbox বিল ত্রুটি খরচ নোট ai গাছ',
          action: () => _pushScreen(const ScreenshotInboxScreen()),
        ),
        _WsEntry(
          icon: Icons.content_paste_rounded,
          color: c.mediumPriority,
          title: 'Clipboard',
          subtitle: 'কপি থেকে নোট',
          keywords: 'smart clipboard কপি ধরন সনাক্ত নোটে যোগ',
          action: () => _pushScreen(const ClipboardInboxScreen()),
        ),
        _WsEntry(
          icon: Icons.search_rounded,
          color: c.glow,
          title: 'সব খুঁজুন',
          subtitle: 'এক জায়গায় খোঁজা',
          keywords: 'নোট কাজ হিসাব দোয়া সূরা এক জায়গায় global search',
          action: () => _pushScreen(const GlobalSearchScreen()),
        ),
        _WsEntry(
          icon: Icons.timeline_rounded,
          color: c.primary,
          title: 'Life Timeline',
          subtitle: 'নোট, কাজ, খরচ এক চেইনে',
          keywords: 'নোট কাজ খরচ দর সব এক চেইনে timeline',
          action: () => _pushScreen(const TimelineScreen()),
        ),
        _WsEntry(
          icon: Icons.health_and_safety_rounded,
          color: c.income,
          title: 'জীবনের tools',
          subtitle: 'ওষুধ, সঞ্চয়, vault',
          keywords: 'ওষুধ সঞ্চয় কাজা vault জরুরি কার্ড life tools',
          action: () => _pushScreen(const LifeToolsHubScreen()),
        ),
      ]),
      _WsSection('সিস্টেম', [
        _WsEntry(
          icon: Icons.monitor_heart_rounded,
          color: c.glow,
          title: 'PhoneX',
          subtitle: 'ব্যাটারি, টাইমলাইন',
          keywords: 'device intelligence টাইমলাইন ব্যাটারি phonex',
          action: () => _pushScreen(const PhonexScreen()),
        ),
        _WsEntry(
          icon: Icons.security_rounded,
          color: c.primary,
          title: 'App Lock',
          subtitle: 'PIN, privacy',
          keywords: 'app lock + privacy প্রতি অ্যাপ আলাদা pin intruder সতর্কতা',
          action: () => _pushScreen(const AppLockScreen()),
        ),
        _WsEntry(
          icon: Icons.backup_rounded,
          color: c.glow,
          title: 'Backup',
          subtitle: 'GitHub sync',
          keywords: 'backup & sync encrypted github opt-in',
          action: () => unawaited(openBackupSync(context)),
        ),
        _WsEntry(
          icon: Icons.settings_rounded,
          color: c.mediumPriority,
          title: 'Settings',
          subtitle: 'Theme, AI, নাম',
          keywords: 'theme নামাজ notification backup ai settings',
          action: () =>
              _pushScreen(SettingsScreen(themeIndex: widget.themeIndex)),
        ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      extendBody: true,
      floatingActionButton: _workspaceOpen
          ? null
          : _CommandCore(onTap: _openCommandCenter, color: c),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          // না-খোলা tab build-ই হয় না (lazy); খোলা tab-এর
          // animation/timer লুকানো থাকলে freeze।
          for (var i = 0; i < _screens.length; i++)
            if (_visitedTabs.contains(i))
              TickerMode(
                enabled: i == _currentIndex && !_workspaceOpen,
                child: _screens[i],
              )
            else
              const SizedBox.shrink(),
        ],
      ),
      // ঢেউ-বাঁক nav bar (ধাপ ৭): বাঁয়ে logo বোতামে Workspace পেজ,
      // তারপর ৪ tab; Friday/রমজানেও এই bar-ই রং বদলে চলে।
      bottomNavigationBar: WaveNavBar(
        c: c,
        currentIndex: _currentIndex,
        workspaceOpen: _workspaceOpen,
        onWorkspace: _toggleWorkspace,
        onTab: _goTab,
      ),
    );
  }
}

class _WsSection {
  final String title;
  final List<_WsEntry> entries;
  const _WsSection(this.title, this.entries);
}

class _WsEntry {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  /// খোঁজার জন্য বাড়তি শব্দ (পুরোনো নাম, English নাম) — পর্দায় দেখায় না।
  final String keywords;
  final VoidCallback action;

  const _WsEntry({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.keywords,
    required this.action,
  });

  bool matches(String query) =>
      title.toLowerCase().contains(query) ||
      subtitle.toLowerCase().contains(query) ||
      keywords.toLowerCase().contains(query);
}

/// পুরো পর্দার Workspace পেজ (preview v2): শিরোনাম, খোঁজার box,
/// ভাগ অনুযায়ী ২-কলাম tile। Grid lazy (SliverGrid.builder),
/// ভারী blur/animation নেই — scroll হালকা থাকে।
class _WorkspacePage extends StatefulWidget {
  final List<_WsSection> sections;
  final VoidCallback onClose;
  final ValueChanged<_WsEntry> onEntry;

  const _WorkspacePage({
    required this.sections,
    required this.onClose,
    required this.onEntry,
  });

  @override
  State<_WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<_WorkspacePage> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final query = _query.trim().toLowerCase();
    final searching = query.isNotEmpty;
    final results = searching
        ? [
            for (final s in widget.sections)
              ...s.entries.where((e) => e.matches(query)),
          ]
        : const <_WsEntry>[];

    return Scaffold(
      key: const Key('workspace-page'),
      backgroundColor: c.background,
      body: AppBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Workspace',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 30,
                              height: 1.15,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'সব tools এক জায়গায়',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('workspace-close'),
                      onPressed: widget.onClose,
                      tooltip: 'বন্ধ',
                      icon: Icon(Icons.close_rounded, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: TextField(
                  key: const Key('workspace-search'),
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  textInputAction: TextInputAction.search,
                  style: TextStyle(fontSize: 15, color: c.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'খুঁজুন...',
                    hintStyle: TextStyle(color: c.textSecondary),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(12),
                      child: c.dot
                          ? DotIcon(
                              Icons.search_rounded,
                              size: 24,
                              color: c.textPrimary,
                              accentColor: c.primary,
                            )
                          : Icon(Icons.search_rounded, color: c.textSecondary),
                    ),
                    suffixIcon: searching
                        ? IconButton(
                            key: const Key('workspace-search-clear'),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                            icon: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: c.textSecondary,
                            ),
                          )
                        : null,
                    filled: true,
                    fillColor: c.cardColor,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: c.textSecondary.withValues(alpha: 0.16),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: c.primary.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: searching && results.isEmpty
                    ? _emptyResult(c)
                    : CustomScrollView(
                        key: const Key('workspace-scroll'),
                        physics: const BouncingScrollPhysics(),
                        cacheExtent: 240,
                        slivers: [
                          if (searching) ...[
                            _sectionHeader(c, 'ফলাফল'),
                            _grid(c, results),
                          ] else
                            for (final section in widget.sections) ...[
                              _sectionHeader(c, section.title),
                              _grid(c, section.entries),
                            ],
                          const SliverToBoxAdapter(child: SizedBox(height: 28)),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyResult(AppColors c) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (c.dot)
              DotIcon(
                Icons.search_rounded,
                size: 40,
                color: c.textSecondary,
                accentColor: c.primary,
              )
            else
              Icon(Icons.search_off_rounded, size: 40, color: c.textSecondary),
            const SizedBox(height: 12),
            Text(
              'কিছু মিলল না',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'অন্য নামে খুঁজে দেখুন',
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  SliverToBoxAdapter _sectionHeader(AppColors c, String title) {
    final accent = (c.friday || c.ramadan) ? c.secondary : c.primary;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: accent,
          ),
        ),
      ),
    );
  }

  SliverPadding _grid(AppColors c, List<_WsEntry> entries) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: 112,
        ),
        itemCount: entries.length,
        itemBuilder: (context, i) => _tile(c, entries[i]),
      ),
    );
  }

  Widget _tile(AppColors c, _WsEntry e) {
    return Material(
      key: Key('ws-tile-${e.title}'),
      color: c.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.textSecondary.withValues(alpha: 0.14)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => widget.onEntry(e),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (c.dot)
                DotIcon(
                  e.icon,
                  size: 30,
                  color: c.textPrimary,
                  accentColor: c.primary,
                )
              else
                Icon(e.icon, size: 27, color: e.color),
              const SizedBox(height: 8),
              Text(
                e.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16.5,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                e.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.25,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Command বোতাম — আগে অনন্ত pulse animation-এ প্রতি frame
/// boxShadow blur আবার আঁকা হতো, home-এ সারাক্ষণ GPU খরচ।
/// এখন স্থির glow, দেখতে একই, খরচ শূন্য।
class _CommandCore extends StatelessWidget {
  final VoidCallback onTap;
  final AppColors color;

  const _CommandCore({required this.onTap, required this.color});

  @override
  Widget build(BuildContext context) {
    final c = color;
    return GestureDetector(
      key: const Key('command-core'),
      onTap: onTap,
      child: Container(
        width: 50,
        height: 50,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [c.primary, c.secondary],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.28),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: c.glow.withValues(alpha: 0.28),
              blurRadius: 18,
              spreadRadius: 1,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 24),
      ),
    );
  }
}

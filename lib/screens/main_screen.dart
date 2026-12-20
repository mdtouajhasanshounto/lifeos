import 'dart:async' show unawaited;
import 'dart:math' as math;
import 'dart:ui';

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
import 'package:lifeos/widgets/command_sheet.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';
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
  bool _workspaceOpen = false;

  /// Panel বন্ধ থাকলে tree-তেই থাকবে না — আগে বন্ধ অবস্থাতেও
  /// পুরো উচ্চতার BackdropFilter blur প্রতি frame চলত।
  bool _panelMounted = false;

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
      DashboardScreen(
        themeIndex: widget.themeIndex,
        onOpenTab: (i) {
          if (i == _currentIndex) return;
          setState(() => _currentIndex = i);
        },
      ),
      // কাজ tab: নতুন সহজ workspace (আজ/ক্যালেন্ডার/বোর্ড/লক্ষ্য/আরও)।
      // পুরনো TasksScreen বাদ দেওয়া হয়েছে (audit ধাপ ৪)।
      const TaskflowWorkspaceScreen(embedded: true),
      const NotesScreen(),
      const MoneyScreen(),
      // More পর্দা বাদ (audit ধাপ ২): workspace panel-ই একমাত্র
      // tools তালিকা; More-এর একক জিনিস Settings/workspace-এ গেছে।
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

  void _openWorkspace() {
    // আগে panel বসাও (বন্ধ অবস্থায়), পরের frame-এ সরে আসুক —
    // নইলে slide animation-টাই দেখা যাবে না।
    setState(() => _panelMounted = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _panelMounted) {
        setState(() => _workspaceOpen = true);
      }
    });
  }

  void _closeWorkspace() {
    if (!_workspaceOpen) return;
    setState(() => _workspaceOpen = false);
    // সরে যাওয়ার animation শেষ হলে panel tree থেকে সরিয়ে দাও।
    Future<void>.delayed(const Duration(milliseconds: 560), () {
      if (mounted && !_workspaceOpen) {
        setState(() => _panelMounted = false);
      }
    });
  }

  /// Option চাপলে আগে panel সরে যাবে, তারপর সেই পর্দা উঠে আসবে।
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

  List<_WsEntry> _workspaceEntries(AppColors c) {
    return [
      _WsEntry(
        Icons.mosque_rounded,
        c.income,
        'দ্বীন',
        'নামাজ, কুরআন, দুআ, হাদিস, তাসবিহ',
        CardDecor.flower,
        () => _pushScreen(const DeenHomeScreen()),
      ),
      if (ShibirStore.enabled)
        _WsEntry(
          Icons.assignment_outlined,
          c.income,
          'শিবির রিপোর্ট',
          'দৈনিক ফরম, পরিকল্পনা, তুলনা, সই',
          CardDecor.leaf,
          () => _pushScreen(const ShibirReportScreen()),
        ),
      _WsEntry(
        Icons.qr_code_2_rounded,
        c.glow,
        'QR স্ক্যানার',
        'স্ক্যান, গ্যালারি, ইতিহাস',
        CardDecor.butterfly,
        () => _pushScreen(const QrScannerScreen()),
      ),
      _WsEntry(
        Icons.image_search_rounded,
        c.primary,
        'Screenshot Inbox',
        'বিল/ত্রুটি → খরচ, নোট, AI গাছ',
        CardDecor.bird,
        () => _pushScreen(const ScreenshotInboxScreen()),
      ),
      _WsEntry(
        Icons.content_paste_rounded,
        c.mediumPriority,
        'Smart Clipboard',
        'কপি → ধরন সনাক্ত, নোটে যোগ',
        CardDecor.leaf,
        () => _pushScreen(const ClipboardInboxScreen()),
      ),
      _WsEntry(
        Icons.collections_bookmark_rounded,
        c.secondary,
        'কালেকশন',
        'তাক, পড়ছি, শেষ, সিলেবাস',
        CardDecor.flower,
        () => _pushScreen(const CollectionShelfScreen()),
      ),
      _WsEntry(
        Icons.balance_rounded,
        c.income,
        'দেনা-পাওনা',
        'কে নিবে, কত দেবে — AI পরামর্শসহ',
        CardDecor.leaf,
        () => _pushScreen(const DebtsScreen()),
      ),
      _WsEntry(
        Icons.shopping_cart_rounded,
        c.glow,
        'বাজার',
        'তালিকা, পণ্য, দাম, স্টক — সব এক জায়গায়',
        CardDecor.bird,
        () => _pushScreen(const BazarHomeScreen()),
      ),
      _WsEntry(
        Icons.timeline_rounded,
        c.primary,
        'Life Timeline',
        'নোট, কাজ, খরচ, দর — সব এক চেইনে',
        CardDecor.flower,
        () => _pushScreen(const TimelineScreen()),
      ),
      _WsEntry(
        Icons.monitor_heart_rounded,
        c.glow,
        'PhoneX',
        'Device Intelligence, টাইমলাইন, ব্যাটারি',
        CardDecor.bird,
        () => _pushScreen(const PhonexScreen()),
      ),
      _WsEntry(
        Icons.security_rounded,
        c.primary,
        'App Lock + Privacy',
        'প্রতি অ্যাপ আলাদা PIN, intruder সতর্কতা',
        CardDecor.leaf,
        () => _pushScreen(const AppLockScreen()),
      ),
      _WsEntry(
        Icons.search_rounded,
        c.glow,
        'সব খুঁজুন',
        'নোট, কাজ, হিসাব, দোয়া, সূরা — এক জায়গায়',
        CardDecor.butterfly,
        () => _pushScreen(const GlobalSearchScreen()),
      ),
      _WsEntry(
        Icons.health_and_safety_rounded,
        c.income,
        'জীবনের tools',
        'ওষুধ, সঞ্চয়, কাজা, vault, জরুরি কার্ড',
        CardDecor.flower,
        () => _pushScreen(const LifeToolsHubScreen()),
      ),
      _WsEntry(
        Icons.backup_rounded,
        c.glow,
        'Backup & Sync',
        'encrypted GitHub backup (opt-in)',
        CardDecor.leaf,
        () => unawaited(openBackupSync(context)),
      ),
      _WsEntry(
        Icons.settings_rounded,
        c.mediumPriority,
        'Settings',
        'Theme, নামাজ, notification, backup, AI',
        CardDecor.butterfly,
        () => _pushScreen(SettingsScreen(themeIndex: widget.themeIndex)),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return PopScope(
      canPop: !_workspaceOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeWorkspace();
      },
      child: Scaffold(
        extendBody: true,
        floatingActionButton: _workspaceOpen
            ? null
            : _CommandCore(onTap: _openCommandCenter, color: c),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final panelWidth = constraints.maxWidth * 0.74;
            return Stack(
              children: [
                // মূল UI — Workspace খুললে নিচে নেমে ছোট হয়ে যায়।
                AnimatedSlide(
                  duration: const Duration(milliseconds: 520),
                  curve: Curves.easeOutCubic,
                  offset: Offset(0, _workspaceOpen ? 0.42 : 0),
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 520),
                    curve: Curves.easeOutCubic,
                    scale: _workspaceOpen ? 0.96 : 1,
                    alignment: Alignment.bottomCenter,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        _workspaceOpen ? 18 : 0,
                      ),
                      child: IndexedStack(
                        index: _currentIndex,
                        children: [
                          // দেখা যাচ্ছে না এমন tab-এর animation/timer
                          // freeze — Workspace খোলা থাকলেও মূল UI থামে।
                          for (var i = 0; i < _screens.length; i++)
                            TickerMode(
                              enabled: i == _currentIndex && !_workspaceOpen,
                              child: _screens[i],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Sync chip এখন dashboard header-এর ভেতরে নিজের
                // জায়গায় — লেখার ওপরে ভাসে না।
                // বাইরে চাপলে panel বন্ধ।
                if (_workspaceOpen)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _closeWorkspace,
                      child: const ColoredBox(color: Colors.transparent),
                    ),
                  ),
                // ডান পাশ থেকে সরে আসা glass panel (শুধু খোলা/বন্ধ
                // হওয়ার সময় tree-তে থাকে)।
                if (_panelMounted)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 520),
                    curve: Curves.easeOutCubic,
                    top: 0,
                    bottom: 0,
                    right: _workspaceOpen ? 0 : -panelWidth - 24,
                    width: panelWidth,
                    child: _WorkspacePanel(
                      c: c,
                      entries: _workspaceEntries(c),
                      onClose: _closeWorkspace,
                      onEntry: (e) => _workspaceGo(e.action),
                    ),
                  ),
              ],
            );
          },
        ),
        // ঢেউ-বাঁক nav bar (ধাপ ৭): বাঁয়ে logo বোতামে Workspace,
        // তারপর ৪ tab; Friday/রমজানেও এই bar-ই রং বদলে চলে।
        bottomNavigationBar: WaveNavBar(
          c: c,
          currentIndex: _currentIndex,
          workspaceOpen: _workspaceOpen,
          onWorkspace: _toggleWorkspace,
          onTab: (i) {
            _closeWorkspace();
            if (_currentIndex != i) setState(() => _currentIndex = i);
          },
        ),
      ),
    );
  }
}

class _WsEntry {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final CardDecor decor;
  final VoidCallback action;
  const _WsEntry(
    this.icon,
    this.color,
    this.title,
    this.subtitle,
    this.decor,
    this.action,
  );
}

class _WorkspacePanel extends StatelessWidget {
  final AppColors c;
  final List<_WsEntry> entries;
  final VoidCallback onClose;
  final ValueChanged<_WsEntry> onEntry;

  const _WorkspacePanel({
    required this.c,
    required this.entries,
    required this.onClose,
    required this.onEntry,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: c.notebook ? 0 : 8,
          sigmaY: c.notebook ? 0 : 8,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.surfaceColor.withValues(alpha: c.isLight ? 0.88 : 0.72),
            border: Border(
              left: BorderSide(
                color: Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.16),
              ),
            ),
          ),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 8, 2),
                  child: Row(
                    children: [
                      Icon(Icons.widgets_rounded, color: c.glow, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'Workspace',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: onClose,
                        icon: Icon(Icons.close_rounded, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(
                    'সব tools এখানে',
                    style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    physics: const BouncingScrollPhysics(),
                    cacheExtent: 240,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final e = entries[i];
                      return SlimGlassCard(
                        icon: e.icon,
                        title: e.title,
                        subtitle: e.subtitle,
                        accent: e.color,
                        decor: e.decor,
                        order: i % 6,
                        onTap: () => onEntry(e),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CommandCore extends StatefulWidget {
  final VoidCallback onTap;
  final AppColors color;

  const _CommandCore({required this.onTap, required this.color});

  @override
  State<_CommandCore> createState() => _CommandCoreState();
}

class _CommandCoreState extends State<_CommandCore>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.color;
    return GestureDetector(
      key: const Key('command-core'),
      onTap: widget.onTap,
      child: SizedBox(
        width: 50,
        height: 50,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, child) {
            final t = Curves.easeInOut.transform(_ctrl.value);
            final rig = math.sin(_ctrl.value * math.pi);
            return Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 46 + 8 * t,
                  height: 46 + 8 * t,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.glow.withValues(alpha: 0.10 + 0.14 * t),
                    boxShadow: [
                      BoxShadow(
                        color: c.glow.withValues(alpha: 0.30 * rig + 0.15),
                        blurRadius: 22,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 46,
                  height: 46,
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
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Transform.scale(
                    scale: 1 + 0.03 * rig,
                    child: const Icon(
                      Icons.bolt_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

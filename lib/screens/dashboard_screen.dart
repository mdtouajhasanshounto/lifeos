import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/screens/deen/calendar_screen.dart';
import 'package:lifeos/screens/deen/jumua_screen.dart';
import 'package:lifeos/screens/deen/ramadan_screen.dart';
import 'package:lifeos/screens/deen/dua_screen.dart';
import 'package:lifeos/screens/deen/learn_screen.dart';
import 'package:lifeos/screens/deen/salah_screen.dart';
import 'package:lifeos/screens/deen/tasbih_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/dua_recommender.dart';
import 'package:lifeos/services/pray_times.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/tasbih_store.dart';
import 'package:lifeos/services/user_name.dart';
import 'package:lifeos/services/jumua_amal.dart';
import 'package:lifeos/services/money_intel.dart';
import 'package:lifeos/services/today_learn.dart';
import 'package:lifeos/services/ramadan.dart';
import 'package:lifeos/theme/friday_theme.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/friday_arch_card.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/command_sheet.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/dot_matrix.dart';
import 'package:lifeos/core/sync/ui/sync_status_chip.dart';

/// মূল পর্দা — audit ধাপ ৬ সাজানো: মৌসুমি কার্ড (রমজান/জুমুআ),
/// নামাজের ছোট arc কার্ড, বিশেষ দিন, আজকের কাজ ও আজকের শিক্ষার
/// বড় কার্ড, নিচে তাসবিহ/দুআ/খরচের ছোট shortcut সারি।
/// Tools সব Workspace-এ।
class DashboardScreen extends StatelessWidget {
  final ValueNotifier<int> themeIndex;
  final ValueChanged<int> onOpenTab;

  /// Preview/test-এ রমজানের কার্ড দেখাতে তারিখ বসানো যায়।
  final DateTime? ramadanNowOverride;

  const DashboardScreen({
    super.key,
    required this.themeIndex,
    required this.onOpenTab,
    this.ramadanNowOverride,
  });

  void _openCommandCenter(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const CommandSheet(),
    );
  }

  void _push(BuildContext context, Widget screen) {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 380),
        pageBuilder: (_, _, _) => screen,
        transitionsBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween(begin: const Offset(0, 0.06), end: Offset.zero)
              .animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
          child: FadeTransition(opacity: animation, child: child),
        ),
      ),
    );
  }

  /// মৌসুমি কার্ড (রমজান/জুমুআ) — সব pack-এ একই শর্ত ও ক্রম।
  /// রমজানে countdown কার্ড সবার ওপরে; রমজানের শুক্রবারে theme
  /// রমজানের হলেও জুমুআ কার্ডও থাকে।
  List<Widget> _seasonalCards(BuildContext context, AppColors c) => [
    if (Ramadan.isRamadan(ramadanNowOverride ?? DateTime.now()) ||
        Ramadan.isMoonEve(ramadanNowOverride ?? DateTime.now())) ...[
      _RamadanCard(
        c: c,
        nowOverride: ramadanNowOverride,
        onTap: () => _push(context, const RamadanScreen()),
      ),
      const SizedBox(height: 12),
    ],
    if (c.friday ||
        (c.ramadan &&
            Hive.isBoxOpen('settings') &&
            FridayTheme.activeNow(Hive.box('settings')))) ...[
      _JumuaCard(c: c, onTap: () => _push(context, const JumuaScreen())),
      const SizedBox(height: 12),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    void openPrayer() => _push(context, const SalahScreen());
    void openLearn() => _push(context, const LearnScreen());
    void openTasbih() => _push(context, const TasbihScreen());
    void openDua() => _push(context, const DuaScreen());
    // কালো বিন্দু pack-এ কার্ড-ঘেরা নয়, খোলা বিন্দু layout (preview
    // অনুযায়ী)। অন্য সব pack (glass/notebook/friday/ramadan) হুবহু
    // আগের কার্ড layout — নিচের অংশ অপরিবর্তিত।
    if (c.dot) {
      return AppBackground(
        child: SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            key: const Key('dot-dashboard'),
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 170),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DotHeader(c: c, onCommand: () => _openCommandCenter(context)),
                const SizedBox(height: 26),
                ..._seasonalCards(context, c),
                _DotPrayerSection(c: c, onTap: openPrayer),
                const SizedBox(height: 16),
                const UpcomingSpecialDayCard(),
                const SizedBox(height: 28),
                _DotProgressSection(
                  c: c,
                  onTasks: () => onOpenTab(1),
                  onLearn: openLearn,
                ),
                const SizedBox(height: 28),
                _DotHisabSection(
                  c: c,
                  onTasbih: openTasbih,
                  onDua: openDua,
                  onExpense: () => onOpenTab(3),
                ),
                const SizedBox(height: 28),
                _DotTasksSection(c: c, onTap: () => onOpenTab(1)),
              ],
            ),
          ),
        ),
      );
    }
    return AppBackground(
      child: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(c: c, onCommand: () => _openCommandCenter(context)),
              const SizedBox(height: 14),
              ..._seasonalCards(context, c),
              _PrayerCard(c: c, onTap: openPrayer),
              const SizedBox(height: 10),
              const UpcomingSpecialDayCard(),
              const SizedBox(height: 10),
              _TasksCard(c: c, onTap: () => onOpenTab(1)),
              const SizedBox(height: 10),
              _LearnCard(c: c, onTap: openLearn),
              const SizedBox(height: 10),
              _ShortcutRow(
                c: c,
                onTasbih: openTasbih,
                onDua: openDua,
                onExpense: () => onOpenTab(3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── বাংলা সংখ্যা ও তারিখ ────────────────────────────────────────────────────
const _bnDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];

String bnNum(Object value) => value.toString().split('').map((ch) {
  final d = int.tryParse(ch);
  return d == null ? ch : _bnDigits[d];
}).join();

String bnTime(DateTime t) {
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  return bnNum('$hour:$minute');
}

const _weekdays = [
  'সোমবার',
  'মঙ্গলবার',
  'বুধবার',
  'বৃহস্পতিবার',
  'শুক্রবার',
  'শনিবার',
  'রবিবার',
];

const _gregMonths = [
  'জানুয়ারি',
  'ফেব্রুয়ারি',
  'মার্চ',
  'এপ্রিল',
  'মে',
  'জুন',
  'জুলাই',
  'আগস্ট',
  'সেপ্টেম্বর',
  'অক্টোবর',
  'নভেম্বর',
  'ডিসেম্বর',
];

const _banglaMonths = [
  'বৈশাখ',
  'জ্যৈষ্ঠ',
  'আষাঢ়',
  'শ্রাবণ',
  'ভাদ্র',
  'আশ্বিন',
  'কার্তিক',
  'অগ্রহায়ণ',
  'পৌষ',
  'মাঘ',
  'ফাল্গুন',
  'চৈত্র',
];

/// বাংলাদেশের সংশোধিত বাংলা পঞ্জিকা (১৪ এপ্রিল = ১ বৈশাখ)।
({int day, String month, int year}) banglaDate(DateTime date) {
  final dayOnly = DateTime(date.year, date.month, date.day);
  var start = DateTime(date.year, 4, 14);
  var year = date.year - 593;
  if (dayOnly.isBefore(start)) {
    start = DateTime(date.year - 1, 4, 14);
    year = date.year - 594;
  }
  var remaining = dayOnly.difference(start).inDays;
  // ফাল্গুনে অধিবর্ষে একদিন বেশি (ফেব্রুয়ারি ২৯ দিন হলে)।
  final febYear = year + 594;
  final leap = (febYear % 4 == 0 && febYear % 100 != 0) || febYear % 400 == 0;
  final lengths = [31, 31, 31, 31, 31, 31, 30, 30, 30, 30, leap ? 30 : 29, 30];
  var month = 0;
  while (remaining >= lengths[month]) {
    remaining -= lengths[month];
    month++;
  }
  return (day: remaining + 1, month: _banglaMonths[month], year: year);
}

// ─── Header: সালাম, হিজরি/বাংলা তারিখ, জায়গা ─────────────────────────────
class _Header extends StatelessWidget {
  final AppColors c;
  final VoidCallback onCommand;

  const _Header({required this.c, required this.onCommand});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final bangla = banglaDate(now);
    final hijri = PrayerDayService.hijriOf(now);
    final place = DeenStore.placeName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (c.dot) ...[
                    const DotMatrixText(
                      'LIFEOS',
                      height: 17,
                      accentColor: Color(0xFFFF7A6B),
                      accentFrom: 4,
                    ),
                    const SizedBox(height: 5),
                  ],
                  ValueListenableBuilder(
                    valueListenable: Hive.box('settings')
                        .listenable(keys: const [UserName.key]),
                    builder: (context, Box<dynamic> box, _) => Text(
                      UserName.greeting(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_weekdays[now.weekday - 1]}, ${bnNum(hijri.day)} '
                    '${PrayerDayService.hijriMonthNames[hijri.month - 1]}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${bnNum(now.day)} ${_gregMonths[now.month - 1]}, '
                    '${bnNum(bangla.day)} ${bangla.month}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  constraints: const BoxConstraints(maxWidth: 132),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: c.dot
                        ? const Color(0xFF24252B)
                        : const Color(0xFF0E9F84),
                    borderRadius: BorderRadius.circular(20),
                    border: c.dot
                        ? Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          )
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.place_rounded,
                        size: 15,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          place ?? 'অবস্থান নেই',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: onCommand,
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.cardColor.withValues(
                        alpha: c.notebook ? 0.9 : 0.55,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: c.textSecondary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Icon(Icons.bolt_rounded, size: 18, color: c.glow),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Align(alignment: Alignment.centerRight, child: SyncStatusChip()),
      ],
    );
  }
}

// ─── নামাজের ভাগ করা হিসাব (কার্ড layout ও বিন্দু layout দুটোই ব্যবহার করে) ──
String _countdownAscii(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours.toString().padLeft(2, '0');
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$h:$m:$s';
}

String _countdownBn(Duration d) => bnNum(_countdownAscii(d));

/// শুক্রবারে যোহরের জায়গায় জুমআ (tracker key আগের মতোই dhuhr)।
String _waqtDisplayName(WaqtWindow w, DateTime now) =>
    w.kind == PrayerKind.dhuhr && now.weekday == DateTime.friday
    ? 'জুমআ'
    : w.name;

/// এখন কোন ওয়াক্ত চলছে/পরের কোনটা, আর সেই অংশের অগ্রগতি (০–১)।
class _PrayerNow {
  final List<WaqtWindow> windows;
  final WaqtWindow? current;
  final WaqtWindow next;
  final PrayerTimeResult times;
  final WaqtWindow shown;
  final double progress;

  const _PrayerNow({
    required this.windows,
    required this.current,
    required this.next,
    required this.times,
    required this.shown,
    required this.progress,
  });

  bool get isCurrent => current != null;

  Duration remaining(DateTime now) =>
      isCurrent ? shown.end.difference(now) : shown.start.difference(now);
}

_PrayerNow _prayerNow(DateTime now) {
  final windows = PrayerDayService.windowsFor(now);
  final current = PrayerDayService.currentWindow(now);
  final next = PrayerDayService.nextWindow(now)!;
  final times = PrayerDayService.timesFor(now);
  final shown = current ?? next;
  final double progress;
  if (current != null) {
    final total = shown.end.difference(shown.start).inSeconds;
    progress = total <= 0
        ? 0
        : (now.difference(shown.start).inSeconds / total).clamp(0.0, 1.0);
  } else {
    // ওয়াক্তের ফাঁকে (যেমন সূর্যোদয়→যোহর) পরের ওয়াক্তের দিকে অগ্রগতি।
    final prev = windows.where((w) => !w.end.isAfter(now)).lastOrNull;
    final gapStart = prev?.end ?? times.sunrise;
    final total = shown.start.difference(gapStart).inSeconds;
    progress = total <= 0
        ? 0
        : (now.difference(gapStart).inSeconds / total).clamp(0.0, 1.0);
  }
  return _PrayerNow(
    windows: windows,
    current: current,
    next: next,
    times: times,
    shown: shown,
    progress: progress,
  );
}

/// ওয়াক্তে চাপ দিলে আদায়ের চিহ্নের sheet — দুই layout-এ একই।
void _showMarkSheet(
  BuildContext context,
  AppColors c,
  WaqtWindow w,
  DateTime now,
  SalahEntry entry,
) {
  final key = DeenStore.dayKey(now);
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.notebook || c.isLight ? c.cardColor : c.surfaceColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${_waqtDisplayName(w, now)} — কীভাবে আদায় করেছেন?',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            for (final mode in SalahMode.values) ...[
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  DeenStore.setSalah(key, w.kind.name, mode);
                  Navigator.of(sheetContext).pop();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                  decoration: BoxDecoration(
                    color: entry.mode == mode
                        ? const Color(0xFF0E9F84).withValues(alpha: 0.18)
                        : c.textSecondary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        entry.mode == mode
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        size: 20,
                        color: const Color(0xFF0E9F84),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'আদায় করেছি — ${mode.label}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (entry.done)
              TextButton.icon(
                onPressed: () {
                  DeenStore.clearSalah(key, w.kind.name);
                  Navigator.of(sheetContext).pop();
                },
                icon: const Icon(Icons.undo_rounded, size: 16),
                label: const Text('চিহ্ন মুছুন'),
              ),
          ],
        ),
      ),
    ),
  );
}

// ─── নামাজ: ছোট arc কার্ড (পরের ওয়াক্ত + countdown + ওয়াক্তের ছোট সারি) ────
/// আগের বড় circle + লম্বা তালিকার বদলে একটা slim কার্ড: বাঁয়ে ছোট arc,
/// ডানে চলতি/পরের ওয়াক্ত ও countdown, নিচে পাঁচ ওয়াক্তের ছোট সারি।
/// কার্ডে চাপ দিলে নামাজ পর্দা (সব বিস্তারিত সেখানে); সারির ওয়াক্তে
/// চাপ দিলে আগের মতোই আদায়ের চিহ্ন দেওয়া যায় — তথ্য/কাজ হারায় না।
class _PrayerCard extends StatefulWidget {
  final AppColors c;
  final VoidCallback onTap;

  const _PrayerCard({required this.c, required this.onTap});

  @override
  State<_PrayerCard> createState() => _PrayerCardState();
}

class _PrayerCardState extends State<_PrayerCard> {
  final _now = ValueNotifier<DateTime>(DateTime.now());
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // শুধু এই কার্ডটাই প্রতি সেকেন্ডে বদলায়, পুরো পর্দা নয়।
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      _now.value = DateTime.now();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _now.dispose();
    super.dispose();
  }

  IconData _iconFor(PrayerKind kind) => switch (kind) {
    PrayerKind.fajr => Icons.wb_twilight_rounded,
    PrayerKind.dhuhr => Icons.wb_sunny_rounded,
    PrayerKind.asr => Icons.light_mode_rounded,
    PrayerKind.maghrib => Icons.wb_twilight_outlined,
    PrayerKind.isha => Icons.nightlight_round,
    PrayerKind.sunrise => Icons.wb_twilight_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DateTime>(
      valueListenable: _now,
      builder: (context, now, _) {
        final p = _prayerNow(now);
        final windows = p.windows;
        final current = p.current;
        final next = p.next;
        final times = p.times;
        final shown = p.shown;
        final progress = p.progress;
        return GlassCard(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          borderRadius: BorderRadius.circular(12),
          onTap: widget.onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _arc(now, shown, progress),
                  const SizedBox(width: 12),
                  Expanded(child: _details(now, shown, current, next, times)),
                ],
              ),
              const SizedBox(height: 10),
              _waqtStrip(now, windows, current),
            ],
          ),
        );
      },
    );
  }

  /// ছোট খোলা arc — মাঝখানে ওয়াক্তের icon ও নাম।
  Widget _arc(DateTime now, WaqtWindow shown, double progress) {
    final c = widget.c;
    const d = 104.0;
    return RepaintBoundary(
      child: SizedBox(
        key: const Key('prayer-circle'),
        width: d,
        height: d,
        child: CustomPaint(
          painter: _ArcPainter(
            progress: progress,
            dot: c.dot,
            track: c.notebook
                ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.14)
                : c.isLight
                ? const Color(0xFFD8E4DA)
                : Colors.white.withValues(alpha: 0.14),
          ),
          child: Center(
            child: Column(
              key: const Key('prayer-circle-text'),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (c.dot)
                  DotIcon(_iconFor(shown.kind), size: 24, color: c.textPrimary)
                else
                  Icon(_iconFor(shown.kind), size: 22, color: c.glow),
                const SizedBox(height: 2),
                SizedBox(
                  width: d * 0.56,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _waqtDisplayName(shown, now),
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _details(
    DateTime now,
    WaqtWindow shown,
    WaqtWindow? current,
    WaqtWindow next,
    PrayerTimeResult times,
  ) {
    final c = widget.c;
    final isCurrent = current != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isCurrent
                    ? 'এখন ${_waqtDisplayName(shown, now)} চলছে'
                    : 'পরের ওয়াক্ত ${_waqtDisplayName(shown, now)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: c.textSecondary),
          ],
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: c.dot
              // কালো বিন্দু pack-এ countdown বিন্দু সংখ্যায়।
              ? Semantics(
                  label: _countdownBn(
                    isCurrent
                        ? shown.end.difference(now)
                        : shown.start.difference(now),
                  ),
                  child: DotMatrixText(
                    _countdownAscii(
                      isCurrent
                          ? shown.end.difference(now)
                          : shown.start.difference(now),
                    ),
                    height: 27,
                    color: c.textPrimary,
                  ),
                )
              : Text(
                  _countdownBn(
                    isCurrent
                        ? shown.end.difference(now)
                        : shown.start.difference(now),
                  ),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 30,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
        ),
        Text(
          isCurrent
              ? 'শেষ হতে বাকি · ${bnTime(shown.start)} – ${bnTime(shown.end)}'
              : 'শুরু হতে বাকি · ${bnTime(shown.start)} – ${bnTime(shown.end)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: c.textSecondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          isCurrent
              ? 'পরের: ${_waqtDisplayName(next, now)} ${bnTime(next.start)}\n'
                    'সূর্যোদয় ${bnTime(times.sunrise)}'
                    '  ·  সূর্যাস্ত ${bnTime(times.maghrib)}'
              : 'সূর্যোদয় ${bnTime(times.sunrise)}'
                    '  ·  সূর্যাস্ত ${bnTime(times.maghrib)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: c.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  /// পাঁচ ওয়াক্তের ছোট সারি — নাম, শুরুর সময়, আদায়ের চিহ্ন।
  /// ওয়াক্তে চাপ দিলে আদায়ের চিহ্নের sheet (কার্ডের বাকি জায়গায়
  /// চাপ দিলে নামাজ পর্দা)।
  Widget _waqtStrip(
    DateTime now,
    List<WaqtWindow> windows,
    WaqtWindow? current,
  ) {
    // কালো বিন্দু pack-এ চলতি ওয়াক্তের চিহ্ন লাল, নইলে teal।
    final teal = widget.c.dot
        ? const Color(0xFFFF7A6B)
        : const Color(0xFF0E9F84);
    return ValueListenableBuilder(
      valueListenable: Hive.box('salah_log').listenable(),
      builder: (context, Box box, _) {
        final log = DeenStore.dayLog(DeenStore.dayKey(now));
        final alarmOn = DeenStore.notifEnabled && DeenStore.alarmWaqt;
        return Row(
          children: [
            for (var i = 0; i < windows.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: _waqtChip(
                  now,
                  windows[i],
                  current?.kind == windows[i].kind,
                  log[windows[i].kind.name] ?? const SalahEntry(),
                  alarmOn && DeenStore.waqtEnabled(windows[i].kind.name),
                  teal,
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _waqtChip(
    DateTime now,
    WaqtWindow w,
    bool isCurrent,
    SalahEntry entry,
    bool hasAlarm,
    Color teal,
  ) {
    final c = widget.c;
    return Material(
      color: isCurrent
          ? teal.withValues(alpha: c.notebook || c.isLight ? 0.14 : 0.22)
          : c.textSecondary.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: Key('mark-${w.kind.name}'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showMarkSheet(context, widget.c, w, now, entry),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      _waqtDisplayName(w, now),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: isCurrent
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  if (hasAlarm) ...[
                    const SizedBox(width: 3),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF5B43C),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                bnTime(w.start),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  color: c.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 3),
              Container(
                width: 16,
                height: 16,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: entry.done ? teal : Colors.transparent,
                  border: Border.all(
                    color: entry.done
                        ? teal
                        : c.textSecondary.withValues(alpha: 0.55),
                    width: 1.4,
                  ),
                ),
                child: entry.done
                    ? const Icon(
                        Icons.check_rounded,
                        size: 11,
                        color: Colors.white,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Minimal খোলা arc: পাতলা gradient (teal→সবুজ→হলুদ), নামাজ পর্দার
/// arc-এর একই ধাঁচ — শুধু ছোট।
class _ArcPainter extends CustomPainter {
  final double progress;
  final Color track;

  /// কালো বিন্দু pack: track ধূসর বিন্দু, অগ্রগতি লাল বিন্দু।
  final bool dot;

  const _ArcPainter({
    required this.progress,
    required this.track,
    this.dot = false,
  });

  static const _gradient = [
    Color(0xFF14B8A6),
    Color(0xFF22C55E),
    Color(0xFFFACC15),
  ];

  Color _colorAt(double t) {
    if (t < 0.5) return Color.lerp(_gradient[0], _gradient[1], t * 2)!;
    return Color.lerp(_gradient[1], _gradient[2], (t - 0.5) * 2)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = size.width * 0.055;
    final radius = math.min(size.width, size.height) / 2 - stroke / 2 - 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    // উপর থেকে শুরু করে নিচে খোলা arc (সালাহ পর্দার মতো ২২০°)।
    const startAngle = -math.pi / 2 - 110 * math.pi / 180;
    const sweepAngle = 220 * math.pi / 180;
    canvas.drawArc(
      rect,
      startAngle,
      sweepAngle,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = track,
    );
    final p = progress.clamp(0.0, 1.0);
    const steps = 90;
    final paint = Paint()..style = PaintingStyle.fill;
    if (dot) {
      // পুরো arc ধূসর বিন্দুতে, তার ওপরে অগ্রগতির লাল বিন্দু।
      for (var i = 0; i < steps; i++) {
        final t = i / steps;
        final a = startAngle + sweepAngle * t;
        paint.color = t <= p
            ? const Color(0xFFFF7A6B)
            : const Color(0xFF45464E);
        canvas.drawCircle(
          center + Offset(math.cos(a) * radius, math.sin(a) * radius),
          stroke / 2,
          paint,
        );
      }
      return;
    }
    for (var i = 0; i < steps * p; i++) {
      final t = i / steps;
      final a = startAngle + sweepAngle * t;
      paint.color = _colorAt(t);
      canvas.drawCircle(
        center + Offset(math.cos(a) * radius, math.sin(a) * radius),
        stroke / 2,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.progress != progress || old.track != track || old.dot != dot;
}

// ─── ভাগ করা আজকের হিসাব (কার্ড layout ও বিন্দু layout দুটোই ব্যবহার করে) ──
class _TaskStats {
  final int dueToday;
  final int doneToday;
  final int overdue;
  final Task? nextTask;

  /// বিন্দু layout-এর তালিকা: মেয়াদ পেরোনো/আজকের বাকি কাজ আগে
  /// (deadline, তারপর priority), তারপর আজ শেষ করা কাজ।
  final List<Task> todayTasks;

  const _TaskStats({
    required this.dueToday,
    required this.doneToday,
    required this.overdue,
    required this.nextTask,
    required this.todayTasks,
  });

  int get totalToday => dueToday + doneToday;
  double get fraction => totalToday == 0 ? 0 : doneToday / totalToday;
}

_TaskStats _taskStats(Box<Task> box, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  var dueToday = 0;
  var doneToday = 0;
  var overdue = 0;
  Task? nextTask;
  final pending = <Task>[];
  final done = <Task>[];
  for (final t in box.values) {
    if (t.archived) continue;
    final deadline = t.deadline;
    if (!t.isCompleted && deadline != null) {
      final d = DateTime(deadline.year, deadline.month, deadline.day);
      if (d == today) dueToday++;
      if (d.isBefore(today)) overdue++;
      if (!d.isAfter(today)) {
        pending.add(t);
        // পরের কাজ: মেয়াদ পেরোনো/আজকের মধ্যে সবচেয়ে আগের
        // deadline, সমান হলে বেশি priority আগে।
        final cur = nextTask;
        if (cur == null ||
            deadline.isBefore(cur.deadline!) ||
            (deadline.isAtSameMomentAs(cur.deadline!) &&
                t.priority > cur.priority)) {
          nextTask = t;
        }
      }
    }
    final completedAt = t.completedAt;
    if (t.isCompleted &&
        completedAt != null &&
        DateTime(completedAt.year, completedAt.month, completedAt.day) ==
            today) {
      doneToday++;
      done.add(t);
    }
  }
  pending.sort((a, b) {
    final byDeadline = a.deadline!.compareTo(b.deadline!);
    return byDeadline != 0 ? byDeadline : b.priority.compareTo(a.priority);
  });
  done.sort((a, b) => (b.completedAt ?? now).compareTo(a.completedAt ?? now));
  return _TaskStats(
    dueToday: dueToday,
    doneToday: doneToday,
    overdue: overdue,
    nextTask: nextTask,
    todayTasks: [...pending, ...done],
  );
}

class _LearnStats {
  final int doneCount;
  final int total;
  final List<String> remaining;
  final int streak;
  final Set<String> doneKinds;

  const _LearnStats({
    required this.doneCount,
    required this.total,
    required this.remaining,
    required this.streak,
    required this.doneKinds,
  });

  double get fraction => total == 0 ? 0 : doneCount / total;
}

/// Dashboard-এ পুরো শিক্ষা প্যাকেজ load করা হয় না (ভারী data parse) —
/// শুধু deen_meta-র done তালিকা থেকে হিসাব, তাই মূল পর্দা ধীর হয় না।
_LearnStats _learnStats(DateTime now) {
  final done = Hive.isBoxOpen('deen_meta')
      ? TodayLearn.doneKinds(now)
      : const <String>{};
  final total = LearnKind.values.length;
  return _LearnStats(
    doneCount: LearnKind.values.where((k) => done.contains(k.key)).length,
    total: total,
    remaining: LearnKind.values
        .where((k) => !done.contains(k.key))
        .map((k) => k.label)
        .toList(),
    streak: Hive.isBoxOpen('deen_meta') ? TodayLearn.streakDays(today: now) : 0,
    doneKinds: done,
  );
}

Listenable _deenMetaListenable() => Hive.isBoxOpen('deen_meta')
    ? Hive.box('deen_meta').listenable()
    : ValueNotifier<int>(0);

int _tasbihTodayTotal() {
  var total = 0;
  try {
    final today = TasbihStore.dayKey(DateTime.now());
    for (final h in TasbihStore.history()) {
      if (h.date == today) total += h.total;
    }
  } catch (_) {
    total = 0;
  }
  return total;
}

class _ExpenseStats {
  final double todayTotal;
  final double monthSpend;
  final double budgetTotal;

  const _ExpenseStats({
    required this.todayTotal,
    required this.monthSpend,
    required this.budgetTotal,
  });

  double? get budgetFraction =>
      budgetTotal > 0 ? monthSpend / budgetTotal : null;
}

_ExpenseStats _expenseStats(Box<Expense> box, DateTime now) {
  var todayTotal = 0.0;
  var monthSpend = 0.0;
  for (final e in box.values) {
    if (e.isIncome) continue;
    if (e.date.year == now.year && e.date.month == now.month) {
      monthSpend += e.amount;
      if (e.date.day == now.day) todayTotal += e.amount;
    }
  }
  final budgetTotal = Hive.isBoxOpen('money_settings')
      ? MoneyIntel.budgets(Hive.box('money_settings')).values
            .fold<double>(0, (x, y) => x + y)
      : 0.0;
  return _ExpenseStats(
    todayTotal: todayTotal,
    monthSpend: monthSpend,
    budgetTotal: budgetTotal,
  );
}

/// আজকের দোয়ার Future একবারই তৈরি — rebuild-এ আবার load/flicker নয়।
/// কার্ডের _DuaTile ও বিন্দু layout-এর হিসাব দুটোই এটা ব্যবহার করে।
class _TodayDuaBuilder extends StatefulWidget {
  final Widget Function(
    BuildContext context,
    DuaSuggestion? suggestion,
    bool waiting,
  )
  builder;

  const _TodayDuaBuilder({required this.builder});

  @override
  State<_TodayDuaBuilder> createState() => _TodayDuaBuilderState();
}

class _TodayDuaBuilderState extends State<_TodayDuaBuilder> {
  late final Future<DuaSuggestion?> _today = DuaRecommender.today();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DuaSuggestion?>(
      future: _today,
      builder: (context, snapshot) => widget.builder(
        context,
        snapshot.data,
        snapshot.connectionState == ConnectionState.waiting,
      ),
    );
  }
}

// ─── বড় কার্ড: আজকের কাজ ────────────────────────────────────────────────────
/// আজকের কাজ কয়টা, শেষ কয়টা, পরের কাজটা কোনটা — চাপ দিলে কাজ tab।
class _TasksCard extends StatelessWidget {
  final AppColors c;
  final VoidCallback onTap;

  const _TasksCard({required this.c, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Hive.box<Task>('tasks').listenable(),
      builder: (context, Box<Task> box, _) {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final stats = _taskStats(box, now);
        final dueToday = stats.dueToday;
        final doneToday = stats.doneToday;
        final overdue = stats.overdue;
        final totalToday = stats.totalToday;
        final String headline;
        if (totalToday == 0 && overdue == 0) {
          headline = 'আজ কোনো কাজ নেই';
        } else if (dueToday == 0 && overdue == 0) {
          headline = 'আজকের সব কাজ শেষ';
        } else {
          headline =
              'আজ ${bnNum(totalToday)}টার মধ্যে ${bnNum(doneToday)}টা শেষ';
        }
        final next = stats.nextTask;
        final String nextLine;
        if (next != null) {
          final d = next.deadline!;
          final day = DateTime(d.year, d.month, d.day);
          final when = day.isBefore(today)
              ? 'মেয়াদ পেরিয়েছে'
              : (d.hour == 0 && d.minute == 0 ? 'আজ' : 'আজ ${bnTime(d)}');
          nextLine = 'পরের: ${next.title} · $when';
        } else if (totalToday > 0 || overdue > 0) {
          nextLine = 'বাকি কাজ নেই — আলহামদুলিল্লাহ';
        } else {
          nextLine = 'কাজ tab-এ নতুন কাজ যোগ করুন';
        }
        return _BigCard(
          c: c,
          icon: Icons.fact_check_rounded,
          title: 'আজকের কাজ',
          headline: headline,
          detail: nextLine,
          badge: overdue > 0 ? '${bnNum(overdue)}টা মেয়াদ পেরিয়েছে' : null,
          fraction: totalToday == 0 ? null : doneToday / totalToday,
          accent: c.primary,
          onTap: onTap,
        );
      },
    );
  }
}

// ─── বড় কার্ড: আজকের শিক্ষা ─────────────────────────────────────────────────
/// আজকের প্যাকেজের অগ্রগতি (আয়াত/দুআ/হাদিস/আরবি শব্দ) — চাপ দিলে
/// আজকের শিক্ষা পর্দা। Dashboard-এ পুরো প্যাকেজ load করা হয় না
/// (ভারী data parse) — শুধু deen_meta-র done তালিকা থেকে হিসাব,
/// তাই মূল পর্দা ধীর হয় না।
class _LearnCard extends StatelessWidget {
  final AppColors c;
  final VoidCallback onTap;

  const _LearnCard({required this.c, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _deenMetaListenable(),
      builder: (context, _) {
        final stats = _learnStats(DateTime.now());
        final total = stats.total;
        final doneCount = stats.doneCount;
        final remaining = stats.remaining;
        final streak = stats.streak;
        final String headline;
        final String detail;
        if (doneCount >= total) {
          headline = 'আজকের শিক্ষা সম্পূর্ণ';
          detail = 'আয়াত · দুআ · হাদিস · আরবি শব্দ — সব শেষ';
        } else if (doneCount == 0) {
          headline = 'আজকের প্যাকেজ বাকি';
          detail = 'আয়াত · দুআ · হাদিস · আরবি শব্দ';
        } else {
          headline = '${bnNum(total)}টির মধ্যে ${bnNum(doneCount)}টি শেষ';
          detail = 'বাকি: ${remaining.join(' · ')}';
        }
        return _BigCard(
          c: c,
          icon: Icons.school_rounded,
          title: 'আজকের শিক্ষা',
          headline: headline,
          detail: detail,
          badge: streak > 0 ? 'টানা ${bnNum(streak)} দিন' : null,
          fraction: total == 0 ? null : doneCount / total,
          accent: c.secondary,
          onTap: onTap,
        );
      },
    );
  }
}

/// বড় কার্ডের সাধারণ কাঠামো: icon লেখার পাশে, headline, detail,
/// অগ্রগতির পাতলা bar — slim, হালকা radius, সব pack-এ একই।
class _BigCard extends StatelessWidget {
  final AppColors c;
  final IconData icon;
  final String title;
  final String headline;
  final String detail;
  final String? badge;
  final double? fraction;
  final Color accent;
  final VoidCallback onTap;

  const _BigCard({
    required this.c,
    required this.icon,
    required this.title,
    required this.headline,
    required this.detail,
    this.badge,
    this.fraction,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.dot
                      ? Colors.transparent
                      : accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: c.dot
                    ? DotIcon(icon, size: 26, color: c.textPrimary)
                    : Icon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.textSecondary,
                      ),
                    ),
                    Text(
                      headline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badge!,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ],
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: c.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: c.textSecondary),
          ),
          if (fraction != null) ...[
            const SizedBox(height: 8),
            if (c.dot)
              DotProgress(fraction: fraction!)
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: fraction!.clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: c.textSecondary.withValues(alpha: 0.15),
                  valueColor: AlwaysStoppedAnimation(accent),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ─── ছোট shortcut সারি: তাসবিহ / দুআ / খরচ ──────────────────────────────────
class _ShortcutRow extends StatelessWidget {
  final AppColors c;
  final VoidCallback onTasbih;
  final VoidCallback onDua;
  final VoidCallback onExpense;

  const _ShortcutRow({
    required this.c,
    required this.onTasbih,
    required this.onDua,
    required this.onExpense,
  });

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _TasbihTile(c: c, onTap: onTasbih),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _DuaTile(c: c, onTap: onDua),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _ExpenseTile(c: c, onTap: onExpense),
          ),
        ],
      ),
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  final AppColors c;
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final double? fraction;
  final VoidCallback onTap;

  const _ShortcutTile({
    required this.c,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    this.fraction,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.dot
                      ? Colors.transparent
                      : accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: c.dot
                    ? DotIcon(icon, size: 22, color: c.textPrimary)
                    : Icon(icon, size: 15, color: accent),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              height: 1.35,
              color: c.textSecondary,
            ),
          ),
          if (fraction != null) ...[
            const SizedBox(height: 7),
            if (c.dot)
              DotProgress(fraction: fraction!, dots: 12)
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: fraction!.clamp(0.0, 1.0),
                  minHeight: 5,
                  backgroundColor: c.textSecondary.withValues(alpha: 0.15),
                  valueColor: AlwaysStoppedAnimation(
                    fraction! >= 1 ? c.expense : accent,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _TasbihTile extends StatelessWidget {
  final AppColors c;
  final VoidCallback onTap;

  const _TasbihTile({required this.c, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Hive.box('tasbih_session').listenable(),
      builder: (context, Box box, _) {
        final total = _tasbihTodayTotal();
        return _ShortcutTile(
          c: c,
          icon: Icons.circle_outlined,
          title: 'তাসবিহ',
          subtitle: total == 0 ? 'আজ শুরু হয়নি' : 'আজ ${bnNum(total)} বার',
          accent: c.secondary,
          onTap: onTap,
        );
      },
    );
  }
}

class _DuaTile extends StatelessWidget {
  final AppColors c;
  final VoidCallback onTap;

  const _DuaTile({required this.c, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return _TodayDuaBuilder(
      builder: (context, suggestion, waiting) => _ShortcutTile(
        c: c,
        icon: Icons.volunteer_activism_rounded,
        title: 'আজকের দোয়া',
        subtitle:
            suggestion?.dua.displayTitle ??
            (waiting ? 'লোড হচ্ছে…' : 'দোয়া লাইব্রেরি খুলুন'),
        accent: c.glow,
        onTap: onTap,
      ),
    );
  }
}

/// খরচ shortcut: আজকের খরচ + মাসের বাজেট অবস্থা (বাজেট সেট থাকলে
/// কত % খরচ ও বাকি কত; না থাকলে সেট করার ইঙ্গিত) — বিস্তারিত অর্থ tab-এ।
class _ExpenseTile extends StatelessWidget {
  final AppColors c;
  final VoidCallback onTap;

  const _ExpenseTile({required this.c, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Hive.box<Expense>('expenses').listenable(),
      builder: (context, Box<Expense> box, _) {
        final stats = _expenseStats(box, DateTime.now());
        final todayTotal = stats.todayTotal;
        final monthSpend = stats.monthSpend;
        final budgetTotal = stats.budgetTotal;
        final todayLine = todayTotal == 0
            ? 'আজ খরচ নেই'
            : 'আজ ${bnNum(MoneyIntel.fmt(todayTotal))}';
        final String subtitle;
        double? fraction;
        if (budgetTotal > 0) {
          final ratio = monthSpend / budgetTotal;
          fraction = ratio;
          final left = budgetTotal - monthSpend;
          subtitle =
              '$todayLine\nবাজেটের ${bnNum((ratio * 100).round())}% খরচ\n'
              '${left >= 0 ? 'বাকি ${bnNum(MoneyIntel.fmt(left))}' : 'বেশি ${bnNum(MoneyIntel.fmt(-left))}'}';
        } else {
          subtitle = '$todayLine\nবাজেট সেট নেই';
        }
        return _ShortcutTile(
          c: c,
          icon: Icons.account_balance_wallet_rounded,
          title: 'খরচ',
          subtitle: subtitle,
          accent: c.income,
          fraction: fraction,
          onTap: onTap,
        );
      },
    );
  }
}

// ─── কালো বিন্দু pack: খোলা layout (কার্ড-ঘেরা নয়, preview অনুযায়ী) ──────
const _dotRed = Color(0xFFFF7A6B);
const _dotTrack = Color(0xFF45464E);

/// বিন্দু আংটির circle progress: ভরা অংশ সাদা বিন্দু, বাকিটা ধূসর;
/// নামাজের বৃত্তে লাল কাঁটা বর্তমান অবস্থান দেখায়।
class _DotRing extends StatelessWidget {
  final double size;
  final double progress;
  final bool hand;
  final Widget? child;

  const _DotRing({
    super.key,
    required this.size,
    required this.progress,
    this.hand = false,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _DotRingPainter(
            progress: progress.clamp(0.0, 1.0),
            hand: hand,
          ),
          child: child == null ? null : Center(child: child),
        ),
      ),
    );
  }
}

class _DotRingPainter extends CustomPainter {
  final double progress;
  final bool hand;

  const _DotRingPainter({required this.progress, required this.hand});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final dotRadius = (size.width * 0.021).clamp(1.5, 3.4);
    final radius = size.width / 2 - dotRadius - 1;
    final count = (2 * math.pi * radius / (dotRadius * 3.1)).round().clamp(
      18,
      64,
    );
    final filled = (progress * count).round();
    Offset at(int i) {
      final a = -math.pi / 2 + 2 * math.pi * i / count;
      return center + Offset(math.cos(a) * radius, math.sin(a) * radius);
    }

    drawDots(
      canvas,
      [for (var i = filled; i < count; i++) at(i)],
      dotRadius,
      _dotTrack,
    );
    drawDots(
      canvas,
      [for (var i = 0; i < filled; i++) at(i)],
      dotRadius,
      Colors.white,
    );
    final paint = Paint()..style = PaintingStyle.fill;
    if (hand) {
      // ছোট লাল দাগ শুধু আংটির কাছে — মাঝের লেখার ওপর দিয়ে নয়।
      final a = -math.pi / 2 + 2 * math.pi * progress;
      final dir = Offset(math.cos(a), math.sin(a));
      final tip = center + dir * radius;
      canvas.drawLine(
        center + dir * (radius - size.width * 0.09),
        tip,
        Paint()
          ..color = _dotRed
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round,
      );
      paint.color = _dotRed;
      canvas.drawCircle(tip, dotRadius * 1.5, paint);
    }
  }

  @override
  bool shouldRepaint(_DotRingPainter old) =>
      old.progress != progress || old.hand != hand;
}

/// অংশের শিরোনাম — নিচে কোনো রেখা নয়, ফাঁকা জায়গাই বিভাজক।
class _DotSectionTitle extends StatelessWidget {
  final AppColors c;
  final String title;
  final VoidCallback? onTap;

  const _DotSectionTitle({required this.c, required this.title, this.onTap});

  @override
  Widget build(BuildContext context) {
    final head = Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
        ),
        if (onTap != null)
          Icon(Icons.chevron_right_rounded, size: 20, color: c.textSecondary),
      ],
    );
    if (onTap == null) return head;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: head,
      ),
    );
  }
}

/// বিন্দু layout-এর header: শুভেচ্ছা পুরো প্রস্থে (কাটে না), নিচে
/// তারিখ, তার নিচে জায়গা + sync pill + command এক সারিতে — sync
/// pill আর লেখার ওপরে ভাসে না, নিজের জায়গা পায়।
class _DotHeader extends StatelessWidget {
  final AppColors c;
  final VoidCallback onCommand;

  const _DotHeader({required this.c, required this.onCommand});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final bangla = banglaDate(now);
    final hijri = PrayerDayService.hijriOf(now);
    final place = DeenStore.placeName;
    return Column(
      key: const Key('dot-header'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder(
          valueListenable: Hive.box('settings')
              .listenable(keys: const [UserName.key]),
          builder: (context, Box<dynamic> box, _) {
            final name = UserName.name;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'আসসালামু আলাইকুম',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: name.isEmpty ? 26 : 15,
                    height: 1.2,
                    fontWeight: name.isEmpty
                        ? FontWeight.w800
                        : FontWeight.w600,
                    color: name.isEmpty ? c.textPrimary : c.textSecondary,
                  ),
                ),
                if (name.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 26,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Text(
          '${_weekdays[now.weekday - 1]} · ${bnNum(now.day)} '
          '${_gregMonths[now.month - 1]} ${bnNum(now.year)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14.5, color: c.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          '${bnNum(hijri.day)} '
          '${PrayerDayService.hijriMonthNames[hijri.month - 1]} '
          '${bnNum(hijri.year)} হিজরি · ${bnNum(bangla.day)} ${bangla.month}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: c.textSecondary),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Flexible(
              child: Container(
                key: const Key('dot-place'),
                constraints: const BoxConstraints(maxWidth: 190),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF24252B),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.place_rounded,
                      size: 15,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        place ?? 'অবস্থান নেই',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            const Flexible(child: SyncStatusChip()),
            const Spacer(),
            GestureDetector(
              key: const Key('dot-command'),
              onTap: onCommand,
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.cardColor.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: c.textSecondary.withValues(alpha: 0.25),
                  ),
                ),
                child: const Icon(Icons.bolt_rounded, size: 18, color: _dotRed),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String _periodOf(DateTime t) => switch (t.hour) {
  < 5 => 'রাত',
  < 7 => 'ভোর',
  < 12 => 'সকাল',
  < 15 => 'দুপুর',
  < 18 => 'বিকাল',
  < 20 => 'সন্ধ্যা',
  _ => 'রাত',
};

/// বাকি সময় ছোট আকারে (ঘণ্টা:মিনিট, ঘণ্টার কম হলে মিনিট:সেকেন্ড) —
/// বৃত্তের মাঝে preview-র মতো "বাকি ১:২৪"।
String _remainingShort(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final mm = (d.inMinutes % 60).toString().padLeft(2, '0');
  if (d.inHours > 0) return bnNum('${d.inHours}:$mm');
  final ss = (d.inSeconds % 60).toString().padLeft(2, '0');
  return bnNum('${d.inMinutes}:$ss');
}

/// বিন্দু layout-এর নামাজ অংশ: বড় বিন্দু-আংটি বৃত্ত (কাঁটা, মাঝে
/// ওয়াক্ত + বাকি সময়) ও পাশে ফজর/সূর্যোদয়/যোহর(শুক্রবারে জুমআ)/
/// আসর/মাগরিব/এশার লম্বা তালিকা। ওয়াক্তে চাপে আদায়ের sheet,
/// শিরোনাম/বৃত্তে চাপে নামাজ পর্দা। Countdown প্রতি সেকেন্ডে শুধু
/// এই অংশটাই rebuild হয়।
class _DotPrayerSection extends StatefulWidget {
  final AppColors c;
  final VoidCallback onTap;

  const _DotPrayerSection({required this.c, required this.onTap});

  @override
  State<_DotPrayerSection> createState() => _DotPrayerSectionState();
}

class _DotPrayerSectionState extends State<_DotPrayerSection> {
  // প্রতি সেকেন্ডে শুধু বৃত্তের countdown বদলায়; ওয়াক্ত তালিকা
  // মিনিট বদলালেই কেবল rebuild — পুরো অংশ নয়, lag কমে।
  final _now = ValueNotifier<DateTime>(DateTime.now());
  final _minute = ValueNotifier<int>(DateTime.now().minute);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now();
      _now.value = now;
      if (_minute.value != now.minute) _minute.value = now.minute;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _now.dispose();
    _minute.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DotSectionTitle(c: c, title: 'নামাজ', onTap: widget.onTap),
        const SizedBox(height: 16),
        _content(context),
      ],
    );
  }

  Widget _content(BuildContext context) {
    final c = widget.c;
    return LayoutBuilder(
      builder: (context, cons) {
        final circleSize = (cons.maxWidth * 0.40).clamp(104.0, 152.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder<DateTime>(
              valueListenable: _now,
              builder: (context, now, _) {
                final p = _prayerNow(now);
                return GestureDetector(
                  onTap: widget.onTap,
                  child: _DotRing(
                    key: const Key('dot-prayer-circle'),
                    size: circleSize,
                    progress: p.progress,
                    hand: true,
                    child: SizedBox(
                      width: circleSize * 0.74,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _waqtDisplayName(p.shown, now),
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 16,
                                height: 1.1,
                                fontWeight: FontWeight.w800,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'বাকি',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.textSecondary,
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Semantics(
                              label: 'বাকি ${_countdownBn(p.remaining(now))}',
                              child: Text(
                                _remainingShort(p.remaining(now)),
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 24,
                                  height: 1.1,
                                  fontWeight: FontWeight.w800,
                                  color: _dotRed,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              p.isCurrent
                                  ? 'শেষ ${bnTime(p.shown.end)}'
                                  : '${_periodOf(p.shown.start)} '
                                        '${bnTime(p.shown.start)}',
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.textSecondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ValueListenableBuilder<int>(
                valueListenable: _minute,
                builder: (context, _, _) {
                  final now = DateTime.now();
                  final p = _prayerNow(now);
                  final rows = <WaqtWindow>[
                    p.windows[0],
                    WaqtWindow(
                      kind: PrayerKind.sunrise,
                      name: PrayerDayService.names[PrayerKind.sunrise]!,
                      start: p.times.sunrise,
                      end: p.times.dhuhr,
                    ),
                    ...p.windows.skip(1),
                  ];
                  return ValueListenableBuilder(
                    valueListenable: Hive.box('salah_log').listenable(),
                    builder: (context, Box box, _) {
                      final log = DeenStore.dayLog(DeenStore.dayKey(now));
                      final alarmOn =
                          DeenStore.notifEnabled && DeenStore.alarmWaqt;
                      return Column(
                        children: [
                          for (final w in rows)
                            _waqtRow(context, now, p, w, log, alarmOn),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _waqtRow(
    BuildContext context,
    DateTime now,
    _PrayerNow p,
    WaqtWindow w,
    Map<String, SalahEntry> log,
    bool alarmOn,
  ) {
    final c = widget.c;
    final isSunrise = w.kind == PrayerKind.sunrise;
    final entry = log[w.kind.name] ?? const SalahEntry();
    // সূর্যোদয় নামাজ নয় — সময় পেরিয়ে গেলে টিক, আদায়ের sheet নেই।
    final done = isSunrise ? now.isAfter(w.start) : entry.done;
    final isShown = p.shown.kind == w.kind;
    final nameColor = isShown
        ? _dotRed
        : done
        ? c.textSecondary
        : c.textPrimary;
    return Column(
      children: [
        InkWell(
          key: Key('mark-${w.kind.name}'),
          onTap: isSunrise
              ? widget.onTap
              : () => _showMarkSheet(context, c, w, now, entry),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: done
                      ? const Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: _dotRed,
                        )
                      : null,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          _waqtDisplayName(w, now),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: isShown
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: nameColor,
                          ),
                        ),
                      ),
                      if (!isSunrise &&
                          alarmOn &&
                          DeenStore.waqtEnabled(w.kind.name)) ...[
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.notifications_rounded,
                          size: 13,
                          color: Color(0xFFF5B43C),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  bnTime(w.start),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isShown ? FontWeight.w800 : FontWeight.w600,
                    color: isShown ? _dotRed : c.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
        Divider(
          height: 1,
          thickness: 1,
          color: Colors.white.withValues(alpha: 0.07),
        ),
      ],
    );
  }
}

/// বিন্দু layout-এর আজকের অগ্রগতি: কাজ ও শিক্ষার দুটো বড় বিন্দু-আংটি
/// circle progress (%সহ), নিচে আজকের আমলের লম্বা বিন্দু progress bar
/// (নামাজ আদায় + শিক্ষা + আজকের কাজ শেষ / সব মিলিয়ে মোট)।
class _DotProgressSection extends StatelessWidget {
  final AppColors c;
  final VoidCallback onTasks;
  final VoidCallback onLearn;

  const _DotProgressSection({
    required this.c,
    required this.onTasks,
    required this.onLearn,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        Hive.box<Task>('tasks').listenable(),
        Hive.box('salah_log').listenable(),
        _deenMetaListenable(),
      ]),
      builder: (context, _) {
        final now = DateTime.now();
        final tasks = _taskStats(Hive.box<Task>('tasks'), now);
        final learn = _learnStats(now);
        final prayerDone = DeenStore.dayLog(DeenStore.dayKey(now)).values
            .where((e) => e.done)
            .length;
        final amalDone = prayerDone + learn.doneCount + tasks.doneToday;
        final amalTotal = 5 + learn.total + tasks.totalToday;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DotSectionTitle(c: c, title: 'আজকের অগ্রগতি'),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, cons) {
                final size = math.min(132.0, (cons.maxWidth - 48) / 2);
                return Row(
                  children: [
                    Expanded(
                      child: Center(
                        child: _progressCircle(
                          key: const Key('dot-progress-tasks'),
                          size: size,
                          fraction: tasks.fraction,
                          label:
                              'কাজ ${bnNum(tasks.doneToday)}/'
                              '${bnNum(tasks.totalToday)}',
                          onTap: onTasks,
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: Center(
                        child: _progressCircle(
                          key: const Key('dot-progress-learn'),
                          size: size,
                          fraction: learn.fraction,
                          label:
                              'শিক্ষা ${bnNum(learn.doneCount)}/'
                              '${bnNum(learn.total)}',
                          onTap: onLearn,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'আজকের আমল',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                Text(
                  '${bnNum(amalDone)}/${bnNum(amalTotal)}',
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: _dotRed,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              key: const Key('dot-amal-bar'),
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: amalTotal == 0 ? 0 : amalDone / amalTotal,
                minHeight: 6,
                backgroundColor: _dotTrack,
                valueColor: const AlwaysStoppedAnimation(_dotRed),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _progressCircle({
    required Key key,
    required double size,
    required double fraction,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: _DotRing(
        size: size,
        progress: fraction,
        child: SizedBox(
          width: size * 0.74,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${bnNum((fraction.clamp(0.0, 1.0) * 100).round())}%',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 30,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// বিন্দু layout-এর আজকের হিসাব: তসবিহ আজকের বার, আজকের দোয়া,
/// আজকের খরচ — ছোট বিন্দু আংটি, খাড়া বিন্দু-রেখায় ভাগ।
class _DotHisabSection extends StatelessWidget {
  final AppColors c;
  final VoidCallback onTasbih;
  final VoidCallback onDua;
  final VoidCallback onExpense;

  const _DotHisabSection({
    required this.c,
    required this.onTasbih,
    required this.onDua,
    required this.onExpense,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('dot-hisab'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DotSectionTitle(c: c, title: 'আজকের হিসাব'),
        const SizedBox(height: 16),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _tasbihCell()),
              Expanded(child: _duaCell()),
              Expanded(child: _expenseCell()),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cell({
    required Key key,
    required double ringProgress,
    required String label,
    required String value,
    required String sub,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _DotRing(size: 44, progress: ringProgress),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: c.textSecondary),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 20,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tasbihCell() {
    return ValueListenableBuilder(
      valueListenable: Hive.box('tasbih_session').listenable(),
      builder: (context, Box box, _) {
        final total = _tasbihTodayTotal();
        // আংটি পরের ১০০-র দিকে অগ্রগতি দেখায়।
        final ring = total == 0
            ? 0.0
            : (total % 100 == 0 ? 1.0 : (total % 100) / 100);
        return _cell(
          key: const Key('dot-hisab-tasbih'),
          ringProgress: ring,
          label: 'তসবিহ',
          value: bnNum(total),
          sub: 'বার',
          onTap: onTasbih,
        );
      },
    );
  }

  Widget _duaCell() {
    return ListenableBuilder(
      listenable: _deenMetaListenable(),
      builder: (context, _) {
        final duaDone = _learnStats(DateTime.now()).doneKinds
            .contains(LearnKind.dua.key);
        return _TodayDuaBuilder(
          builder: (context, suggestion, waiting) => _cell(
            key: const Key('dot-hisab-dua'),
            ringProgress: duaDone ? 1 : 0,
            label: 'আজকের দোয়া',
            value: 'পড়ুন',
            sub:
                suggestion?.dua.displayTitle ??
                (waiting ? 'লোড হচ্ছে…' : 'দোয়া লাইব্রেরি'),
            onTap: onDua,
          ),
        );
      },
    );
  }

  Widget _expenseCell() {
    return ValueListenableBuilder(
      valueListenable: Hive.box<Expense>('expenses').listenable(),
      builder: (context, Box<Expense> box, _) {
        final stats = _expenseStats(box, DateTime.now());
        return _cell(
          key: const Key('dot-hisab-expense'),
          ringProgress: (stats.budgetFraction ?? 0).clamp(0.0, 1.0),
          label: 'খরচ',
          value: bnNum(MoneyIntel.fmt(stats.todayTotal)),
          sub: 'আজ',
          onTap: onExpense,
        );
      },
    );
  }
}

/// বিন্দু layout-এর আজকের কাজ তালিকা: আসল কাজ, শেষ হলে টিক + কাটা
/// দাগ; যেকোনো সারিতে চাপ দিলে কাজ tab।
class _DotTasksSection extends StatelessWidget {
  final AppColors c;
  final VoidCallback onTap;

  const _DotTasksSection({required this.c, required this.onTap});

  static const _maxRows = 6;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Hive.box<Task>('tasks').listenable(),
      builder: (context, Box<Task> box, _) {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final tasks = _taskStats(box, now).todayTasks;
        final shown = tasks.take(_maxRows).toList();
        return Column(
          key: const Key('dot-tasks-list'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DotSectionTitle(c: c, title: 'আজকের কাজ', onTap: onTap),
            const SizedBox(height: 10),
            if (shown.isEmpty)
              InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'আজ কোনো কাজ নেই — কাজ tab-এ যোগ করুন',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: c.textSecondary),
                  ),
                ),
              ),
            for (var i = 0; i < shown.length; i++) _taskRow(shown[i], i, today),
            if (tasks.length > shown.length)
              InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Text(
                    'আরও ${bnNum(tasks.length - shown.length)}টা কাজ ›',
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: _dotRed,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _taskRow(Task t, int index, DateTime today) {
    final done = t.isCompleted;
    final deadline = t.deadline;
    final overdue =
        !done &&
        deadline != null &&
        DateTime(deadline.year, deadline.month, deadline.day).isBefore(today);
    final String? trailing = overdue
        ? 'মেয়াদ পেরিয়েছে'
        : (!done &&
                  deadline != null &&
                  !(deadline.hour == 0 && deadline.minute == 0)
              ? bnTime(deadline)
              : null);
    return Column(
      children: [
        InkWell(
          key: Key('dot-task-row-$index'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done ? _dotRed : Colors.transparent,
                    border: Border.all(
                      color: done ? _dotRed : _dotTrack,
                      width: 1.6,
                    ),
                  ),
                  child: done
                      ? const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: Colors.white,
                        )
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: done ? c.textSecondary : c.textPrimary,
                      decoration: done ? TextDecoration.lineThrough : null,
                      decorationColor: c.textSecondary,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    trailing,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: overdue ? _dotRed : c.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Divider(
          height: 1,
          thickness: 1,
          color: Colors.white.withValues(alpha: 0.07),
        ),
      ],
    );
  }
}

/// শুক্রবারে মূল পর্দার জুমুআ মোবারক কার্ড — চাপ দিলে জুমুআর পেজ।
class _JumuaCard extends StatelessWidget {
  final AppColors c;
  final VoidCallback onTap;
  const _JumuaCard({required this.c, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final done = Hive.isBoxOpen('deen_meta')
        ? JumuaAmal.doneFor(
            Hive.box('deen_meta'),
            JumuaAmal.fridayOf(DateTime.now()),
          ).length
        : 0;
    final total = JumuaAmal.items.length;
    return FridayArchCard(
      onTap: onTap,
      archHeight: 30,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 14),
      child: Column(
        children: [
          Text(
            'جُمُعَة مُبَارَكَة',
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: 'ScheherazadeNew',
              fontSize: 26,
              height: 1.3,
              color: c.secondary,
            ),
          ),
          Text(
            'জুমুআ মোবারক — আজকের আমল ${bnNum(done)}/${bnNum(total)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'NotoSerifBengali',
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          FridayProgressBar(
            fraction: total == 0 ? 0 : done / total,
            color: c.secondary,
            track: c.textPrimary.withValues(alpha: 0.14),
          ),
        ],
      ),
    );
  }
}

/// রমজানে মূল পর্দার বড় countdown কার্ড — সেহরি/ইফতারের বাকি সময়
/// live, চাপ দিলে রমজানের পেজ। চাঁদ দেখার সন্ধ্যাতেও দেখায়।
class _RamadanCard extends StatefulWidget {
  final AppColors c;
  final VoidCallback onTap;
  final DateTime? nowOverride;
  const _RamadanCard({required this.c, required this.onTap, this.nowOverride});

  @override
  State<_RamadanCard> createState() => _RamadanCardState();
}

class _RamadanCardState extends State<_RamadanCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final now = widget.nowOverride ?? DateTime.now();
    final dayNum = Ramadan.dayNumber(now);
    final schedule = PrayerDayService.ramadanSchedule(now: now);
    final target = Ramadan.countdownTarget(now, schedule: schedule);
    final gold = c.ramadan || c.friday ? c.secondary : const Color(0xFFD4AF37);
    return FridayArchCard(
      onTap: widget.onTap,
      archHeight: 30,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 14),
      child: Column(
        children: [
          Text(
            'رَمَضَان مُبَارَك',
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: 'ScheherazadeNew',
              fontSize: 26,
              height: 1.3,
              color: gold,
            ),
          ),
          Text(
            dayNum != null
                ? 'আজ ${bnNum(dayNum)} রমজান · ${Ramadan.decadeName(dayNum)}'
                : 'আগামীকাল থেকে রমজান (সম্ভাব্য) · চাঁদ দেখুন',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'NotoSerifBengali',
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            target.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              bnNum(Ramadan.countdownLabel(target.target.difference(now))),
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                color: gold,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (dayNum != null) ...[
            const SizedBox(height: 4),
            Text(
              'সেহরির শেষ ${bnTime(schedule[dayNum - 1].sehriEnd)} · '
              'ইফতার ${bnTime(schedule[dayNum - 1].iftar)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: c.textSecondary),
            ),
            const SizedBox(height: 8),
            FridayProgressBar(
              fraction: dayNum / 30,
              color: gold,
              track: c.textPrimary.withValues(alpha: 0.14),
            ),
          ],
        ],
      ),
    );
  }
}

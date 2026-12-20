import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/salah_settings_page.dart';
import 'package:lifeos/screens/deen/tasbih_screen.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/pray_times.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/multi_box_listenable.dart';
import 'package:lifeos/widgets/entrance_item.dart';
import 'package:lifeos/widgets/salah_cards.dart';

const _prayerIcons = <String, String>{
  'fajr': '🌅',
  'dhuhr': '☀️',
  'asr': '🌇',
  'maghrib': '🌆',
  'isha': '🌙',
};

const _prayerNames = <String, String>{
  'fajr': 'ফজর',
  'dhuhr': 'যোহর',
  'asr': 'আসর',
  'maghrib': 'মাগরিব',
  'isha': 'ইশা',
};

class SalahScreen extends StatefulWidget {
  const SalahScreen({super.key});

  @override
  State<SalahScreen> createState() => _SalahScreenState();
}

class _SalahScreenState extends State<SalahScreen> {
  int _tab = 0;
  String? _pending;
  final _now = ValueNotifier<DateTime>(DateTime.now());
  Timer? _timer;
  int _lastMinute = -1;

  static const _teal = Color(0xFF0E9F84);

  @override
  void initState() {
    super.initState();
    _pending = DeenNotifications.pendingPrayer;
    DeenNotifications.pendingPrayer = null;
    _lastMinute = DateTime.now().minute;
    // শুধু arc/countdown প্রতি সেকেন্ডে বদলায়; মিনিট বদলালে তালিকার
    // highlight-ও হালনাগাদ হয়। পুরো পর্দা প্রতি সেকেন্ডে rebuild নয়।
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now();
      _now.value = now;
      if (now.minute != _lastMinute) {
        _lastMinute = now.minute;
        if (mounted) setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _now.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MultiBoxListenable.boxes(
              names: const ['deen_settings'],
              builder: (context) => _header(context, c),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  Hive.box('salah_log').listenable(),
                  Hive.box('deen_settings').listenable(),
                  Hive.box('amal_log').listenable(),
                ]),
                builder: (context, _) {
                  final now = DateTime.now();
                  return _tab == 0
                      ? _todayView(context, c, now)
                      : Column(
                          children: [
                            Expanded(child: _historyView(context, c, now)),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              child: _optionsRow(context, c, now),
                            ),
                          ],
                        );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, AppColors c) {
    final now = DateTime.now();
    final hijri = PrayerDayService.hijriOf(now);
    final bangla = _banglaDate(now);
    final place = DeenStore.placeName;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 16, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_weekdays[now.weekday - 1]}, '
                  '${_bnNum(hijri.day.toString())} '
                  '${PrayerDayService.hijriMonthNames[hijri.month - 1]}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_bnNum(now.day.toString())} ${_bnMonths[now.month - 1]}, '
                  '${_bnNum(bangla.day.toString())} ${bangla.month}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            constraints: const BoxConstraints(maxWidth: 126),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: _teal,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.place_rounded, size: 15, color: Colors.white),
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
        ],
      ),
    );
  }

  static const _weekdays = [
    'সোমবার',
    'মঙ্গলবার',
    'বুধবার',
    'বৃহস্পতিবার',
    'শুক্রবার',
    'শনিবার',
    'রবিবার',
  ];

  /// বাংলাদেশের সংশোধিত বাংলা পঞ্জিকা (১৪ এপ্রিল = ১ বৈশাখ)।
  static ({int day, String month}) _banglaDate(DateTime date) {
    const months = [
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
    final dayOnly = DateTime(date.year, date.month, date.day);
    var start = DateTime(date.year, 4, 14);
    var year = date.year - 593;
    if (dayOnly.isBefore(start)) {
      start = DateTime(date.year - 1, 4, 14);
      year = date.year - 594;
    }
    var remaining = dayOnly.difference(start).inDays;
    final febYear = year + 594;
    final leap = (febYear % 4 == 0 && febYear % 100 != 0) || febYear % 400 == 0;
    final lengths = [
      31,
      31,
      31,
      31,
      31,
      31,
      30,
      30,
      30,
      30,
      leap ? 30 : 29,
      30,
    ];
    var month = 0;
    while (remaining >= lengths[month]) {
      remaining -= lengths[month];
      month++;
    }
    return (day: remaining + 1, month: months[month]);
  }

  // ─── Today: minimal arc + তালিকা + fixed option সারি (scroll ছাড়া) ────
  Widget _todayView(BuildContext context, AppColors c, DateTime now) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // নির্দিষ্ট অংশ: sun chip ৪০ + তালিকা ২৭২ + context strip ৬৪
        // + option ~৮৪ + ফাঁক ~৪৮।
        const fixed = 522.0;
        final arcHeight = (constraints.maxHeight - fixed).clamp(140.0, 268.0);
        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ValueListenableBuilder<DateTime>(
              valueListenable: _now,
              builder: (context, tick, _) => _arcSection(context, c, tick),
            ),
            const SizedBox(height: 8),
            _sunChips(c, now),
            const SizedBox(height: 10),
            _prayerList(context, c, now),
            const SizedBox(height: 10),
            _contextStrip(context, c, now),
            const SizedBox(height: 10),
            _optionsRow(context, c, now),
          ],
        );
        // খুব ছোট স্ক্রিনে overflow-এর বদলে scroll; সাধারণ ফোনে সব এক পর্দায়।
        if (constraints.maxHeight < fixed + 140) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
            child: content,
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
          child: Column(
            children: [
              SizedBox(height: arcHeight, child: content.children[0]),
              ...content.children.skip(1),
            ],
          ),
        );
      },
    );
  }

  String _displayName(WaqtWindow w, DateTime now) =>
      w.kind == PrayerKind.dhuhr && now.weekday == DateTime.friday
      ? 'জুমআ'
      : w.name;

  String _countdown(Duration d) {
    if (d.isNegative) d = Duration.zero;
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return _bnNum('$h:$m:$s');
  }

  Widget _arcSection(BuildContext context, AppColors c, DateTime now) {
    final windows = PrayerDayService.windowsFor(now);
    final current = PrayerDayService.currentWindow(now);
    final next = PrayerDayService.nextWindow(now);
    final shown = current ?? next!;
    final double progress;
    if (current != null) {
      final total = shown.end.difference(shown.start).inSeconds;
      progress = total <= 0
          ? 0
          : (now.difference(shown.start).inSeconds / total).clamp(0.0, 1.0);
    } else {
      final prev = windows.where((w) => !w.end.isAfter(now)).lastOrNull;
      final gapStart = prev?.end ?? PrayerDayService.timesFor(now).sunrise;
      final total = shown.start.difference(gapStart).inSeconds;
      progress = total <= 0
          ? 0
          : (now.difference(gapStart).inSeconds / total).clamp(0.0, 1.0);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = math.min(constraints.maxWidth, 340.0);
        final h = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : w * 0.82;
        final d = math.min(w, h);
        // লেখা arc-এর ভেতরের নিরাপদ প্রস্থে (ব্যাসের ৫৬%) FittedBox-এ
        // আটকানো — ছোট স্ক্রিনেও বাইরে যাওয়ার পথ নেই।
        final innerWidth = d * 0.56;
        Widget fitted(String text, TextStyle style) => SizedBox(
          width: innerWidth,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(text, maxLines: 1, style: style),
          ),
        );
        return Center(
          child: RepaintBoundary(
            child: SizedBox(
              key: const Key('prayer-arc'),
              width: d,
              height: d,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Theme Engine-এর যেকোনো background-এও লেখা পড়া যাক:
                  // arc-এর ভেতরে হালকা glass disc।
                  Container(
                    width: d * 0.84,
                    height: d * 0.84,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _cardColor(c),
                      border: _cardBorder(c),
                    ),
                  ),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: progress),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, animated, child) => CustomPaint(
                      size: Size(d, d),
                      painter: _ArcPainter(
                        progress: animated,
                        track: c.notebook
                            ? (c.inkColor ?? c.textPrimary).withValues(
                                alpha: 0.14,
                              )
                            : c.isLight
                            ? const Color(0xFFD8E4DA)
                            : Colors.white.withValues(alpha: 0.14),
                      ),
                      child: child,
                    ),
                    child: Align(
                      alignment: Alignment.center,
                      child: Column(
                        key: const Key('prayer-arc-text'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          fitted(
                            _displayName(shown, now),
                            TextStyle(
                              fontSize: d * 0.155,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          SizedBox(height: d * 0.012),
                          fitted(
                            current != null ? 'শেষ হতে বাকি' : 'শুরু হতে বাকি',
                            TextStyle(
                              fontSize: d * 0.082,
                              height: 1.1,
                              color: c.textSecondary,
                            ),
                          ),
                          SizedBox(height: d * 0.008),
                          fitted(
                            _countdown(
                              current != null
                                  ? shown.end.difference(now)
                                  : shown.start.difference(now),
                            ),
                            TextStyle(
                              fontSize: d * 0.16,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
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
    );
  }

  Color _cardColor(AppColors c) => c.notebook
      ? Colors.white.withValues(alpha: 0.82)
      : Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.07);

  Border _cardBorder(AppColors c) => Border.all(
    color: c.notebook
        ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.14),
  );

  String _bnTime(DateTime t) {
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return _bnNum('$hour:${t.minute.toString().padLeft(2, '0')}');
  }

  Widget _sunChips(AppColors c, DateTime now) {
    final times = PrayerDayService.timesFor(now);
    Widget chip(IconData icon, String label, DateTime time) => Expanded(
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: _cardColor(c),
          borderRadius: BorderRadius.circular(20),
          border: _cardBorder(c),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17, color: c.textSecondary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '$label ${_bnTime(time)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        chip(Icons.wb_twilight_rounded, 'সূর্যোদয়', times.sunrise),
        const SizedBox(width: 10),
        chip(Icons.wb_twilight_outlined, 'সূর্যাস্ত', times.maghrib),
      ],
    );
  }

  IconData _iconFor(PrayerKind kind) => switch (kind) {
    PrayerKind.fajr => Icons.wb_twilight_rounded,
    PrayerKind.dhuhr => Icons.wb_sunny_rounded,
    PrayerKind.asr => Icons.light_mode_rounded,
    PrayerKind.maghrib => Icons.wb_twilight_outlined,
    PrayerKind.isha => Icons.nightlight_round,
    PrayerKind.sunrise => Icons.wb_twilight_rounded,
  };

  Widget _prayerList(BuildContext context, AppColors c, DateTime now) {
    final windows = PrayerDayService.windowsFor(now);
    final current = PrayerDayService.currentWindow(now);
    final log = DeenStore.dayLog(DeenStore.dayKey(now));
    final alarmOn = DeenStore.notifEnabled && DeenStore.alarmWaqt;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: _cardColor(c),
        borderRadius: BorderRadius.circular(16),
        border: _cardBorder(c),
      ),
      child: Column(
        children: [
          for (final w in windows)
            _prayerRow(
              context,
              c,
              now,
              w,
              current?.kind == w.kind,
              log,
              alarmOn,
            ),
        ],
      ),
    );
  }

  Widget _prayerRow(
    BuildContext context,
    AppColors c,
    DateTime now,
    WaqtWindow w,
    bool isCurrent,
    Map<String, SalahEntry> log,
    bool alarmOn,
  ) {
    final entry = log[w.kind.name] ?? const SalahEntry();
    final hasAlarm = alarmOn && DeenStore.waqtEnabled(w.kind.name);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: isCurrent
            ? _teal.withValues(alpha: c.notebook || c.isLight ? 0.13 : 0.22)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _markSheetFor(context, w, entry),
          child: SizedBox(
            height: 50,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
              child: Row(
                children: [
                  Icon(
                    _iconFor(w.kind),
                    size: 22,
                    color: isCurrent ? _teal : c.textSecondary,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _displayName(w, now),
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  if (_pending == w.kind.name) ...[
                    const SizedBox(width: 8),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: _teal,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (hasAlarm) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF5B43C),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    '${_bnTime(w.start)} – ${_bnTime(w.end)}',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w500,
                      color: isCurrent ? c.textPrimary : c.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    key: Key('salah-mark-${w.kind.name}'),
                    onTap: () => _markSheetFor(context, w, entry),
                    child: Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: entry.done ? _teal : Colors.transparent,
                        border: Border.all(
                          color: entry.done
                              ? _teal
                              : c.textSecondary.withValues(alpha: 0.55),
                          width: 1.6,
                        ),
                      ),
                      child: entry.done
                          ? const Icon(
                              Icons.check_rounded,
                              size: 17,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _markSheetFor(BuildContext context, WaqtWindow w, SalahEntry entry) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SalahMarkSheet(
        prayer: w.kind.name,
        timeLabel: _tfmt(w.start),
        entryDone: entry.done,
      ),
    );
  }

  String _shortForbidden(String name) => name
      .replaceAll(' (যোহরের আগে)', '')
      .replaceAll('সূর্যোদয়ের সময়', 'সূর্যোদয়');

  String _bnDuration(Duration d) {
    if (d.isNegative) d = Duration.zero;
    final h = d.inHours;
    final m = d.inMinutes % 60;
    if (h > 0)
      return '${_bnNum(h.toString())} ঘণ্টা ${_bnNum(m.toString())} মিনিট';
    return '${_bnNum(m.toString())} মিনিট';
  }

  /// নিষিদ্ধ/মাকরুহ + রমজানের context strip — অবস্থা অনুযায়ী বদলায়।
  /// চাপলে পুরো তালিকার sheet খোলে, তাই preview-তে না থাকলেও
  /// তথ্যগুলো হারায়নি, এক চাপেই সব দেখা যায়।
  Widget _contextStrip(BuildContext context, AppColors c, DateTime now) {
    final forbidden = [
      ...PrayerDayService.forbiddenFor(now),
      ...PrayerDayService.forbiddenFor(now.add(const Duration(days: 1))),
    ];
    final activeForbidden = forbidden.where((w) => w.contains(now)).firstOrNull;
    final nextForbidden = forbidden
        .where((w) => w.start.isAfter(now))
        .firstOrNull;
    final hijri = PrayerDayService.hijriOf(now);
    final ramadan = PrayerDayService.ramadanSchedule(now: now);
    final inRamadan = hijri.month == 9;
    final todayOnly = DateTime(now.year, now.month, now.day);
    final daysUntilRamadan = ramadan.first.date.difference(todayOnly).inDays;

    final String ramadanLine;
    if (inRamadan) {
      final today = ramadan.firstWhere(
        (d) => d.day == hijri.day,
        orElse: () => ramadan.first,
      );
      final String nextEvent;
      if (now.isBefore(today.sehriEnd)) {
        nextEvent =
            'সেহরি শেষ হতে বাকি ${_bnDuration(today.sehriEnd.difference(now))}';
      } else if (now.isBefore(today.iftar)) {
        nextEvent =
            'ইফতার হতে বাকি ${_bnDuration(today.iftar.difference(now))}';
      } else {
        final tomorrow = ramadan
            .where((d) => d.day == hijri.day + 1)
            .firstOrNull;
        nextEvent = tomorrow == null
            ? 'আজকের ইফতার হয়ে গেছে'
            : 'আগামীকাল সেহরি শেষ ${_bnTime(tomorrow.sehriEnd)}';
      }
      ramadanLine =
          '${_bnNum(hijri.day.toString())} রমজান · '
          'সেহরি শেষ ${_bnTime(today.sehriEnd)} · ইফতার ${_bnTime(today.iftar)}'
          ' · $nextEvent';
    } else {
      ramadanLine =
          'রমজান আসতে আনুমানিক ${_bnNum(daysUntilRamadan.toString())} দিন বাকি'
          ' (চাঁদ দেখায় ±১ দিন)';
    }

    final bool warning = activeForbidden != null;
    final String mainLine;
    final String subLine;
    if (warning) {
      mainLine =
          'এখন নিষিদ্ধ/মাকরুহ চলছে: ${_shortForbidden(activeForbidden.name)}';
      subLine =
          'শেষ হবে ${_bnTime(activeForbidden.end)} · '
          'বাকি ${_bnDuration(activeForbidden.end.difference(now))}';
    } else if (inRamadan) {
      mainLine = ramadanLine;
      subLine = nextForbidden == null
          ? 'নিষিদ্ধ/মাকরুহ সময়ের তালিকা দেখুন'
          : 'পরের নিষিদ্ধ/মাকরুহ: ${_shortForbidden(nextForbidden.name)} '
                '${_bnTime(nextForbidden.start)} – ${_bnTime(nextForbidden.end)}';
    } else {
      mainLine = nextForbidden == null
          ? 'নিষিদ্ধ/মাকরুহ সময়ের তালিকা'
          : 'পরের নিষিদ্ধ/মাকরুহ: ${_shortForbidden(nextForbidden.name)} '
                '${_bnTime(nextForbidden.start)} – ${_bnTime(nextForbidden.end)}';
      subLine = ramadanLine;
    }

    return Material(
      color: warning
          ? c.expense.withValues(alpha: c.notebook || c.isLight ? 0.12 : 0.2)
          : _cardColor(c),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const Key('salah-context-strip'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openMore(context, c),
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: warning
                  ? c.expense.withValues(alpha: 0.45)
                  : _cardBorder(c).top.color,
            ),
          ),
          child: Row(
            children: [
              Icon(
                warning
                    ? Icons.block_rounded
                    : inRamadan
                    ? Icons.nightlight_round
                    : Icons.schedule_rounded,
                size: 22,
                color: warning ? c.expense : _teal,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mainLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: warning ? c.expense : c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: c.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Fixed option সারি: scroll ছাড়াই সব চোখের সামনে ───────────────────
  Widget _optionsRow(BuildContext context, AppColors c, DateTime now) {
    final pending = DeenStore.todayPendingPostPrayer();
    final options = <(String, IconData, bool, VoidCallback)>[
      ('অ্যালার্ম', Icons.alarm_rounded, false, () => _openSettings(context)),
      (
        'ক্যালেন্ডার',
        Icons.calendar_month_rounded,
        false,
        () => _openCalendar(context, c),
      ),
      (
        'তাসবিহ',
        Icons.fingerprint_rounded,
        pending != null,
        () => Navigator.of(context).push(
          FadeRoute(
            pending != null
                ? TasbihScreen(
                    seriesWaqt: pending,
                    seriesWaqtName: _prayerNames[pending],
                  )
                : const TasbihScreen(),
          ),
        ),
      ),
      (
        'ইতিহাস',
        Icons.history_rounded,
        _tab == 1,
        () => setState(() => _tab = _tab == 1 ? 0 : 1),
      ),
      ('আরও', Icons.more_horiz_rounded, false, () => _openMore(context, c)),
      ('সেটিংস', Icons.settings_rounded, false, () => _openSettings(context)),
    ];
    return Container(
      key: const Key('salah-options'),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
      decoration: BoxDecoration(
        color: _cardColor(c),
        borderRadius: BorderRadius.circular(16),
        border: _cardBorder(c),
      ),
      child: Row(
        children: [
          for (final (label, icon, active, onTap) in options)
            Expanded(
              child: InkWell(
                key: Key('salah-option-$label'),
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _teal.withValues(
                              alpha: active
                                  ? 0.3
                                  : c.notebook || c.isLight
                                  ? 0.12
                                  : 0.2,
                            ),
                          ),
                          child: Icon(icon, size: 21, color: c.textPrimary),
                        ),
                        if (label == 'তাসবিহ' && pending != null)
                          Positioned(
                            right: -2,
                            top: -2,
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF5B43C),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// আরও: নিষিদ্ধ/মাকরুহ পুরো তালিকা, রমজানের তালিকা, অবস্থান হালনাগাদ।
  void _openMore(BuildContext context, AppColors c) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _SalahMoreSheet(),
    );
  }

  /// এই মাসের ক্যালেন্ডার: প্রতি দিনে কয় ওয়াক্ত চিহ্নিত, দিনে চাপলে
  /// সেই দিনের চিহ্ন বদলানো যায় (আসল salah_log)।
  void _openCalendar(BuildContext context, AppColors c) {
    final now = DateTime.now();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          decoration: BoxDecoration(
            color: c.surfaceColor,
            borderRadius: BorderRadius.circular(12),
          ),
          child: ValueListenableBuilder(
            valueListenable: Hive.box('salah_log').listenable(),
            builder: (context, Box box, _) {
              final first = DateTime(now.year, now.month, 1);
              final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
              final lead = first.weekday - 1; // সোমবার থেকে
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${_bnMonths[now.month - 1]} ${_bnNum(now.year.toString())}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (final d in const [
                        'সোম',
                        'মঙ্গল',
                        'বুধ',
                        'বৃহস্পতি',
                        'শুক্র',
                        'শনি',
                        'রবি',
                      ])
                        Expanded(
                          child: Text(
                            d,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  GridView.count(
                    crossAxisCount: 7,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    children: [
                      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
                      for (var day = 1; day <= daysInMonth; day++)
                        _calendarDay(context, c, now, day),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'দিনে চাপলে সেই দিনের নামাজের চিহ্ন দেখা ও বদলানো যাবে।',
                    style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _calendarDay(
    BuildContext context,
    AppColors c,
    DateTime now,
    int day,
  ) {
    final date = DateTime(now.year, now.month, day);
    final log = DeenStore.dayLog(DeenStore.dayKey(date));
    final done = DeenStore.prayers.where((p) => log[p]?.done ?? false).length;
    final isToday = day == now.day;
    final future = date.isAfter(DateTime(now.year, now.month, now.day));
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: future ? null : () => _calendarDaySheet(context, c, date),
      child: Container(
        decoration: BoxDecoration(
          color: done == 5
              ? _teal.withValues(alpha: 0.25)
              : done > 0
              ? _teal.withValues(alpha: 0.12)
              : c.textSecondary.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isToday ? _teal : Colors.transparent,
            width: isToday ? 1.6 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              _bnNum(day.toString()),
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                color: future
                    ? c.textSecondary.withValues(alpha: 0.5)
                    : c.textPrimary,
              ),
            ),
            if (!future)
              Text(
                '${_bnNum(done.toString())}/৫',
                style: TextStyle(fontSize: 9.5, color: c.textSecondary),
              ),
          ],
        ),
      ),
    );
  }

  void _calendarDaySheet(BuildContext context, AppColors c, DateTime date) {
    final key = DeenStore.dayKey(date);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          decoration: BoxDecoration(
            color: c.surfaceColor,
            borderRadius: BorderRadius.circular(12),
          ),
          child: ValueListenableBuilder(
            valueListenable: Hive.box('salah_log').listenable(),
            builder: (context, Box box, _) {
              final log = DeenStore.dayLog(key);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${_bnNum(date.day.toString())} ${_bnMonths[date.month - 1]}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final p in DeenStore.prayers)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Text(
                        _prayerIcons[p]!,
                        style: const TextStyle(fontSize: 17),
                      ),
                      title: Text(
                        _prayerNames[p]!,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                      trailing: Text(
                        log[p]?.mode?.label ?? 'চিহ্ন নেই',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: c.textSecondary,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (_) => SalahMarkSheet(
                            prayer: p,
                            timeLabel:
                                '${_bnNum(date.day.toString())} ${_bnMonths[date.month - 1]}',
                            entryDone: log[p]?.done ?? false,
                            dateKey: key,
                            isHistoryEdit: true,
                          ),
                        );
                      },
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  // ─── History ──────────────────────────────────────────────────────────
  Widget _historyView(BuildContext context, AppColors c, DateTime now) {
    final days = DeenStore.lastNDays(7, now);
    const bnDays = ['সোম', 'মঙ্গল', 'বুধ', 'বৃহস্পতি', 'শুক্র', 'শনি', 'রবি'];
    var doneCount = 0;
    var total = 0;
    final streak = DeenStore.salahStreak(now);
    for (final d in days) {
      for (final p in DeenStore.prayers) {
        total++;
        if (d.log[p]?.done ?? false) doneCount++;
      }
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        SalahGradientCard(
          style: salahHistoryStyle,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SalahIconBadge(style: salahHistoryStyle, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'গত ৭ দিন',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'নিজের হিসাব — কোনো বিচার নয়, শুধু দেখা',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.82),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${_bnNum(doneCount.toString())} / ${_bnNum(total.toString())}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: salahHistoryStyle.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _historyChip(
                    '🔥 টানা ${_bnNum(streak.toString())} দিন',
                    salahHistoryStyle.accent,
                  ),
                  _historyChip(
                    'সপ্তাহে ${_bnNum(total == 0 ? '0' : ((doneCount * 100) / total).round().toString())}%',
                    const Color(0xFFA7F3D0),
                  ),
                  _historyChip('যেকোনো ঘরে চাপ দিলে বদলানো যাবে', Colors.white),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const SizedBox(width: 40),
                  for (final d in days)
                    Expanded(
                      child: Text(
                        bnDays[d.date.weekday - 1],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.75),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (final p in DeenStore.prayers)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 40,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _prayerIcons[p]!,
                              style: const TextStyle(fontSize: 15),
                            ),
                          ],
                        ),
                      ),
                      for (final d in days)
                        Expanded(
                          child: Center(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _editHistoryMark(context, p, d),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: _dot(p, d.log[p]),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  for (final mode in SalahMode.values)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _modeColor(mode),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          mode.label,
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  static Color _modeColor(SalahMode mode) => switch (mode) {
    SalahMode.jamaat => const Color(0xFF6BCB77),
    SalahMode.alone => const Color(0xFF7DD3FC),
    SalahMode.qada => const Color(0xFFFBBF24),
  };

  Widget _dot(String prayer, SalahEntry? entry) {
    final done = entry?.mode;
    final color = done != null
        ? _modeColor(done)
        : salahWaqtStyle(prayer).accent.withValues(alpha: 0.35);
    return Container(
      width: 23,
      height: 23,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done != null
            ? color.withValues(alpha: 0.28)
            : Colors.white.withValues(alpha: 0.05),
        border: Border.all(color: color, width: 1.6),
      ),
      alignment: Alignment.center,
      child: done != null
          ? Icon(Icons.check_rounded, size: 14, color: color)
          : null,
    );
  }

  Widget _historyChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }

  /// ইতিহাসের যেকোনো দিনের চিহ্ন বদলানো — ভুল করে বাদ পড়লে পরে ঠিক করা।
  void _editHistoryMark(
    BuildContext context,
    String prayer,
    ({String key, DateTime date, Map<String, SalahEntry> log}) day,
  ) {
    final entry = day.log[prayer];
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SalahMarkSheet(
        prayer: prayer,
        timeLabel:
            '${_bnNum(day.date.day.toString())} ${_bnMonths[day.date.month - 1]}',
        entryDone: entry?.done ?? false,
        dateKey: day.key,
        isHistoryEdit: true,
      ),
    );
  }

  // ─── Settings ─────────────────────────────────────────────────────────
  void _openSettings(BuildContext context) {
    Navigator.of(context).push(FadeRoute(const SalahSettingsPage()));
  }

  // ─── Format helpers ───────────────────────────────────────────────────
  static String _tfmt(DateTime t) {
    final p = t.hour < 12 ? 'AM' : 'PM';
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '${_bnNum(h.toString())}:${_bnNum(t.minute.toString().padLeft(2, '0'))} $p';
  }

  static String _bnNum(String s) {
    const bn = '০১২৩৪৫৬৭৮৯';
    return s.split('').map((c) {
      final i = c.codeUnitAt(0);
      return i >= 0x30 && i <= 0x39 ? bn[i - 0x30] : c;
    }).join();
  }

  static const _bnMonths = [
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
}

// ─── Mark sheet content ─────────────────────────────────────────────────
/// ওয়াক্ত চিহ্ন দেওয়ার sheet — custom gradient কার্ড ধাঁচে।
/// Mode বেছে নিলেই চিহ্ন দিয়ে সরাসরি তাসবিহ series-এ যায়;
/// আলাদা বোতামে শুধু তাসবিহও খোলা যায়।
class SalahMarkSheet extends StatelessWidget {
  final String prayer;
  final String timeLabel;
  final bool entryDone;

  /// কোন দিনের চিহ্ন — না দিলে আজ। ইতিহাস edit-এ আগের দিনের key আসে।
  final String? dateKey;

  /// ইতিহাস থেকে বদলানো হচ্ছে কিনা — হলে তাসবিহ series-এ যাবে না,
  /// শুধু চিহ্ন বদলে ফিরে আসবে।
  final bool isHistoryEdit;

  const SalahMarkSheet({
    super.key,
    required this.prayer,
    required this.timeLabel,
    this.entryDone = false,
    this.dateKey,
    this.isHistoryEdit = false,
  });

  String get _key => dateKey ?? DeenStore.dayKey(DateTime.now());

  static const _modeStyles = <SalahMode, (SalahCardStyle, IconData, String)>{
    SalahMode.jamaat: (
      SalahCardStyle(
        [Color(0xFF0D3B2E), Color(0xFF1A6B4A)],
        Color(0xFFA7F3D0),
        '🕌',
      ),
      Icons.groups_rounded,
      'জামাতের সঙ্গে আদায় করেছি',
    ),
    SalahMode.alone: (
      SalahCardStyle(
        [Color(0xFF123A5E), Color(0xFF1D5E86)],
        Color(0xFFBAE6FD),
        '🤲',
      ),
      Icons.person_rounded,
      'একা আদায় করেছি',
    ),
    SalahMode.qada: (
      SalahCardStyle(
        [Color(0xFF5E3A0D), Color(0xFF92600E)],
        Color(0xFFFDE68A),
        '🕰️',
      ),
      Icons.history_rounded,
      'কাজা আদায় করেছি',
    ),
  };

  void _openSeries(BuildContext context) {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(
      FadeRoute(
        TasbihScreen(seriesWaqt: prayer, seriesWaqtName: _prayerNames[prayer]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final style = salahWaqtStyle(prayer);
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SalahGradientCard(
              style: style,
              height: 84,
              child: Row(
                children: [
                  SalahIconBadge(style: style, size: 52),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_prayerNames[prayer]} · $timeLabel',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          isHistoryEdit
                              ? 'চিহ্ন বদলান — জামাত / একা / কাজা / বাদ'
                              : 'কীভাবে আদায় করেছেন?',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            for (final mode in SalahMode.values) ...[
              SalahGradientCard(
                style: _modeStyles[mode]!.$1,
                height: 66,
                onTap: () {
                  DeenStore.setSalah(_key, prayer, mode);
                  if (isHistoryEdit) {
                    Navigator.of(context).pop();
                  } else {
                    _openSeries(context);
                  }
                },
                child: Row(
                  children: [
                    SalahIconBadge(
                      style: _modeStyles[mode]!.$1,
                      size: 42,
                      icon: _modeStyles[mode]!.$2,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'আদায় করেছি — ${mode.label}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 16,
                      color: _modeStyles[mode]!.$1.accent,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (!isHistoryEdit)
              SalahGradientCard(
                style: salahTasbihStyle,
                height: 88,
                onTap: () => _openSeries(context),
                child: Row(
                  children: [
                    const SalahIconBadge(style: salahTasbihStyle, size: 46),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'নামাজ-পরবর্তী তাসবিহ',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            'সুবহানাল্লাহ ৩৩ · আলহামদুলিল্লাহ ৩৩ · আল্লাহু আকবার ৩৪ · আস্তাগফিরুল্লাহ ৩৩',
                            style: TextStyle(
                              fontSize: 10.5,
                              height: 1.35,
                              color: salahTasbihStyle.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.touch_app_rounded,
                      size: 20,
                      color: Color(0xFFFFD782),
                    ),
                  ],
                ),
              ),
            if (entryDone || isHistoryEdit)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    DeenStore.clearSalah(_key, prayer);
                    Navigator.of(context).pop();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: c.mediumPriority,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.undo_rounded, size: 16),
                  label: Text(
                    isHistoryEdit
                        ? 'বাদ পড়েছে — চিহ্ন মুছুন'
                        : 'এখনো করিনি — চিহ্ন মুছুন',
                  ),
                ),
              ),
            const SizedBox(height: 2),
            Text(
              'কোনো assumption নেই — চিহ্ন না দিলে কিছুই বদলায় না।',
              style: TextStyle(
                fontSize: 10.5,
                color: c.textSecondary.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// আরও sheet: নিষিদ্ধ/মাকরুহ সময়ের পুরো তালিকা, রমজানের সেহরি/ইফতার
/// তালিকা আর অবস্থান হালনাগাদ — আগের PrayerDayCard-এর সব তথ্য এখানে।
class _SalahMoreSheet extends StatefulWidget {
  const _SalahMoreSheet();

  @override
  State<_SalahMoreSheet> createState() => _SalahMoreSheetState();
}

class _SalahMoreSheetState extends State<_SalahMoreSheet> {
  bool _locating = false;
  String? _locationNote;

  String _bn(String s) => _SalahScreenState._bnNum(s);

  String _time(DateTime t) {
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return _bn('$hour:${t.minute.toString().padLeft(2, '0')}');
  }

  Future<void> _useDeviceLocation() async {
    setState(() {
      _locating = true;
      _locationNote = null;
    });
    final status = await Permission.locationWhenInUse.request();
    final location = status.isGranted
        ? await PrayerDayService.deviceLocation()
        : null;
    if (!mounted) return;
    if (location == null) {
      setState(() {
        _locating = false;
        _locationNote =
            'অবস্থান পাওয়া যায়নি। ফোনের Location চালু করে আবার চেষ্টা করো।';
      });
      return;
    }
    final place = await PrayerDayService.placeName(location.lat, location.lng);
    if (!mounted) return;
    DeenStore.savePlaceName(place);
    DeenStore.saveSettings(
      method: DeenStore.methodKey,
      asr: DeenStore.asrKey,
      highLat: DeenStore.highLatKey,
      lat: location.lat,
      lng: location.lng,
      tzMinutes: DateTime.now().timeZoneOffset.inMinutes.toDouble(),
      offsets: DeenStore.offsets,
    );
    await DeenNotifications.rescheduleAll();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _locationNote = 'অবস্থান হালনাগাদ হয়েছে';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final now = DateTime.now();
    final forbidden = PrayerDayService.forbiddenFor(now);
    final hijri = PrayerDayService.hijriOf(now);
    final ramadan = PrayerDayService.ramadanSchedule(now: now);
    final inRamadan = hijri.month == 9;
    final times = PrayerDayService.timesFor(now);
    Widget sectionTitle(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: c.textPrimary,
        ),
      ),
    );
    return SafeArea(
      child: Container(
        key: const Key('salah-more-sheet'),
        margin: const EdgeInsets.all(12),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'নিষিদ্ধ/মাকরুহ ও রমজান',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'আমার অবস্থান হালনাগাদ',
                    visualDensity: VisualDensity.compact,
                    onPressed: _locating ? null : _useDeviceLocation,
                    icon: _locating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.my_location_rounded,
                            size: 19,
                            color: c.glow,
                          ),
                  ),
                ],
              ),
              Text(
                '${DeenStore.placeName ?? 'অবস্থান সেট করা নেই'} · '
                'সূর্যোদয় ${_time(times.sunrise)} · '
                'সূর্যাস্ত ${_time(times.maghrib)}',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
              if (_locationNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _locationNote!,
                    style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                  ),
                ),
              sectionTitle('নিষিদ্ধ/মাকরুহ সময় (আজ)'),
              for (final w in forbidden)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.block_rounded,
                        size: 15,
                        color: w.contains(now) ? c.expense : c.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          w.contains(now) ? '${w.name} — এখন চলছে' : w.name,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: w.contains(now)
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: w.contains(now) ? c.expense : c.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '${_time(w.start)} – ${_time(w.end)}',
                        style: TextStyle(
                          fontSize: 13,
                          color: c.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              sectionTitle(
                inRamadan
                    ? 'রমজান চলছে — সেহরি ও ইফতার'
                    : 'রমজানের তালিকা (সেহরি ও ইফতার)',
              ),
              Text(
                '${_bn('${ramadan.first.date.day}/${ramadan.first.date.month}/${ramadan.first.date.year}')}'
                ' থেকে '
                '${_bn('${ramadan.last.date.day}/${ramadan.last.date.month}/${ramadan.last.date.year}')}'
                ' · চাঁদ দেখার ওপর নির্ভর করে তারিখ এক দিন এদিক-ওদিক হতে পারে।',
                style: TextStyle(fontSize: 11.5, color: c.textSecondary),
              ),
              const SizedBox(height: 8),
              for (final day in ramadan)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: inRamadan && day.day == hijri.day
                        ? _SalahScreenState._teal.withValues(alpha: 0.14)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 76,
                        child: Text(
                          '${_bn(day.day.toString())} রমজান',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: inRamadan && day.day == hijri.day
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          _bn(
                            '${day.date.day}/${day.date.month}/${day.date.year}',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      Text(
                        'সেহরি ${_time(day.sehriEnd)} · '
                        'ইফতার ${_time(day.iftar)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: c.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                'সময় আনুমানিক — জামাতের নির্ভুল সময় আপনার মসজিদের '
                'রুটিন অনুযায়ী মিলিয়ে নিন।',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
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

/// Minimal খোলা arc progressbar: পাতলা gradient (teal→সবুজ→হলুদ),
/// গোল মাথা, অগ্রগতির মাথায় সূর্যের হলুদ বিন্দু। নিচের দিক খোলা।
class _ArcPainter extends CustomPainter {
  final double progress;
  final Color track;

  const _ArcPainter({required this.progress, required this.track});

  static const _gradient = [
    Color(0xFF14B8A6),
    Color(0xFF22C55E),
    Color(0xFFFACC15),
  ];

  // উপরের দিক থেকে ঘড়ির কাঁটার দিকে মাপা কোণ: -১১০° থেকে +১১০°।
  static const _startDeg = -110.0;
  static const _sweepDeg = 220.0;

  Color _colorAt(double t) {
    if (t < 0.5) return Color.lerp(_gradient[0], _gradient[1], t * 2)!;
    return Color.lerp(_gradient[1], _gradient[2], (t - 0.5) * 2)!;
  }

  Offset _point(Offset center, double radius, double t) {
    final a = (_startDeg + _sweepDeg * t) * math.pi / 180;
    return center + Offset(math.sin(a) * radius, -math.cos(a) * radius);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.038;
    // Arc disc-এর ধার ঘেঁষে: disc ব্যাস size-এর ০.৮৪, তাই ব্যাসার্ধ
    // ০.৪২×size; stroke-এর অর্ধেক ভেতরে রাখলে পুরো arc বাক্সের ভেতরে।
    final radius = size.width * 0.42 - stroke / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);
    // Canvas কোণ: উপর = -৯০°, arc শুরু -১১০° (উপর থেকে) মানে -২০০°।
    const startAngle = (-90 + _startDeg) * math.pi / 180;
    const sweepAngle = _sweepDeg * math.pi / 180;
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawArc(rect, startAngle, sweepAngle, false, trackPaint);
    final p = progress.clamp(0.0, 1.0);
    if (p > 0) {
      final valuePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          colors: _gradient,
          stops: const [0, 110 / 360, 220 / 360],
          transform: GradientRotation(startAngle),
        ).createShader(rect);
      canvas.drawArc(rect, startAngle, sweepAngle * p, false, valuePaint);
    }
    // সূর্যের বিন্দু অগ্রগতির মাথায়, হালকা glowসহ।
    final sun = _point(center, radius, p);
    final sunColor = _colorAt(p);
    canvas.drawCircle(
      sun,
      stroke * 1.5,
      Paint()..color = const Color(0xFFFACC15).withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      sun,
      stroke * 0.95,
      Paint()..color = sunColor.withValues(alpha: 0.35),
    );
    canvas.drawCircle(sun, stroke * 0.78, Paint()..color = Colors.white);
    canvas.drawCircle(
      sun,
      stroke * 0.6,
      Paint()..color = const Color(0xFFFACC15),
    );
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.progress != progress || old.track != track;
}

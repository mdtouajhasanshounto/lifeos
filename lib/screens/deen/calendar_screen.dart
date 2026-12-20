import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/special_days.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/entrance_item.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/moon_background.dart';
import 'package:lifeos/widgets/quran_cards.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 📅 ক্যালেন্ডার — হিজরি / বাংলা / ইংরেজি এক পেজে, গুরুত্বপূর্ণ
/// দিন চিহ্নিত; তারিখে চাপ → দিনের তালিকা → বিস্তারিত।
class CalendarScreen extends StatefulWidget {
  /// Test/preview-র জন্য নির্দিষ্ট তারিখ (save হয় না)।
  final DateTime? debugToday;
  final CalendarMode? debugMode;

  const CalendarScreen({super.key, this.debugToday, this.debugMode});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late CalendarMode _mode;
  late int _year;
  late int _month;
  late DateTime _selected;

  DateTime get _today {
    final t = widget.debugToday ?? DateTime.now();
    return DateTime(t.year, t.month, t.day);
  }

  @override
  void initState() {
    super.initState();
    _mode = widget.debugMode ?? CalendarMode.hijri;
    _selected = _today;
    final cur = SpecialDays.currentMonth(_mode, _today);
    _year = cur.year;
    _month = cur.month;
  }

  void _setMode(CalendarMode mode) {
    final cur = SpecialDays.currentMonth(mode, _selected);
    setState(() {
      _mode = mode;
      _year = cur.year;
      _month = cur.month;
    });
  }

  void _shiftMonth(int delta) {
    var y = _year;
    var m = _month + delta;
    if (m < 1) {
      m = 12;
      y--;
    } else if (m > 12) {
      m = 1;
      y++;
    }
    setState(() {
      _year = y;
      _month = m;
    });
  }

  void _goToday() {
    final cur = SpecialDays.currentMonth(_mode, _today);
    setState(() {
      _selected = _today;
      _year = cur.year;
      _month = cur.month;
    });
  }

  Color _importanceColor(AppColors c, int importance) =>
      importance >= 3 ? c.mediumPriority : importance == 2 ? c.glow : c.lowPriority;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final dates = SpecialDays.monthDates(_mode, _year, _month);
    // সপ্তাহ রবিবার থেকে: weekday Mon=1..Sun=7 → offset Sun=0।
    final offset = dates.first.weekday % 7;
    final cells = <DateTime?>[
      for (var i = 0; i < offset; i++) null,
      ...dates,
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final monthEvents = SpecialDays.occurrences(
      from: dates.first,
      days: dates.length,
    );
    final byDate = <String, List<SpecialDayOccurrence>>{};
    for (final e in monthEvents) {
      byDate.putIfAbsent('${e.date.year}-${e.date.month}-${e.date.day}', () => []).add(e);
    }
    final selectedEvents = SpecialDays.onDate(_selected);
    final upcoming = SpecialDays.upcoming(now: _today, count: 8);

    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
                    ),
                    Expanded(
                      child: Text(
                        '📅 ক্যালেন্ডার ও বিশেষ দিন',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // ─── mode বদল ───
                Row(
                  children: [
                    for (final (mode, label) in [
                      (CalendarMode.hijri, 'হিজরি'),
                      (CalendarMode.bangla, 'বাংলা'),
                      (CalendarMode.gregorian, 'ইংরেজি'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: _chip(c, label, _mode == mode, () => _setMode(mode)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                // ─── মাস ───
                GlassCard(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _shiftMonth(-1),
                            icon: Icon(Icons.chevron_left_rounded, color: c.textSecondary),
                          ),
                          Expanded(
                            child: Text(
                              SpecialDays.monthTitle(_mode, _year, _month),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _shiftMonth(1),
                            icon: Icon(Icons.chevron_right_rounded, color: c.textSecondary),
                          ),
                          TextButton(
                            onPressed: _goToday,
                            style: TextButton.styleFrom(
                              foregroundColor: c.glow,
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text('আজ', style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          for (final w in ['রবি', 'সোম', 'মঙ্গল', 'বুধ', 'বৃহঃ', 'শুক্র', 'শনি'])
                            Expanded(
                              child: Text(
                                w,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: w == 'শুক্র' ? c.glow : c.textSecondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (var row = 0; row < cells.length ~/ 7; row++)
                        Row(
                          children: [
                            for (var col = 0; col < 7; col++)
                              Expanded(
                                child: _cell(
                                  c,
                                  cells[row * 7 + col],
                                  byDate,
                                ),
                              ),
                          ],
                        ),
                      const SizedBox(height: 8),
                      Text(
                        'বড় সংখ্যা ${_mode == CalendarMode.hijri ? 'হিজরি' : _mode == CalendarMode.bangla ? 'বাংলা' : 'ইংরেজি'} তারিখ, নিচে ছোট করে অন্য দুটো। '
                        '★ বিশেষ দিন — সোনালি সবচেয়ে গুরুত্বপূর্ণ। হিজরি তারিখ হিসাবি, চাঁদ দেখার ওপর একদিন এদিক-ওদিক হতে পারে।',
                        style: TextStyle(fontSize: 10.5, height: 1.45, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                // ─── বেছে নেওয়া তারিখের দিন ───
                Text(
                  SpecialDays.tripleLabel(_selected),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                if (selectedEvents.isEmpty)
                  GlassCard(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'এই দিনে বিশেষ কোনো দিন নেই।',
                      style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                    ),
                  )
                else
                  for (final e in selectedEvents) _eventCard(c, e, showCountdown: false),
                const SizedBox(height: 16),
                // ─── আসন্ন বিশেষ দিন ───
                Text(
                  'আসন্ন বিশেষ দিন',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                for (final e in upcoming) _eventCard(c, e, showCountdown: true),
                const SizedBox(height: 8),
                // ─── notification সেটিংস ───
                ValueListenableBuilder(
                  valueListenable: Hive.box('deen_meta').listenable(),
                  builder: (context, _, _) => GlassCard(
                    padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'বিশেষ দিনের মনে করানো',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.textPrimary,
                                ),
                              ),
                              Text(
                                'আগের দিন সন্ধ্যা ও দিনের সকাল; সবচেয়ে গুরুত্বপূর্ণ দিনে full-screen, বাকিগুলো ছোট। রোজার দিনে আগের রাতে সেহরির মনে করানো।',
                                style: TextStyle(fontSize: 11, height: 1.4, color: c.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: SpecialDays.notifEnabled,
                          activeThumbColor: c.glow,
                          onChanged: (v) async {
                            await SpecialDays.setNotifEnabled(v);
                            await DeenNotifications.scheduleSpecialDays();
                          },
                        ),
                      ],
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

  Widget _chip(AppColors c, String label, bool active, VoidCallback onTap) {
    return Material(
      color: active ? c.glow : c.cardColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: active ? Colors.white : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _cell(
    AppColors c,
    DateTime? date,
    Map<String, List<SpecialDayOccurrence>> byDate,
  ) {
    if (date == null) return const SizedBox(height: 52);
    final h = PrayerDayService.hijriOf(date);
    final b = SpecialDays.banglaOf(date);
    final (big, small) = switch (_mode) {
      CalendarMode.hijri => (h.day, '${SpecialDays.bn(b.day)}·${SpecialDays.bn(date.day)}'),
      CalendarMode.bangla => (b.day, '${SpecialDays.bn(h.day)}·${SpecialDays.bn(date.day)}'),
      CalendarMode.gregorian => (date.day, '${SpecialDays.bn(h.day)}·${SpecialDays.bn(b.day)}'),
    };
    final events = byDate['${date.year}-${date.month}-${date.day}'] ?? const [];
    final topImportance = events.isEmpty
        ? 0
        : events.map((e) => e.day.importance).reduce((a, b) => a > b ? a : b);
    final isToday = date == _today;
    final isSelected = date == _selected;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color: isSelected
            ? c.glow
            : topImportance > 0
            ? _importanceColor(c, topImportance).withValues(alpha: 0.14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _selected = date),
          child: Container(
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: isToday && !isSelected
                  ? Border.all(color: c.glow, width: 1.4)
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          SpecialDays.bn(big),
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: isSelected ? Colors.white : c.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    if (topImportance > 0)
                      Text(
                        '★',
                        style: TextStyle(
                          fontSize: 9,
                          color: isSelected
                              ? Colors.white
                              : _importanceColor(c, topImportance),
                        ),
                      ),
                  ],
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    small,
                    style: TextStyle(
                      fontSize: 8.5,
                      color: isSelected
                          ? Colors.white.withValues(alpha: 0.85)
                          : c.textSecondary,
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

  Widget _eventCard(AppColors c, SpecialDayOccurrence e, {required bool showCountdown}) {
    final color = _importanceColor(c, e.day.importance);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
        padding: const EdgeInsets.all(12),
        accent: color,
        onTap: () => Navigator.of(context).push(
          FadeRoute(SpecialDayDetailScreen(occurrence: e)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Center(child: Text(e.day.emoji, style: const TextStyle(fontSize: 20))),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.day.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    SpecialDays.tripleLabel(e.date),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (showCountdown)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  SpecialDays.countdownLabel(e, now: _today),
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: color),
                ),
              ),
            Icon(Icons.chevron_right_rounded, size: 18, color: c.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// বিশেষ দিনের বিস্তারিত: কেন গুরুত্বপূর্ণ, ইতিহাস, আমল checklist,
/// দুআ, সূত্র, শুভেচ্ছা কার্ড share।
class SpecialDayDetailScreen extends StatefulWidget {
  final SpecialDayOccurrence occurrence;
  const SpecialDayDetailScreen({super.key, required this.occurrence});

  @override
  State<SpecialDayDetailScreen> createState() => _SpecialDayDetailScreenState();
}

class _SpecialDayDetailScreenState extends State<SpecialDayDetailScreen> {
  final _cardKey = GlobalKey();

  Future<void> _shareCard() async {
    final bytes = await capturePng(_cardKey);
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/special_day_${widget.occurrence.day.id}.png');
    await file.writeAsBytes(bytes);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: '${widget.occurrence.day.title} — ${SpecialDays.tripleLabel(widget.occurrence.date)}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final e = widget.occurrence;
    final d = e.day;
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: _shareCard,
                      icon: Icon(Icons.share_rounded, color: c.glow),
                      tooltip: 'শুভেচ্ছা কার্ড share',
                    ),
                  ],
                ),
                // শুভেচ্ছা কার্ড (share-এর ছবি এখান থেকেই)
                RepaintBoundary(
                  key: _cardKey,
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: d.category == DayCategory.islamic
                            ? const [Color(0xFF0B3D2E), Color(0xFF14532D)]
                            : const [Color(0xFF7C2D12), Color(0xFF9A3412)],
                      ),
                      border: Border.all(color: const Color(0xFFD4AF37), width: 1.4),
                    ),
                    child: Column(
                      children: [
                        Text(d.emoji, style: const TextStyle(fontSize: 40)),
                        const SizedBox(height: 8),
                        Text(
                          d.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          SpecialDays.tripleLabel(e.date),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                        if (d.duaMeaning != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            d.duaMeaning!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.5,
                              color: Color(0xFFFDE68A),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Text(
                          '— LifeOS',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Colors.white.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (d.moonDependent)
                  GlassCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Icon(Icons.nightlight_round, size: 18, color: c.mediumPriority),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'তারিখটি হিসাবি ক্যালেন্ডার অনুযায়ী — চাঁদ দেখার ওপর নির্ভর করে একদিন এদিক-ওদিক হতে পারে।',
                            style: TextStyle(fontSize: 11.5, height: 1.45, color: c.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (d.moonDependent) const SizedBox(height: 10),
                _section(c, 'কেন গুরুত্বপূর্ণ', d.why),
                _section(c, 'ইতিহাস', d.history),
                const SizedBox(height: 4),
                Text(
                  'আজকের আমল / করণীয়',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                ValueListenableBuilder(
                  valueListenable: Hive.box('deen_meta').listenable(),
                  builder: (context, _, _) {
                    final ticks = SpecialDays.ticksFor(e);
                    return Column(
                      children: [
                        for (var i = 0; i < d.amal.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: GlassCard(
                              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                              onTap: () => SpecialDays.toggleTick(e, i),
                              child: Row(
                                children: [
                                  Icon(
                                    ticks.contains(i)
                                        ? Icons.check_circle_rounded
                                        : Icons.radio_button_unchecked_rounded,
                                    size: 21,
                                    color: ticks.contains(i) ? c.lowPriority : c.textSecondary,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      d.amal[i],
                                      style: TextStyle(
                                        fontSize: 13,
                                        height: 1.4,
                                        color: ticks.contains(i)
                                            ? c.textSecondary
                                            : c.textPrimary,
                                        decoration: ticks.contains(i)
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                if (d.duaArabic != null || d.duaMeaning != null) ...[
                  const SizedBox(height: 6),
                  GlassCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '🤲 দুআ',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        if (d.duaArabic != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            d.duaArabic!,
                            textAlign: TextAlign.center,
                            textDirection: TextDirection.rtl,
                            style: TextStyle(
                              fontSize: 21,
                              height: 1.8,
                              color: c.textPrimary,
                            ),
                          ),
                        ],
                        if (d.duaMeaning != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            d.duaMeaning!,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.55,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'সূত্র: ${d.source}',
                  style: TextStyle(fontSize: 11, height: 1.45, color: c.textSecondary),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: c.glow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _shareCard,
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text(
                      'শুভেচ্ছা কার্ড share করুন',
                      style: TextStyle(fontWeight: FontWeight.w700),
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

  Widget _section(AppColors c, String title, String body) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
                color: c.glow,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              style: TextStyle(fontSize: 13, height: 1.6, color: c.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

/// মূল/দ্বীন পর্দার ছোট কার্ড: পরের বিশেষ দিন + countdown।
class UpcomingSpecialDayCard extends StatelessWidget {
  const UpcomingSpecialDayCard({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    // মূল পর্দায় মাসিক আইয়ামে বীজের বদলে বড় দিনটা আগে দেখাই।
    final all = SpecialDays.upcoming(count: 12);
    if (all.isEmpty) return const SizedBox.shrink();
    final e = all.firstWhere(
      (o) => o.day.importance >= 2,
      orElse: () => all.first,
    );
    return GlassCard(
      padding: const EdgeInsets.all(12),
      onTap: () => Navigator.of(context).push(FadeRoute(const CalendarScreen())),
      child: Row(
        children: [
          Text(e.day.emoji, style: const TextStyle(fontSize: 22)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.day.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  '${SpecialDays.countdownLabel(e)} · ${SpecialDays.bn(e.date.day)} ${SpecialDays.gregMonths[e.date.month - 1]}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: c.textSecondary),
                ),
              ],
            ),
          ),
          Icon(Icons.calendar_month_rounded, size: 19, color: c.glow),
        ],
      ),
    );
  }
}

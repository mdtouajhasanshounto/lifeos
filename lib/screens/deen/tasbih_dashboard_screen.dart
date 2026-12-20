import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/tasbih_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/dot_matrix.dart';
import '../../widgets/glass_card.dart';

/// Tasbih dashboard: day / week / month / year detail, streaks,
/// calendar density and dhikr distribution.
class TasbihDashboardScreen extends StatefulWidget {
  const TasbihDashboardScreen({super.key});

  @override
  State<TasbihDashboardScreen> createState() => _TasbihDashboardScreenState();
}

class _TasbihDashboardScreenState extends State<TasbihDashboardScreen> {
  int _period = 1; // 0 today, 1 week, 2 month, 3 year

  static const _labels = ['আজ', 'সপ্তাহ', 'মাস', 'বছর'];

  (DateTime, DateTime) get _range {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (_period) {
      0 => (today, today),
      1 => (today.subtract(Duration(days: today.weekday - 1)), today),
      2 => (DateTime(now.year, now.month, 1), today),
      _ => (DateTime(now.year, 1, 1), today),
    };
  }

  String _bn(int v) {
    const digits = '০১২৩৪৫৬৭৮৯';
    return v.toString().split('').map((c) {
      final i = c.codeUnitAt(0);
      return i >= 0x30 && i <= 0x39 ? digits[i - 0x30] : c;
    }).join();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final (from, to) = _range;
    final total = TasbihStore.totalBetween(from, to);
    final daily = TasbihStore.dailyTotals(from, to);
    final byName = TasbihStore.byName(from, to);
    final streaks = TasbihStore.streaks();
    final days = to.difference(from).inDays + 1;
    final average = days == 0 ? 0 : (total / days).round();
    final peak = daily.values.isEmpty
        ? 0
        : daily.values.reduce((a, b) => a > b ? a : b);
    final sortedNames = byName.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // কালো বিন্দু pack-এ খোলা বিন্দু layout; অন্য pack হুবহু আগের।
    if (c.dot) {
      return _dotDashboard(
        c,
        from: from,
        to: to,
        total: total,
        average: average,
        peak: peak,
        daily: daily,
        sortedNames: sortedNames,
        streaks: streaks,
      );
    }

    return AppBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
                ),
                Text(
                  '📊 তাসবিহ ড্যাশবোর্ড',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'শেয়ার',
                  icon: Icon(Icons.share_rounded, color: c.textSecondary),
                  onPressed: () => _share(total, streaks.current),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (var i = 0; i < _labels.length; i++)
                  ChoiceChip(
                    label: Text(_labels[i]),
                    selected: _period == i,
                    onSelected: (_) => setState(() => _period = i),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _stat(c, 'মোট জিকির', _bn(total)),
                const SizedBox(width: 10),
                _stat(c, 'দৈনিক গড়', _bn(average)),
                const SizedBox(width: 10),
                _stat(c, 'সর্বোচ্চ দিন', _bn(peak)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _stat(c, 'বর্তমান ধারা', '${_bn(streaks.current)} দিন'),
                const SizedBox(width: 10),
                _stat(c, 'সেরা ধারা', '${_bn(streaks.best)} দিন'),
                const SizedBox(width: 10),
                _stat(c, 'সক্রিয় দিন', _bn(streaks.activeDays)),
              ],
            ),
            const SizedBox(height: 16),
            _sectionTitle(c, 'দিনভিত্তিক'),
            const SizedBox(height: 8),
            if (daily.isEmpty)
              Text(
                'এই সময়ে এখনো কোনো জিকির লিপিবদ্ধ হয়নি।',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              )
            else
              _calendar(c, from, to, daily, peak),
            const SizedBox(height: 16),
            _sectionTitle(c, 'জিকির বিতরণ'),
            const SizedBox(height: 8),
            if (sortedNames.isEmpty)
              Text(
                'কোনো তথ্য নেই।',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              )
            else
              for (final entry in sortedNames)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry.key,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${_bn(entry.value)} · '
                          '${_bn(total == 0 ? 0 : (entry.value * 100 / total).round())}%',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: c.glow,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  void _share(int total, int currentStreak) {
    Clipboard.setData(
      ClipboardData(
        text:
            'আজ ${_bn(TasbihStore.totalBetween(DateTime.now(), DateTime.now()))}, '
            'এই সময়ে মোট ${_bn(total)} জিকির। '
            'বর্তমান ধারা ${_bn(currentStreak)} দিন।',
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('সারসংক্ষেপ কপি হয়েছে'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ─── কালো বিন্দু pack: খোলা layout, কার্ড-ঘেরা নয় ───────────────────
  static const _dotRed = Color(0xFFFF7A6B);
  static const _dotDim = Color(0xFF45464E);
  static const _periodNames = ['আজ', 'এই সপ্তাহে', 'এই মাসে', 'এই বছরে'];
  static const _weekdayShort = [
    'সোম',
    'মঙ্গল',
    'বুধ',
    'বৃহঃ',
    'শুক্র',
    'শনি',
    'রবি',
  ];
  static const _monthShort = [
    'জানু',
    'ফেব্রু',
    'মার্চ',
    'এপ্রি',
    'মে',
    'জুন',
    'জুলা',
    'আগ',
    'সেপ্টে',
    'অক্টো',
    'নভে',
    'ডিসে',
  ];

  Widget _dotDashboard(
    AppColors c, {
    required DateTime from,
    required DateTime to,
    required int total,
    required int average,
    required int peak,
    required Map<String, int> daily,
    required List<MapEntry<String, int>> sortedNames,
    required ({int current, int best, int activeDays}) streaks,
  }) {
    // স্তম্ভ: আজ/সপ্তাহ/মাসে দিনভিত্তিক, বছরে সাপ্তাহিক যোগফল
    // (৩৬৫টা স্তম্ভ 320dp-তে পড়া যেত না; সাপ্তাহিক স্তম্ভে ঘনত্ব থাকে)।
    final buckets = <({DateTime start, int value})>[];
    if (_period < 3) {
      final days = to.difference(from).inDays + 1;
      for (var i = 0; i < days; i++) {
        final date = from.add(Duration(days: i));
        buckets.add((start: date, value: daily[TasbihStore.dayKey(date)] ?? 0));
      }
    } else {
      var cursor = from;
      while (!cursor.isAfter(to)) {
        var sum = 0;
        for (var i = 0; i < 7; i++) {
          final date = cursor.add(Duration(days: i));
          if (date.isAfter(to)) break;
          sum += daily[TasbihStore.dayKey(date)] ?? 0;
        }
        buckets.add((start: cursor, value: sum));
        cursor = cursor.add(const Duration(days: 7));
      }
    }
    final today = DateTime(to.year, to.month, to.day);
    var highlight = buckets.length - 1;
    for (var i = 0; i < buckets.length; i++) {
      final end = _period < 3
          ? buckets[i].start
          : buckets[i].start.add(const Duration(days: 6));
      if (!today.isBefore(buckets[i].start) && !today.isAfter(end)) {
        highlight = i;
      }
    }

    return AppBackground(
      child: SafeArea(
        child: ListView(
          key: const Key('tasbih-dot-dashboard'),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
                ),
                Expanded(
                  child: Text(
                    'তাসবিহ ড্যাশবোর্ড',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                const DotMatrixText('STATS', height: 13, color: _dotRed),
                IconButton(
                  tooltip: 'শেয়ার',
                  icon: Icon(Icons.share_rounded, color: c.textSecondary),
                  onPressed: () => _share(total, streaks.current),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // সময় বাছাই chip উপরে গোছানো এক সারিতে।
            Row(
              children: [
                for (var i = 0; i < _labels.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: _dotPeriodChip(c, i)),
                ],
              ],
            ),
            const SizedBox(height: 18),
            // মোট: বড় বিন্দু সংখ্যা, খোলা জায়গায়।
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'মোট জিকির · ${_periodNames[_period]}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _dotNumber(total, 52, c.textPrimary),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    'বার',
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const DotDivider(),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _dotStat(c, 'দৈনিক গড়', average)),
                const SizedBox(width: 16),
                Expanded(child: _dotStat(c, 'সর্বোচ্চ দিন', peak)),
              ],
            ),
            const SizedBox(height: 16),
            const DotDivider(),
            const SizedBox(height: 14),
            _dotSectionTitle(c, 'ধারা'),
            const SizedBox(height: 12),
            Row(
              children: [
                Column(
                  children: [
                    DotRing(
                      key: const Key('tasbih-dot-streak-ring'),
                      fraction: streaks.best <= 0
                          ? 0
                          : streaks.current / streaks.best,
                      size: 104,
                      child: _dotNumber(streaks.current, 30, c.textPrimary),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'বর্তমান ধারা (দিন)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    children: [
                      _dotStreakRow(c, 'সেরা ধারা', streaks.best, 'দিন'),
                      const SizedBox(height: 12),
                      const DotDivider(accentDots: 1),
                      const SizedBox(height: 12),
                      _dotStreakRow(
                        c,
                        'সক্রিয় দিন',
                        streaks.activeDays,
                        'দিন',
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const DotDivider(),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: _dotSectionTitle(c, 'দিনভিত্তিক')),
                Text(
                  _period == 3
                      ? 'প্রতি স্তম্ভ এক সপ্তাহ'
                      : 'সর্বোচ্চ ${_bn(peak)}',
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (daily.isEmpty)
              Text(
                'এই সময়ে এখনো কোনো জিকির লিপিবদ্ধ হয়নি।',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              ),
            const SizedBox(height: 6),
            SizedBox(
              height: 118,
              child: DotColumnChart(
                key: const Key('tasbih-dot-chart'),
                values: [for (final b in buckets) b.value],
                highlightIndex: highlight,
                color: c.textPrimary,
                accentColor: _dotRed,
                semanticsLabel:
                    'দিনভিত্তিক graph, সর্বোচ্চ ${_bn(peak)}, আজ ${_bn(buckets.isEmpty ? 0 : buckets[highlight].value)}',
              ),
            ),
            const SizedBox(height: 6),
            _dotChartLabels(c, buckets, highlight),
            const SizedBox(height: 16),
            const DotDivider(),
            const SizedBox(height: 14),
            _dotSectionTitle(c, 'জিকির বিতরণ'),
            const SizedBox(height: 10),
            if (sortedNames.isEmpty)
              Text(
                'কোনো তথ্য নেই।',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              )
            else
              for (final entry in sortedNames)
                Padding(
                  key: Key('tasbih-dot-dist-${entry.key}'),
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              entry.key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            '${_bn(entry.value)} · '
                            '${_bn(total == 0 ? 0 : (entry.value * 100 / total).round())}%',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: _dotRed,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      DotProgress(
                        fraction: total == 0 ? 0 : entry.value / total,
                        dots: 30,
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _dotPeriodChip(AppColors c, int i) {
    final selected = _period == i;
    return Semantics(
      button: true,
      selected: selected,
      label: _labels[i],
      child: GestureDetector(
        onTap: () => setState(() => _period = i),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
          decoration: BoxDecoration(
            color: selected
                ? _dotRed.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? _dotRed : _dotDim),
          ),
          child: Column(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: selected ? _dotRed : Colors.transparent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _labels[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? c.textPrimary : c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// বিন্দু সংখ্যা, জায়গা কম হলে নিজে ছোট হয় (320dp overflow নয়)।
  Widget _dotNumber(int value, double height, Color color) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: DotMatrixText('$value', height: height, color: color),
    );
  }

  Widget _dotStat(AppColors c, String label, int value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(width: 44, child: DotProgress(fraction: 0.25, dots: 4)),
        const SizedBox(height: 8),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: c.textSecondary),
        ),
        const SizedBox(height: 6),
        _dotNumber(value, 30, c.textPrimary),
      ],
    );
  }

  Widget _dotStreakRow(AppColors c, String label, int value, String unit) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: c.textSecondary,
            ),
          ),
        ),
        _dotNumber(value, 24, c.textPrimary),
        const SizedBox(width: 5),
        Text(unit, style: TextStyle(fontSize: 11.5, color: c.textSecondary)),
      ],
    );
  }

  Widget _dotSectionTitle(AppColors c, String text) => Row(
    children: [
      Container(
        width: 7,
        height: 7,
        decoration: const BoxDecoration(color: _dotRed, shape: BoxShape.circle),
      ),
      const SizedBox(width: 8),
      Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: c.textPrimary,
        ),
      ),
    ],
  );

  Widget _dotChartLabels(
    AppColors c,
    List<({DateTime start, int value})> buckets,
    int highlight,
  ) {
    if (buckets.isEmpty) return const SizedBox.shrink();
    final labelStyle = TextStyle(fontSize: 10, color: c.textSecondary);
    final todayStyle = const TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w800,
      color: _dotRed,
    );
    // আজ/সপ্তাহ: প্রতি স্তম্ভের নিচে দিনের নাম + তারিখ।
    if (_period <= 1) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < buckets.length; i++)
            Expanded(
              child: Column(
                children: [
                  Text(
                    _period == 0
                        ? 'আজ'
                        : _weekdayShort[buckets[i].start.weekday - 1],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: i == highlight ? todayStyle : labelStyle,
                  ),
                  Text(
                    _bn(buckets[i].start.day),
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: i == highlight ? todayStyle : labelStyle,
                  ),
                ],
              ),
            ),
        ],
      );
    }
    // মাস/বছর: স্তম্ভ ঘন, তাই বেছে বেছে label স্তম্ভের জায়গামতো।
    final marks = <({double fraction, String text, bool hot})>[];
    if (_period == 2) {
      for (var i = 0; i < buckets.length; i++) {
        final day = buckets[i].start.day;
        if (day == 1 || day % 7 == 0 || i == highlight) {
          marks.add((
            fraction: (i + 0.5) / buckets.length,
            text: _bn(day),
            hot: i == highlight,
          ));
        }
      }
    } else {
      final yearStart = buckets.first.start;
      final yearDays = DateTime(yearStart.year + 1)
          .difference(yearStart)
          .inDays;
      for (var m = 1; m <= 12; m++) {
        final offset = DateTime(yearStart.year, m).difference(yearStart).inDays;
        marks.add((
          fraction: offset / yearDays,
          text: _monthShort[m - 1],
          hot: m == DateTime.now().month,
        ));
      }
    }
    return LayoutBuilder(
      builder: (context, cons) {
        const labelWidth = 34.0;
        return SizedBox(
          height: 14,
          child: Stack(
            children: [
              for (final mark in marks)
                Positioned(
                  left: (cons.maxWidth * mark.fraction - labelWidth / 2).clamp(
                    0.0,
                    cons.maxWidth - labelWidth,
                  ),
                  width: labelWidth,
                  child: Text(
                    mark.text,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: mark.hot ? todayStyle : labelStyle,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _stat(AppColors c, String label, String value) {
    return Expanded(
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(fontSize: 11, color: c.textSecondary)),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(AppColors c, String text) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.1,
      color: c.textSecondary,
    ),
  );

  Widget _calendar(
    AppColors c,
    DateTime from,
    DateTime to,
    Map<String, int> daily,
    int peak,
  ) {
    final days = to.difference(from).inDays + 1;
    final shown = days > 98 ? 98 : days;
    final start = to.subtract(Duration(days: shown - 1));
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        for (var i = 0; i < shown; i++)
          Builder(
            builder: (_) {
              final date = start.add(Duration(days: i));
              final value = daily[TasbihStore.dayKey(date)] ?? 0;
              final alpha = peak == 0 || value == 0
                  ? 0.08
                  : 0.25 + 0.75 * (value / peak);
              return Tooltip(
                message: '${date.day}/${date.month}: ${_bn(value)}',
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: c.glow.withValues(alpha: alpha),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _bn(date.day),
                    style: TextStyle(
                      fontSize: 9,
                      color: value == 0
                          ? c.textSecondary
                          : (c.glow.computeLuminance() > 0.45
                                ? c.textPrimary
                                : Colors.white),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

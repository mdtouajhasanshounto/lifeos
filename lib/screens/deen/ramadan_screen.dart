import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lifeos/services/prayer_alarm_service.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/ramadan.dart';
import 'package:lifeos/services/special_days.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/friday_arch_card.dart';

const _bn = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
String _bnNum(Object v) => v
    .toString()
    .split('')
    .map((ch) => int.tryParse(ch) == null ? ch : _bn[int.parse(ch)])
    .join();

String _bnTime(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return _bnNum('$h:${t.minute.toString().padLeft(2, '0')}');
}

String _bnDate(DateTime d) =>
    '${_bnNum(d.day)} ${SpecialDays.gregMonths[d.month - 1]}';

/// রমজান mode-এর পেজ — countdown, প্রতিদিনের বিশেষ কার্ড,
/// রোজা/তারাবি tick, ৩০ দিনের সেহরি-ইফতার তালিকা, চাঁদ দেখা
/// ±১ দিন সমন্বয়, notification সেটিংস, কাযা ও ইতিকাফ note।
class RamadanScreen extends StatefulWidget {
  /// Preview/test-এ রমজানের ভেতরের অবস্থা দেখাতে তারিখ বসানো যায়।
  final DateTime? nowOverride;
  const RamadanScreen({super.key, this.nowOverride});

  @override
  State<RamadanScreen> createState() => _RamadanScreenState();
}

class _RamadanScreenState extends State<RamadanScreen> {
  Timer? _timer;
  final _itikafCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _itikafCtrl.text = Ramadan.itikafNote;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _itikafCtrl.dispose();
    super.dispose();
  }

  Future<void> _reschedule() async {
    await PrayerAlarmService.rescheduleAll();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final now = widget.nowOverride ?? DateTime.now();
    final year = Ramadan.yearFor(now);
    final schedule = PrayerDayService.ramadanSchedule(now: now);
    final dayNum = Ramadan.dayNumber(now);
    final target = Ramadan.countdownTarget(now, schedule: schedule);
    final left = target.target.difference(now);
    final totals = Ramadan.totals(year);
    final gold = c.ramadan || c.friday ? c.secondary : const Color(0xFFD4AF37);

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          iconTheme: IconThemeData(color: c.textPrimary),
          title: Text(
            'রমজান',
            style: TextStyle(
              color: c.textPrimary,
              fontFamily: 'NotoSerifBengali',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
          children: [
            // ── Header + countdown ──
            FridayArchCard(
              archHeight: 34,
              padding: const EdgeInsets.fromLTRB(16, 26, 16, 16),
              child: Column(
                children: [
                  Text(
                    'رَمَضَان مُبَارَك',
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontFamily: 'ScheherazadeNew',
                      fontSize: 30,
                      height: 1.3,
                      color: gold,
                    ),
                  ),
                  Text(
                    dayNum != null
                        ? 'আজ ${_bnNum(dayNum)} রমজান · ${Ramadan.decadeName(dayNum)}'
                        : 'রমজান মোবারক · ${_bnNum(year)} হিজরি',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'NotoSerifBengali',
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    target.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _bnNum(Ramadan.countdownLabel(left)),
                      style: TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        color: gold,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (dayNum != null) ...[
                    const SizedBox(height: 8),
                    _sehriIftarRow(c, schedule[dayNum - 1]),
                  ] else
                    Text(
                      '১ রমজান সম্ভাব্য ${_bnDate(schedule.first.date)} · '
                      'ঈদুল ফিতর সম্ভাব্য ${_bnDate(Ramadan.eidOf(year))} '
                      '(চাঁদ দেখে বদলাতে পারে)',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: c.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // ── আজকের বিশেষ কার্ড ──
            if (dayNum != null) ...[
              _todayCard(c, year, dayNum, gold),
              const SizedBox(height: 12),
            ],

            // ── অগ্রগতি: রোজা/তারাবি/কাযা ──
            _progressCard(c, year, totals, gold),
            const SizedBox(height: 12),

            // ── চাঁদ দেখা সমন্বয় ──
            _moonCard(c, year, gold),
            const SizedBox(height: 12),

            // ── Notification সেটিংস ──
            _notifCard(c, gold),
            const SizedBox(height: 12),

            // ── ইতিকাফ note ──
            _itikafCard(c, gold),
            const SizedBox(height: 12),

            // ── ৩০ দিনের তালিকা ──
            Text(
              '৩০ দিনের সেহরি-ইফতার',
              style: TextStyle(
                fontFamily: 'NotoSerifBengali',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            for (final d in schedule) ...[
              _dayRow(c, year, d, d.day == dayNum, gold),
              const SizedBox(height: 6),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sehriIftarRow(AppColors c, RamadanDay d) {
    Widget cell(String label, DateTime t) => Expanded(
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: c.textSecondary),
          ),
          Text(
            _bnTime(t),
            maxLines: 1,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
        ],
      ),
    );
    return Row(
      children: [
        cell('সেহরির শেষ', d.sehriEnd),
        cell('ইফতার', d.iftar),
      ],
    );
  }

  Widget _todayCard(AppColors c, int year, int dayNum, Color gold) {
    final content = Ramadan.contentFor(dayNum);
    final ticks = Ramadan.ticksFor(year, dayNum);
    final qadr = Ramadan.isQadrNight(dayNum);
    return FridayArchCard(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  qadr
                      ? '🌙 আজকের বিশেষ কার্ড · কদরের রাত খুঁজুন'
                      : 'আজকের বিশেষ কার্ড',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'NotoSerifBengali',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
              Text(
                '${_bnNum(dayNum)}/৩০',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FridayProgressBar(
            fraction: dayNum / 30,
            color: gold,
            track: c.textPrimary.withValues(alpha: 0.14),
          ),
          const SizedBox(height: 10),
          Text(
            'আজকের আমল: ${content.amal}',
            style: TextStyle(fontSize: 13.5, color: c.textPrimary),
          ),
          const SizedBox(height: 10),
          Text(
            content.duaArabic,
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontFamily: 'ScheherazadeNew',
              fontSize: 21,
              height: 1.6,
              color: gold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            content.duaTranslit,
            style: TextStyle(fontSize: 12.5, color: c.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            '${content.duaMeaning} (${content.duaSource})',
            style: TextStyle(fontSize: 13, color: c.textPrimary),
          ),
          const SizedBox(height: 10),
          Text(
            'কুরআনের আজকের অংশ: ${_bnNum(Ramadan.paraFor(dayNum))} পারা '
            '(প্রতিদিন ১ পারা করে খতম)',
            style: TextStyle(fontSize: 13, color: c.textPrimary),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _tickButton(
                  c,
                  label: 'রোজা রেখেছি',
                  done: ticks.contains('roza'),
                  gold: gold,
                  onTap: () async {
                    HapticFeedback.lightImpact();
                    await Ramadan.toggleTick(year, dayNum, 'roza');
                    if (mounted) setState(() {});
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _tickButton(
                  c,
                  label: 'তারাবি পড়েছি',
                  done: ticks.contains('tarabi'),
                  gold: gold,
                  onTap: () async {
                    HapticFeedback.lightImpact();
                    await Ramadan.toggleTick(year, dayNum, 'tarabi');
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tickButton(
    AppColors c, {
    required String label,
    required bool done,
    required Color gold,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: done
              ? gold.withValues(alpha: 0.22)
              : c.textPrimary.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: done ? gold : c.textPrimary.withValues(alpha: 0.18),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              done ? Icons.check_circle : Icons.circle_outlined,
              size: 18,
              color: done ? gold : c.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _progressCard(
    AppColors c,
    int year,
    ({int roza, int tarabi}) totals,
    Color gold,
  ) {
    return FridayArchCard(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'এই রমজানের হিসাব',
            style: TextStyle(
              fontFamily: 'NotoSerifBengali',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'রোজা ${_bnNum(totals.roza)}/৩০ · তারাবি ${_bnNum(totals.tarabi)}/৩০',
            style: TextStyle(fontSize: 13.5, color: c.textPrimary),
          ),
          const SizedBox(height: 8),
          FridayProgressBar(
            fraction: totals.roza / 30,
            color: gold,
            track: c.textPrimary.withValues(alpha: 0.14),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'কাযা রোজা বাকি: ${_bnNum(Ramadan.qaza)}টি',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, color: c.textPrimary),
                ),
              ),
              IconButton(
                icon: Icon(Icons.remove_circle_outline, color: c.textSecondary),
                onPressed: () async {
                  await Ramadan.setQaza(Ramadan.qaza - 1);
                  if (mounted) setState(() {});
                },
              ),
              IconButton(
                icon: Icon(Icons.add_circle_outline, color: gold),
                onPressed: () async {
                  await Ramadan.setQaza(Ramadan.qaza + 1);
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _moonCard(AppColors c, int year, Color gold) {
    final offset = PrayerDayService.moonOffset(year);
    final tabular = PrayerDayService.tabularRamadanStart(year);
    final adjusted = Ramadan.startOf(year);
    Widget chip(String label, int value) {
      final selected = offset == value;
      return GestureDetector(
        onTap: () async {
          await PrayerDayService.setMoonOffset(year, value);
          await _reschedule();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? gold.withValues(alpha: 0.22)
                : c.textPrimary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? gold : c.textPrimary.withValues(alpha: 0.18),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
        ),
      );
    }

    return FridayArchCard(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '🌙 চাঁদ দেখা ও তারিখ ঠিক করা',
            style: TextStyle(
              fontFamily: 'NotoSerifBengali',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'হিসাবি তারিখে ১ রমজান ${_bnDate(tabular)}। চাঁদ দেখা গেলে '
            'আসল তারিখ অনুযায়ী ঠিক করুন — countdown, বিশেষ কার্ড, '
            'notification আর ঈদ সব জায়গায় একই তারিখ চলবে। '
            'এখন ধরা আছে: ১ রমজান ${_bnDate(adjusted)}।',
            style: TextStyle(fontSize: 12.5, color: c.textSecondary),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              chip('একদিন আগে শুরু', -1),
              chip('হিসাবি তারিখই ঠিক', 0),
              chip('একদিন পরে শুরু', 1),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () async {
                // "আজ থেকে রমজান": আজকেই ১ রমজান ধরে সমন্বয় বসাও
                // (±১ দিনের মধ্যে থাকলে)।
                final now = DateTime.now();
                final today = DateTime(now.year, now.month, now.day);
                final diff = today.difference(tabular).inDays;
                if (diff < -1 || diff > 1) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'হিসাবি তারিখ থেকে একদিনের বেশি দূরে — '
                        'ওপরের option দিয়ে ঠিক করুন',
                      ),
                    ),
                  );
                  return;
                }
                await PrayerDayService.setMoonOffset(year, diff);
                await _reschedule();
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: gold,
                side: BorderSide(color: gold),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('আজ থেকে রমজান'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _notifCard(AppColors c, Color gold) {
    Widget minuteChips({
      required int value,
      required ValueChanged<int> onPick,
    }) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final m in [5, 10, 15, 30, 45, 60])
            GestureDetector(
              onTap: () => onPick(m),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: value == m
                      ? gold.withValues(alpha: 0.22)
                      : c.textPrimary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: value == m
                        ? gold
                        : c.textPrimary.withValues(alpha: 0.18),
                  ),
                ),
                child: Text(
                  '${_bnNum(m)} মিনিট',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    Widget switchRow(String label, bool value, ValueChanged<bool> onChanged) {
      return Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, color: c.textPrimary),
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      );
    }

    return FridayArchCard(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'মনে করানো (full-screen alarm)',
            style: TextStyle(
              fontFamily: 'NotoSerifBengali',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'সেহরির শেষ ও ইফতারের সময়ের alarm নামাজের alarm '
            'সেটিংস থেকেই চলে; এখানে আগের মনে করানো ঠিক করুন। '
            'রমজান শুরুর আগের সন্ধ্যায় চাঁদ দেখার কথাও মনে করাবে।',
            style: TextStyle(fontSize: 12.5, color: c.textSecondary),
          ),
          switchRow('সেহরির আগে মনে করাও', Ramadan.sehriBeforeOn, (v) async {
            await Ramadan.saveNotifPrefs(sehriBeforeOn: v);
            await _reschedule();
          }),
          if (Ramadan.sehriBeforeOn)
            minuteChips(
              value: Ramadan.sehriBeforeMin,
              onPick: (m) async {
                await Ramadan.saveNotifPrefs(sehriBeforeMin: m);
                await _reschedule();
              },
            ),
          switchRow('ইফতারের আগে মনে করাও', Ramadan.iftarBeforeOn, (v) async {
            await Ramadan.saveNotifPrefs(iftarBeforeOn: v);
            await _reschedule();
          }),
          if (Ramadan.iftarBeforeOn)
            minuteChips(
              value: Ramadan.iftarBeforeMin,
              onPick: (m) async {
                await Ramadan.saveNotifPrefs(iftarBeforeMin: m);
                await _reschedule();
              },
            ),
        ],
      ),
    );
  }

  Widget _itikafCard(AppColors c, Color gold) {
    return FridayArchCard(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ইতিকাফের note',
            style: TextStyle(
              fontFamily: 'NotoSerifBengali',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _itikafCtrl,
            maxLines: 2,
            style: TextStyle(fontSize: 13.5, color: c.textPrimary),
            decoration: InputDecoration(
              hintText: 'কোথায়, কবে থেকে ইতিকাফের পরিকল্পনা…',
              hintStyle: TextStyle(color: c.textSecondary),
              filled: true,
              fillColor: c.textPrimary.withValues(alpha: 0.06),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (v) => Ramadan.setItikafNote(v),
          ),
        ],
      ),
    );
  }

  Widget _dayRow(
    AppColors c,
    int year,
    RamadanDay d,
    bool isToday,
    Color gold,
  ) {
    final ticks = Ramadan.ticksFor(year, d.day);
    final qadr = Ramadan.isQadrNight(d.day);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: isToday
            ? gold.withValues(alpha: 0.18)
            : c.cardColor.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isToday ? gold : c.textPrimary.withValues(alpha: 0.10),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              '${_bnNum(d.day)} রমজান${qadr ? ' 🌙' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              _bnDate(d.date),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ),
          Text(
            'সেহরি ${_bnTime(d.sehriEnd)}',
            style: TextStyle(fontSize: 12, color: c.textPrimary),
          ),
          const SizedBox(width: 10),
          Text(
            'ইফতার ${_bnTime(d.iftar)}',
            style: TextStyle(fontSize: 12, color: c.textPrimary),
          ),
          if (ticks.contains('roza')) ...[
            const SizedBox(width: 8),
            Icon(Icons.check_circle, size: 16, color: gold),
          ],
        ],
      ),
    );
  }
}

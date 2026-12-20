import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/learn_screen.dart';
import 'package:lifeos/screens/deen/memorize_screen.dart';
import 'package:lifeos/screens/deen/night_routine_screen.dart';
import 'package:lifeos/screens/deen/salah_screen.dart';
import 'package:lifeos/screens/deen/surah_list_screen.dart';
import 'package:lifeos/services/adhkar_progress.dart';
import 'package:lifeos/services/arabic_tts.dart';
import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/night_routine.dart';
import 'package:lifeos/services/today_learn.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/count_ring.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/moon_background.dart';

/// 🌅 সকাল-সন্ধ্যার যিকির — সময় অনুযায়ী বেলা নিজে বাছাই, একটা একটা
/// করে পড়ার mode, গণনা ও টানা দিনের হিসাব। "আজকের আমল" রেকর্ড, স্কোর নয়।
class AdhkarScreen extends StatefulWidget {
  /// Test/preview-তে data সরাসরি দেওয়া যায়।
  final List<AdhkarItem>? itemsOverride;
  final AdhkarPeriod? periodOverride;

  const AdhkarScreen({super.key, this.itemsOverride, this.periodOverride});

  @override
  State<AdhkarScreen> createState() => _AdhkarScreenState();
}

class _AdhkarScreenState extends State<AdhkarScreen> {
  List<AdhkarItem> _items = const [];
  bool _loaded = false;
  late AdhkarPeriod _period =
      widget.periodOverride ?? AdhkarProgress.currentPeriod();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = widget.itemsOverride ?? await DeenSeed.adhkar();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loaded = true;
    });
  }

  List<AdhkarItem> get _shown =>
      _items.where(_period.includes).toList(growable: false);

  void _openReader([int? startAt]) {
    if (_shown.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdhkarReaderScreen(
          period: _period,
          items: _items,
          startAt: startAt,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          color: c.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '🌅 সকাল-সন্ধ্যার যিকির',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: c.textPrimary,
                              ),
                            ),
                            Text(
                              'সময় অনুযায়ী নিজে বাছাই হয় — হাতে বদলানোও যায়',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: SegmentedButton<AdhkarPeriod>(
                    segments: const [
                      ButtonSegment(
                        value: AdhkarPeriod.morning,
                        icon: Icon(Icons.wb_sunny_rounded, size: 16),
                        label: Text('সকাল'),
                      ),
                      ButtonSegment(
                        value: AdhkarPeriod.evening,
                        icon: Icon(Icons.nights_stay_rounded, size: 16),
                        label: Text('সন্ধ্যা'),
                      ),
                    ],
                    selected: {_period},
                    onSelectionChanged: (s) =>
                        setState(() => _period = s.first),
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      textStyle: WidgetStatePropertyAll(
                        TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      Hive.box('amal_log').listenable(),
                      Hive.box('salah_log').listenable(),
                      Hive.box('deen_meta').listenable(),
                      Hive.box('memorization').listenable(),
                      Hive.box('deen_settings').listenable(),
                    ]),
                    builder: (context, _) {
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        children: [
                          _progressCard(c),
                          const SizedBox(height: 14),
                          Text(
                            _period.fullLabel,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (!_loaded)
                            Center(
                              child: CircularProgressIndicator(
                                color: c.glow,
                                strokeWidth: 2.5,
                              ),
                            )
                          else if (_shown.isEmpty)
                            Text(
                              'এখনো কোনো যিকির সংযোজন হয়নি',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: c.textSecondary,
                              ),
                            )
                          else
                            for (var i = 0; i < _shown.length; i++)
                              _adhkarRow(c, _shown[i], i),
                          const SizedBox(height: 6),
                          _reminderRow(c),
                          const SizedBox(height: 14),
                          _routineCard(c),
                          const SizedBox(height: 14),
                          _todayAmalCard(c),
                          const SizedBox(height: 10),
                          Text(
                            'সংখ্যা ও সূত্র হাদিস/কুরআন থেকে — "source নেই" হলে সেটা স্পষ্ট দেখানো হয়।',
                            style: TextStyle(
                              fontSize: 10.5,
                              height: 1.4,
                              color: c.textSecondary.withValues(alpha: 0.8),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _progressCard(AppColors c) {
    final morningDone = AdhkarProgress.doneCount(AdhkarPeriod.morning, _items);
    final morningTotal = AdhkarProgress.totalCount(
      AdhkarPeriod.morning,
      _items,
    );
    final eveningDone = AdhkarProgress.doneCount(AdhkarPeriod.evening, _items);
    final eveningTotal = AdhkarProgress.totalCount(
      AdhkarPeriod.evening,
      _items,
    );
    final streak = AdhkarProgress.streakDays();
    final currentDone = _period == AdhkarPeriod.morning
        ? morningDone
        : eveningDone;
    final currentTotal = _period == AdhkarPeriod.morning
        ? morningTotal
        : eveningTotal;
    final allDone = currentTotal > 0 && currentDone >= currentTotal;

    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: c.textPrimary),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
        ],
      ),
    );

    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.insights_rounded, size: 19, color: c.glow),
              const SizedBox(width: 9),
              Text(
                'আজকের অগ্রগতি',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
          line(
            'সকালের যিকির',
            '${morningDone >= morningTotal && morningTotal > 0 ? 'শেষ' : 'বাকি'} '
                '${_bn(morningDone)}/${_bn(morningTotal)}',
          ),
          line(
            'সন্ধ্যার যিকির',
            '${eveningDone >= eveningTotal && eveningTotal > 0 ? 'শেষ' : 'বাকি'} '
                '${_bn(eveningDone)}/${_bn(eveningTotal)}',
          ),
          line('টানা দুটোই শেষ', '${_bn(streak)} দিন'),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _shown.isEmpty ? null : () => _openReader(),
              icon: Icon(
                allDone ? Icons.replay_rounded : Icons.play_arrow_rounded,
                size: 19,
              ),
              label: Text(
                allDone
                    ? '${_period.label}ের যিকির শেষ ✓ আবার পড়ুন'
                    : currentDone > 0
                    ? 'পড়া চালিয়ে যান (${_bn(currentDone)}/${_bn(currentTotal)})'
                    : 'পড়া শুরু করুন',
              ),
              style: FilledButton.styleFrom(
                backgroundColor: c.lowPriority,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(vertical: 13),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _adhkarRow(AppColors c, AdhkarItem a, int index) {
    final count = AdhkarProgress.countFor(_period, a);
    final done = count >= a.repeat;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: done ? c.lowPriority.withValues(alpha: 0.10) : c.cardColor,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _openReader(index),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => AdhkarProgress.toggle(_period, a, _items),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: done ? c.lowPriority : Colors.transparent,
                      border: Border.all(
                        color: done
                            ? c.lowPriority
                            : c.textSecondary.withValues(alpha: 0.45),
                        width: 1.6,
                      ),
                    ),
                    child: done
                        ? const Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: Colors.white,
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AdhkarProgress.titleOf(a),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        count > 0 && !done
                            ? '${_bn(count)}/${_bn(a.repeat)} বার হয়েছে'
                            : '${_bn(a.repeat)} বার',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (done)
                  Text(
                    'শেষ',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: c.lowPriority,
                    ),
                  )
                else
                  Icon(Icons.chevron_right_rounded, color: c.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _reminderRow(AppColors c) {
    return Material(
      color: c.cardColor,
      borderRadius: BorderRadius.circular(10),
      child: SwitchListTile(
        dense: true,
        contentPadding: const EdgeInsets.fromLTRB(12, 2, 8, 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        secondary: Icon(Icons.notifications_rounded, color: c.glow, size: 20),
        title: Text(
          'মনে করিয়ে দাও',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: c.textPrimary,
          ),
        ),
        subtitle: Text(
          'ফজর ও আসরের পর, শেষ হয়ে গেলে আর নয়',
          style: TextStyle(fontSize: 11, color: c.textSecondary),
        ),
        value: AdhkarProgress.reminderEnabled,
        onChanged: (v) {
          AdhkarProgress.saveReminderEnabled(v);
          unawaited(
            DeenNotifications.rescheduleAll().catchError((Object _) {}),
          );
        },
      ),
    );
  }

  /// 🌙 ঘুম ও সকাল রুটিন — ধাপে ধাপে সাজানো, আলাদা রেকর্ড।
  Widget _routineCard(AppColors c) {
    final done = DeenStore.nightStepsDoneToday();
    final all = NightRoutine.order.length;
    final finished = done.length.clamp(0, all);
    final isNight = DateTime.now().hour >= 20 || DateTime.now().hour < 5;
    return Material(
      color: c.cardColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const NightRoutineScreen()),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.glow.withValues(alpha: 0.14),
                ),
                child: Icon(
                  isNight ? Icons.bedtime_rounded : Icons.wb_twilight_rounded,
                  size: 20,
                  color: c.glow,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '🌙 ঘুম ও সকাল রুটিন',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'আয়াতুল কুরসি · ৩ কুল · ঘুমের দোয়া — ধাপে ধাপে',
                      style: TextStyle(fontSize: 11, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${_bn(finished)}/${_bn(all)}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: finished == all ? c.lowPriority : c.glow,
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _todayAmalCard(AppColors c) {
    final key = DeenStore.dayKey(DateTime.now());
    final salahDone = DeenStore.prayers
        .where((p) => DeenStore.dayLog(key)[p]?.done ?? false)
        .length;
    final morningDone = AdhkarProgress.periodComplete(
      AdhkarPeriod.morning,
      _items,
    );
    final eveningDone = AdhkarProgress.periodComplete(
      AdhkarPeriod.evening,
      _items,
    );
    final memorized = DeenStore.memorizedTodayIds().length;
    final quran = DeenStore.quranMinutesToday();
    final learnDone = TodayLearn.doneKinds(DateTime.now()).length;

    Widget stat(String label, String value, VoidCallback onTap) => Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 10.5, color: c.textSecondary),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    void go(Widget page) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => page));

    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'আজকের আমল',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                'রেকর্ড — স্কোর নয়',
                style: TextStyle(fontSize: 10.5, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              stat(
                '🕌 নামাজ',
                '${_bn(salahDone)}/৫',
                () => go(const SalahScreen()),
              ),
              stat(
                'যিকির',
                morningDone && eveningDone
                    ? 'সকাল ✓ সন্ধ্যা ✓'
                    : morningDone
                    ? 'সকাল শেষ · সন্ধ্যা বাকি'
                    : eveningDone
                    ? 'সন্ধ্যা শেষ · সকাল বাকি'
                    : 'বাকি',
                () {},
              ),
              stat(
                '🧠 মুখস্থ',
                '${_bn(memorized)}টি',
                () => go(const MemorizeScreen()),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: c.textSecondary.withValues(alpha: 0.12)),
          const SizedBox(height: 8),
          Row(
            children: [
              stat(
                '📖 কুরআন পড়া',
                '${_bn(quran)} মিনিট',
                () => go(const SurahListScreen()),
              ),
              stat(
                '📚 আজকের শিক্ষা',
                '${_bn(learnDone)}/৪',
                () => go(const LearnScreen()),
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'কুরআন পড়া ৫ মিনিট কম',
                      onPressed: () => DeenStore.addQuranMinutes(-5),
                      icon: Icon(
                        Icons.remove_circle_outline_rounded,
                        size: 20,
                        color: c.textSecondary,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'কুরআন পড়া ৫ মিনিট যোগ',
                      onPressed: () => DeenStore.addQuranMinutes(5),
                      icon: Icon(
                        Icons.add_circle_outline_rounded,
                        size: 20,
                        color: c.glow,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _bn(int n) {
    const bn = '০১২৩৪৫৬৭৮৯';
    return n.toString().split('').map((ch) {
      final i = ch.codeUnitAt(0);
      return i >= 0x30 && i <= 0x39 ? bn[i - 0x30] : ch;
    }).join();
  }
}

/// 📖 একটা একটা করে পড়ার mode — কার্ডে চাপে গণনা, শেষ হলে পরেরটা।
class AdhkarReaderScreen extends StatefulWidget {
  final AdhkarPeriod period;

  /// পুরো তালিকা (অগ্রগতি হিসাবের জন্য); বেলারগুলো এখান থেকে ছাঁটা হয়।
  final List<AdhkarItem> items;
  final int? startAt;

  const AdhkarReaderScreen({
    super.key,
    required this.period,
    required this.items,
    this.startAt,
  });

  @override
  State<AdhkarReaderScreen> createState() => _AdhkarReaderScreenState();
}

class _AdhkarReaderScreenState extends State<AdhkarReaderScreen> {
  late final List<AdhkarItem> _shown = widget.items
      .where(widget.period.includes)
      .toList(growable: false);
  late int _index;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    if (_shown.isEmpty) {
      _index = 0;
      _finished = true;
      return;
    }
    // নির্দিষ্ট জায়গা থেকে, নয়তো মাঝপথের অবস্থান, নয়তো প্রথম বাকিটা।
    var start = widget.startAt ?? AdhkarProgress.posFor(widget.period);
    if (start < 0 || start >= _shown.length) start = 0;
    if (widget.startAt == null &&
        AdhkarProgress.isDone(widget.period, _shown[start])) {
      final next = _shown.indexWhere(
        (a) => !AdhkarProgress.isDone(widget.period, a),
      );
      if (next >= 0) start = next;
    }
    _index = start;
  }

  AdhkarItem get _current => _shown[_index];

  void _goTo(int index) {
    if (index < 0 || index >= _shown.length) return;
    setState(() {
      _index = index;
      _finished = false;
    });
    AdhkarProgress.savePos(widget.period, index);
  }

  void _next() {
    if (_index + 1 < _shown.length) {
      _goTo(_index + 1);
    } else {
      setState(() => _finished = true);
      AdhkarProgress.savePos(widget.period, 0);
      // বেলা শেষ হলে আজকের মনে করানো আর দরকার নেই।
      unawaited(DeenNotifications.rescheduleAll().catchError((Object _) {}));
    }
  }

  void _tapCount() {
    if (_finished) return;
    final a = _current;
    final before = AdhkarProgress.countFor(widget.period, a);
    if (before >= a.repeat) {
      _next();
      return;
    }
    final next = AdhkarProgress.increment(widget.period, a, widget.items);
    HapticFeedback.lightImpact();
    setState(() {});
    if (next >= a.repeat) {
      HapticFeedback.mediumImpact();
      Future<void>.delayed(const Duration(milliseconds: 450), () {
        if (mounted && !_finished) _next();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final doneCount = AdhkarProgress.doneCount(widget.period, widget.items);
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          color: c.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.period.fullLabel,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: c.textPrimary,
                              ),
                            ),
                            Text(
                              'একটা একটা করে পড়ুন',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${_AdhkarScreenState._bn(doneCount)}/${_AdhkarScreenState._bn(_shown.length)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: c.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: _shown.isEmpty ? 0 : doneCount / _shown.length,
                      minHeight: 8,
                      backgroundColor: c.textSecondary.withValues(alpha: 0.18),
                      color: c.lowPriority,
                    ),
                  ),
                ),
                Expanded(child: _finished ? _finishedView(c) : _readerView(c)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _finishedView(AppColors c) {
    final streak = AdhkarProgress.streakDays();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_rounded, size: 64, color: c.lowPriority),
            const SizedBox(height: 14),
            Text(
              '${widget.period.label}ের যিকির শেষ ✓',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              streak > 0
                  ? 'টানা ${_AdhkarScreenState._bn(streak)} দিন দুটো বেলাই শেষ'
                  : 'আল্লাহ কবুল করুন',
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: c.lowPriority,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 13,
                ),
              ),
              child: const Text(
                'ফিরে যান',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _readerView(AppColors c) {
    final a = _current;
    final count = AdhkarProgress.countFor(widget.period, a);
    final done = count >= a.repeat;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: [
        Material(
          color: c.cardColor,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _tapCount,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(
                children: [
                  Text(
                    AdhkarProgress.titleOf(a),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    a.arabic,
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontSize: 27,
                      height: 1.9,
                      fontFamily: DeenStore.arabicFont,
                      color: c.textPrimary,
                    ),
                  ),
                  if (a.transliteration.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      a.transliteration,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.7,
                        fontWeight: FontWeight.w600,
                        color: c.glow,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    a.bangla,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.65,
                      color: c.textPrimary,
                    ),
                  ),
                  if (a.virtue.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: c.lowPriority.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'ফজিলত: ${a.virtue}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.55,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: c.mediumPriority.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      a.hasSource ? 'সূত্র: ${a.source}' : 'সূত্র: source নেই',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Center(
          child: InkWell(
            borderRadius: BorderRadius.circular(60),
            onTap: _tapCount,
            child: CountRing(
              progress: a.repeat == 0 ? 0 : count / a.repeat,
              color: c.lowPriority,
              trackColor: c.textSecondary.withValues(alpha: 0.20),
              strokeWidth: 11,
              child: SizedBox(
                width: 118,
                height: 118,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${_AdhkarScreenState._bn(count)}/${_AdhkarScreenState._bn(a.repeat)}',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: c.textPrimary,
                      ),
                    ),
                    Text(
                      'বার',
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            done ? 'এটা শেষ ✓ পরেরটায় যান' : 'কার্ডে চাপ দিলেই গণনা বাড়বে',
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => speakArabic(a.arabic),
                icon: const Icon(Icons.volume_up_rounded, size: 18),
                label: const Text('শুনুন'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.textPrimary,
                  side: BorderSide(
                    color: c.textSecondary.withValues(alpha: 0.4),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: _next,
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: Text(_index + 1 < _shown.length ? 'পরের' : 'শেষ করুন'),
                style: FilledButton.styleFrom(
                  backgroundColor: c.lowPriority,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (_index > 0) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _goTo(_index - 1),
              icon: const Icon(Icons.arrow_back_rounded, size: 16),
              label: const Text('আগের'),
              style: TextButton.styleFrom(foregroundColor: c.textSecondary),
            ),
          ),
        ],
      ],
    );
  }
}

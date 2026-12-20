import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lifeos/services/alarm_center.dart';
import 'package:lifeos/services/prayer_alarm_service.dart';
import 'package:lifeos/services/ramadan.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/glass_card.dart';

/// ⏰ স্মার্ট অ্যালার্ম — ওয়াক্তের আগে মনে করানো, তাহাজ্জুদ, সেহরি
/// (রমজানে, বিদ্যমান ব্যবস্থা), নিজের অ্যালার্ম, wake-up mission
/// আর ঘুমের হিসাব। সংখ্যা পরিষ্কার font-এ, বিন্দু শুধু সাজে।
class AlarmCenterScreen extends StatefulWidget {
  const AlarmCenterScreen({super.key});

  @override
  State<AlarmCenterScreen> createState() => _AlarmCenterScreenState();
}

class _AlarmCenterScreenState extends State<AlarmCenterScreen> {
  int _tab = 0;
  bool? _exactAllowed;
  bool? _batteryOptimized;

  @override
  void initState() {
    super.initState();
    _loadPermissions();
  }

  Future<void> _loadPermissions() async {
    final exact = await AlarmCenter.exactAlarmAllowed();
    final battery = await AlarmCenter.batteryOptimized();
    if (!mounted) return;
    setState(() {
      _exactAllowed = exact;
      _batteryOptimized = battery;
    });
  }

  Future<void> _changed() async {
    await AlarmCenter.reschedule();
    if (mounted) setState(() {});
  }

  static String _time12(int hour, int minute) {
    final h = hour % 12 == 0 ? 12 : hour % 12;
    final m = minute.toString().padLeft(2, '0');
    return '$h:$m ${hour < 12 ? 'AM' : 'PM'}';
  }

  static String _dur(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '$m মিনিট';
    if (m == 0) return '$h ঘণ্টা';
    return '$h ঘণ্টা $m মিনিট';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: c.background,
      body: AppBackground(
        child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          color: c.textPrimary,
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                      Expanded(
                        child: Text(
                        '⏰ স্মার্ট অ্যালার্ম',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Row(
                    children: [
                      Flexible(child: _tabChip(c, 0, 'অ্যালার্ম')),
                      const SizedBox(width: 8),
                      Flexible(child: _tabChip(c, 1, 'ঘুমের হিসাব')),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 120),
                    children: _tab == 0
                        ? _alarmTab(c)
                        : _sleepTab(c),
                  ),
                ),
              ],
            ),
        ),
      ),
    );
  }

  Widget _tabChip(AppColors c, int index, String label) {
    final selected = _tab == index;
    final accent = c.dot ? DotPalette.accent : c.primary;
    return ChoiceChip(
      label: Text(label, overflow: TextOverflow.ellipsis),
      selected: selected,
      onSelected: (_) => setState(() => _tab = index),
      selectedColor: accent.withValues(alpha: 0.22),
      side: BorderSide(color: selected ? accent : c.textSecondary),
      labelStyle: TextStyle(
        color: c.textPrimary,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
  }

  Widget _section(AppColors c, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
        color: c.textSecondary,
      ),
    ),
  );

  Widget _card(AppColors c, Widget child) => GlassCard(
    child: Padding(padding: const EdgeInsets.all(14), child: child),
  );

  // ─── অ্যালার্ম ট্যাব ─────────────────────────────────────────────────
  List<Widget> _alarmTab(AppColors c) {
    final accent = c.dot ? DotPalette.accent : c.primary;
    final next = AlarmCenter.nextAlarm(DateTime.now());
    return [
      _card(
        c,
        Row(
          children: [
            _DotRing(
              progress: 0.72,
              color: accent,
              dim: c.dot ? DotPalette.dim : c.textSecondary,
              child: Text(
                next == null
                    ? '--:--'
                    : _time12(next.when.hour, next.when.minute).split(' ')[0],
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'পরের অ্যালার্ম',
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    next == null
                        ? 'কোনো অ্যালার্ম চালু নেই'
                        : '${next.label} · ${_time12(next.when.hour, next.when.minute)}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  if (next != null)
                    Text(
                      'আর ${_dur(next.when.difference(DateTime.now()).inMinutes)} বাকি',
                      style: TextStyle(fontSize: 13, color: accent),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      if (_exactAllowed == false || _batteryOptimized == true) ...[
        const SizedBox(height: 10),
        _card(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '⚠️ অ্যালার্ম ঠিক সময়ে বাজতে অনুমতি লাগবে',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              if (_exactAllowed == false)
                Text(
                  'Exact alarm অনুমতি বন্ধ — অ্যালার্ম কয়েক মিনিট দেরিতে '
                  'বাজতে পারে।',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
              if (_batteryOptimized == true)
                Text(
                  'ব্যাটারি সাশ্রয় চালু আছে — কিছু ফোনে অ্যালার্ম আটকে '
                  'যেতে পারে। LifeOS-কে ব্যাটারি সাশ্রয়ের বাইরে রাখুন।',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  if (_exactAllowed == false)
                    OutlinedButton(
                      onPressed: () async {
                        await AlarmCenter.openExactAlarmSettings();
                        await _loadPermissions();
                      },
                      child: const Text('Exact alarm অনুমতি দিন'),
                    ),
                  if (_batteryOptimized == true)
                    OutlinedButton(
                      onPressed: () async {
                        await AlarmCenter.openBatterySettings();
                        await _loadPermissions();
                      },
                      child: const Text('ব্যাটারি সেটিংস'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
      _section(c, 'ওয়াক্তের আগে মনে করানো'),
      _card(
        c,
        Column(
          children: [
            for (final waqt in AlarmCenter.waqtKeys)
              _waqtRow(c, waqt),
          ],
        ),
      ),
      _section(c, 'বিশেষ'),
      _card(
        c,
        Column(
          children: [
            _minutesRow(
              c,
              icon: '🌙',
              title: 'তাহাজ্জুদ',
              subtitle: 'ফজরের ${AlarmCenter.tahajjudMinutes} মিনিট আগে',
              on: AlarmCenter.tahajjudOn,
              minutes: AlarmCenter.tahajjudMinutes,
              choices: const [30, 45, 60, 90, 120],
              onToggle: (v) async {
                await AlarmCenter.setTahajjud(on: v);
                await _changed();
              },
              onMinutes: (m) async {
                await AlarmCenter.setTahajjud(minutes: m);
                await _changed();
              },
            ),
            const Divider(height: 20),
            _minutesRow(
              c,
              icon: '🍽️',
              title: 'সেহরি শেষের আগে (রমজানে)',
              subtitle:
                  'সেহরি শেষের ${Ramadan.sehriBeforeMin} মিনিট আগে — '
                  'রমজান পর্দার একই সেটিং',
              on: Ramadan.sehriBeforeOn,
              minutes: Ramadan.sehriBeforeMin,
              choices: const [15, 30, 45, 60],
              onToggle: (v) async {
                await Ramadan.saveNotifPrefs(sehriBeforeOn: v);
                await PrayerAlarmService.rescheduleAll();
                if (mounted) setState(() {});
              },
              onMinutes: (m) async {
                await Ramadan.saveNotifPrefs(sehriBeforeMin: m);
                await PrayerAlarmService.rescheduleAll();
                if (mounted) setState(() {});
              },
            ),
          ],
        ),
      ),
      _section(c, 'নিজের অ্যালার্ম'),
      for (final alarm in AlarmCenter.customAlarms) ...[
        _card(c, _customRow(c, alarm)),
        const SizedBox(height: 8),
      ],
      OutlinedButton.icon(
        onPressed: () => _editCustom(null),
        icon: const Icon(Icons.add_rounded),
        label: const Text('নিজের অ্যালার্ম যোগ করুন'),
      ),
      _section(c, 'Wake-up mission'),
      _card(
        c,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'অ্যালার্ম বন্ধ করতে আগে mission শেষ করতে হবে',
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (key, label) in const [
                  ('zikr', '📿 যিকির ৩৩ বার'),
                  ('math', '➕ গণিত'),
                  ('ayah', '📖 আয়াত পড়া'),
                  ('none', 'Mission ছাড়া'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: AlarmCenter.mission == key,
                    onSelected: (_) async {
                      await AlarmCenter.setMissionPrefs(mission: key);
                      await _changed();
                    },
                  ),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Snooze: ${AlarmCenter.snoozeMinutes} মিনিট',
                    style: TextStyle(color: c.textPrimary),
                  ),
                ),
                for (final m in const [5, 10, 15])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      label: Text('$m'),
                      selected: AlarmCenter.snoozeMinutes == m,
                      onSelected: (_) async {
                        await AlarmCenter.setMissionPrefs(snoozeMinutes: m);
                        await _changed();
                      },
                    ),
                  ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'শব্দ ধাপে ধাপে জোরালো হবে',
                style: TextStyle(color: c.textPrimary),
              ),
              subtitle: Text(
                'কম শব্দে শুরু, প্রতি ২০ সেকেন্ডে বাড়বে',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
              value: AlarmCenter.escalate,
              onChanged: (v) async {
                await AlarmCenter.setMissionPrefs(escalate: v);
                await _changed();
              },
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await AlarmCenter.testAlarm();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('৫ সেকেন্ড পরে পরীক্ষামূলক অ্যালার্ম বাজবে'),
                  ),
                );
              },
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Mission পরীক্ষা করুন'),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _waqtRow(AppColors c, String waqt) {
    final pref = AlarmCenter.waqtBefore(waqt);
    return _minutesRow(
      c,
      icon: '🕌',
      title: AlarmCenter.waqtNames[waqt]!,
      subtitle: pref.on
          ? 'ওয়াক্তের ${pref.minutes} মিনিট আগে'
          : 'বন্ধ',
      on: pref.on,
      minutes: pref.minutes,
      choices: const [5, 10, 15, 30],
      onToggle: (v) async {
        await AlarmCenter.setWaqtBefore(waqt, on: v);
        await _changed();
      },
      onMinutes: (m) async {
        await AlarmCenter.setWaqtBefore(waqt, on: true, minutes: m);
        await _changed();
      },
    );
  }

  Widget _minutesRow(
    AppColors c, {
    required String icon,
    required String title,
    required String subtitle,
    required bool on,
    required int minutes,
    required List<int> choices,
    required ValueChanged<bool> onToggle,
    required ValueChanged<int> onMinutes,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(icon, style: const TextStyle(fontSize: 19)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
                if (on)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 6,
                      children: [
                        for (final m in choices)
                          ChoiceChip(
                            label: Text('$m মি.'),
                            selected: minutes == m,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => onMinutes(m),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Switch(value: on, onChanged: onToggle),
        ],
      ),
    );
  }

  Widget _customRow(AppColors c, CustomAlarm alarm) {
    const dayNames = ['সোম', 'মঙ্গল', 'বুধ', 'বৃহঃ', 'শুক্র', 'শনি', 'রবি'];
    final daysText = alarm.days.isEmpty
        ? 'প্রতিদিন'
        : alarm.days.map((d) => dayNames[d - 1]).join(', ');
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: () => _editCustom(alarm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _time12(alarm.hour, alarm.minute),
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: alarm.on ? c.textPrimary : c.textSecondary,
                  ),
                ),
                Text(
                  '${alarm.label} · $daysText',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          icon: Icon(Icons.delete_outline_rounded, color: c.textSecondary),
          onPressed: () async {
            final list = AlarmCenter.customAlarms
                .where((a) => a.id != alarm.id)
                .toList();
            await AlarmCenter.saveCustomAlarms(list);
            await _changed();
          },
        ),
        Switch(
          value: alarm.on,
          onChanged: (v) async {
            final list = [
              for (final a in AlarmCenter.customAlarms)
                a.id == alarm.id ? a.copyWith(on: v) : a,
            ];
            await AlarmCenter.saveCustomAlarms(list);
            await _changed();
          },
        ),
      ],
    );
  }

  Future<void> _editCustom(CustomAlarm? existing) async {
    final c = AppTheme.of(context);
    final labelCtrl = TextEditingController(text: existing?.label ?? '');
    var time = TimeOfDay(
      hour: existing?.hour ?? 5,
      minute: existing?.minute ?? 0,
    );
    var days = [...?existing?.days];
    const dayNames = ['সোম', 'মঙ্গল', 'বুধ', 'বৃহঃ', 'শুক্র', 'শনি', 'রবি'];
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            20 + MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                existing == null ? 'নতুন অ্যালার্ম' : 'অ্যালার্ম বদলান',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: labelCtrl,
                style: TextStyle(color: c.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'নাম (যেমন: ফজরের জন্য ওঠা)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showTimePicker(
                    context: sheetContext,
                    initialTime: time,
                  );
                  if (picked != null) setSheet(() => time = picked);
                },
                icon: const Icon(Icons.schedule_rounded),
                label: Text(_time12(time.hour, time.minute)),
              ),
              const SizedBox(height: 12),
              Text(
                'কোন কোন দিন (না বাছলে প্রতিদিন)',
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(
                      label: Text(dayNames[d - 1]),
                      selected: days.contains(d),
                      onSelected: (v) => setSheet(() {
                        if (v) {
                          days.add(d);
                        } else {
                          days.remove(d);
                        }
                        days.sort();
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => Navigator.pop(sheetContext, true),
                child: const Text('Save করুন'),
              ),
            ],
          ),
        ),
      ),
    );
    if (saved != true) return;
    final alarm = CustomAlarm(
      id: existing?.id ??
          'a${DateTime.now().millisecondsSinceEpoch}',
      label: labelCtrl.text.trim().isEmpty
          ? 'অ্যালার্ম'
          : labelCtrl.text.trim(),
      hour: time.hour,
      minute: time.minute,
      days: days,
      on: existing?.on ?? true,
    );
    final list = [
      for (final a in AlarmCenter.customAlarms)
        if (a.id != alarm.id) a,
      alarm,
    ];
    await AlarmCenter.saveCustomAlarms(list);
    await _changed();
  }

  // ─── ঘুমের হিসাব ট্যাব ─────────────────────────────────────────────
  List<Widget> _sleepTab(AppColors c) {
    final accent = c.dot ? DotPalette.accent : c.primary;
    final today = DateTime.now();
    final week = AlarmCenter.lastWeek(today);
    final logged = week.where((e) => e.entry != null).toList();
    final avg = logged.isEmpty
        ? 0
        : logged.fold<int>(0, (s, e) => s + e.entry!.minutes) ~/
              logged.length;
    final lastNight = AlarmCenter.sleepOn(today);
    final goal = AlarmCenter.sleepGoalMinutes;
    // আজ রাতে ১০টা/১১টা/১২টায় ঘুমালে ফজরের আগে কত ঘণ্টা।
    final bedOptions = [22, 23, 0];
    return [
      _card(
        c,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'গত রাতের ঘুম',
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              lastNight == null ? 'লেখা হয়নি' : _dur(lastNight.minutes),
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            if (lastNight != null)
              Text(
                lastNight.source == 'estimate'
                    ? 'অনুমান করে লেখা'
                    : 'নিজে লিখেছেন',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _logSleep(),
              icon: const Icon(Icons.bedtime_rounded),
              label: const Text('গত রাতের ঘুম লিখুন'),
            ),
          ],
        ),
      ),
      _section(c, 'সপ্তাহের ঘুম'),
      _card(
        c,
        Column(
          children: [
            SizedBox(
              height: 204,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final day in week)
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            day.entry == null
                                ? '—'
                                : '${(day.entry!.minutes / 60).toStringAsFixed(1)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          _DotColumn(
                            fraction: day.entry == null
                                ? 0
                                : (day.entry!.minutes / 600).clamp(0.0, 1.0),
                            color: day.date.day == today.day &&
                                    day.date.month == today.month
                                ? accent
                                : (c.dot
                                      ? DotPalette.textSecondary
                                      : c.secondary),
                            dim: c.dot ? DotPalette.dim : c.textSecondary,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            const [
                              'সোম',
                              'মঙ্গল',
                              'বুধ',
                              'বৃহঃ',
                              'শুক্র',
                              'শনি',
                              'রবি',
                            ][day.date.weekday - 1],
                            style: TextStyle(
                              fontSize: 11,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 24),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                Text(
                  'গড়: ${avg == 0 ? '—' : _dur(avg)}',
                  style: TextStyle(color: c.textPrimary),
                ),
                Text(
                  'লক্ষ্য: ${_dur(goal)}',
                  style: TextStyle(color: c.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (final g in const [360, 420, 480])
                  ChoiceChip(
                    label: Text(_dur(g)),
                    selected: goal == g,
                    onSelected: (_) async {
                      await AlarmCenter.setSleepGoal(g);
                      if (mounted) setState(() {});
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
      _section(c, 'আজ রাতের পরামর্শ'),
      _card(
        c,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final hour in bedOptions)
              Builder(
                builder: (_) {
                  final bed = DateTime(
                    today.year,
                    today.month,
                    today.day + (hour == 0 ? 1 : 0),
                    hour,
                  );
                  final mins = AlarmCenter.sleepBeforeFajr(bed);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Text(
                          _time12(hour, 0),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'ঘুমালে ফজরের আগে ${_dur(mins)} ঘুম হবে',
                            style: TextStyle(color: c.textSecondary),
                          ),
                        ),
                        if (mins >= goal)
                          Icon(
                            Icons.check_circle_rounded,
                            color: accent,
                            size: 19,
                          ),
                      ],
                    ),
                  );
                },
              ),
            const SizedBox(height: 6),
            Text(
              'হিসাবটা ফজরের ওয়াক্ত ধরে; ঘুমের মান নিজে লিখলেই ঠিক থাকবে, '
              'অ্যাপ নিজে থেকে ঘুম মাপে না।',
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ],
        ),
      ),
    ];
  }

  Future<void> _logSleep() async {
    final c = AppTheme.of(context);
    var bed = const TimeOfDay(hour: 23, minute: 0);
    var wake = const TimeOfDay(hour: 5, minute: 0);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: c.cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'গত রাতের ঘুম',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: sheetContext,
                          initialTime: bed,
                        );
                        if (picked != null) setSheet(() => bed = picked);
                      },
                      child: Text(
                        'ঘুমিয়েছি ${_time12(bed.hour, bed.minute)}',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: sheetContext,
                          initialTime: wake,
                        );
                        if (picked != null) setSheet(() => wake = picked);
                      },
                      child: Text(
                        'উঠেছি ${_time12(wake.hour, wake.minute)}',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'মোট ${_dur(AlarmCenter.sleepMinutesBetween(bedHour: bed.hour, bedMinute: bed.minute, wakeHour: wake.hour, wakeMinute: wake.minute))}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(sheetContext, true),
                child: const Text('Save করুন'),
              ),
            ],
          ),
        ),
      ),
    );
    if (saved != true) return;
    await AlarmCenter.logSleep(
      DateTime.now(),
      minutes: AlarmCenter.sleepMinutesBetween(
        bedHour: bed.hour,
        bedMinute: bed.minute,
        wakeHour: wake.hour,
        wakeMinute: wake.minute,
      ),
    );
    if (mounted) setState(() {});
  }
}

/// বিন্দুর আংটি (সাজ), মাঝে পরিষ্কার সংখ্যা।
class _DotRing extends StatelessWidget {
  final double progress;
  final Color color;
  final Color dim;
  final Widget child;
  const _DotRing({
    required this.progress,
    required this.color,
    required this.dim,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: const Size(104, 104),
        painter: _DotRingPainter(progress, color, dim),
        child: SizedBox(
          width: 104,
          height: 104,
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _DotRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color dim;
  const _DotRingPainter(this.progress, this.color, this.dim);

  @override
  void paint(Canvas canvas, Size size) {
    const total = 48;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 6;
    final lit = (progress.clamp(0.0, 1.0) * total).round();
    final litPoints = <Offset>[];
    final dimPoints = <Offset>[];
    for (var i = 0; i < total; i++) {
      final angle = -math.pi / 2 + i * 2 * math.pi / total;
      final p = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      (i < lit ? litPoints : dimPoints).add(p);
    }
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5;
    paint.color = dim;
    canvas.drawPoints(ui.PointMode.points, dimPoints, paint);
    paint.color = color;
    canvas.drawPoints(ui.PointMode.points, litPoints, paint);
  }

  @override
  bool shouldRepaint(_DotRingPainter old) =>
      old.progress != progress || old.color != color || old.dim != dim;
}

/// বিন্দু স্তম্ভ (ঘুমের graph)।
class _DotColumn extends StatelessWidget {
  final double fraction;
  final Color color;
  final Color dim;
  const _DotColumn({
    required this.fraction,
    required this.color,
    required this.dim,
  });

  @override
  Widget build(BuildContext context) {
    const total = 12;
    final lit = (fraction.clamp(0.0, 1.0) * total).round();
    return Column(
      children: [
        for (var i = total - 1; i >= 0; i--)
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.symmetric(vertical: 1.2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < lit ? color : dim.withValues(alpha: 0.45),
            ),
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:lifeos/features/life_tools/life_tools_notifications.dart';
import 'package:lifeos/features/life_tools/life_tools_store.dart';
import 'package:lifeos/features/life_tools/life_tools_ui.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:hive_flutter/hive_flutter.dart';

String _fmtDate(DateTime d) =>
    '${LifeTools.bnNum(d.day)}/${LifeTools.bnNum(d.month)}/${LifeTools.bnNum(d.year)}';

Future<DateTime?> _pickDate(BuildContext context, {DateTime? initial}) {
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: initial ?? now,
    firstDate: DateTime(now.year - 5),
    lastDate: DateTime(now.year + 30),
  );
}

// ─── ওষুধ ও পানি ────────────────────────────────────────────────────────

class MedicineWaterScreen extends StatefulWidget {
  const MedicineWaterScreen({super.key});

  @override
  State<MedicineWaterScreen> createState() => _MedicineWaterScreenState();
}

class _MedicineWaterScreenState extends State<MedicineWaterScreen> {
  List<Map<String, dynamic>> get _meds => LifeTools.listOf('medicines');
  Map<String, dynamic> get _water => LifeTools.mapOf('water');

  int get _waterToday {
    final log = _water['log'];
    if (log is Map) {
      return (log[LifeTools.dayKey(DateTime.now())] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  int get _waterGoal => (_water['goal'] as num?)?.toInt() ?? 8;

  Future<void> _saveMeds(List<Map<String, dynamic>> meds) async {
    await LifeTools.saveList('medicines', meds);
    await LifeToolsNotifications.rescheduleAll();
    if (mounted) setState(() {});
  }

  Future<void> _addMedicine() async {
    final name = TextEditingController();
    final dose = TextEditingController();
    final times = TextEditingController(text: '08:00, 21:00');
    final ok = await showToolSheet(
      context,
      title: 'ওষুধ যোগ করো',
      fields: [
        TextField(controller: name, decoration: toolField('ওষুধের নাম')),
        const SizedBox(height: 10),
        TextField(
          controller: dose,
          decoration: toolField('পরিমাণ', hint: 'যেমন: ১টা, খাবারের পর'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: times,
          decoration: toolField(
            'সময় (কমা দিয়ে)',
            hint: '08:00, 14:00, 21:00',
          ),
        ),
      ],
    );
    if (!ok || name.text.trim().isEmpty) return;
    final parsed = times.text
        .split(',')
        .map((t) => t.trim())
        .where((t) => RegExp(r'^\d{1,2}:\d{2}$').hasMatch(t))
        .toList();
    await _saveMeds([
      ..._meds,
      {
        'id': LifeTools.newId(),
        'name': name.text.trim(),
        'dose': dose.text.trim(),
        'times': parsed.isEmpty ? ['09:00'] : parsed,
        'enabled': true,
        'taken': <String, dynamic>{},
      },
    ]);
  }

  Future<void> _toggleTaken(Map<String, dynamic> med, String time) async {
    final meds = _meds;
    final today = LifeTools.dayKey(DateTime.now());
    for (final m in meds) {
      if (m['id'] != med['id']) continue;
      final taken = m['taken'] is Map
          ? Map<String, dynamic>.from(m['taken'] as Map)
          : <String, dynamic>{};
      final dayList = (taken[today] as List? ?? const [])
          .map((e) => '$e')
          .toList();
      if (dayList.contains(time)) {
        dayList.remove(time);
      } else {
        dayList.add(time);
      }
      taken[today] = dayList;
      m['taken'] = taken;
    }
    await LifeTools.saveList('medicines', meds);
    if (mounted) setState(() {});
  }

  Future<void> _setWater(int glasses) async {
    final water = _water;
    final log = water['log'] is Map
        ? Map<String, dynamic>.from(water['log'] as Map)
        : <String, dynamic>{};
    log[LifeTools.dayKey(DateTime.now())] = glasses.clamp(0, 30);
    water['log'] = log;
    await LifeTools.saveMap('water', water);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final today = LifeTools.dayKey(DateTime.now());
    return LifeToolScaffold(
      title: 'ওষুধ ও পানি',
      subtitle: 'সময়মতো reminder, খেলে টিক দাও',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addMedicine,
        icon: const Icon(Icons.add_rounded),
        label: const Text('ওষুধ'),
      ),
      children: [
        ToolCard(
          accent: c.secondary,
          order: 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.water_drop_rounded, color: c.secondary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'আজ পানি ${LifeTools.bnNum(_waterToday)}/${LifeTools.bnNum(_waterGoal)} গ্লাস',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _setWater(_waterToday - 1),
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                  ),
                  IconButton(
                    onPressed: () => _setWater(_waterToday + 1),
                    icon: Icon(Icons.add_circle_rounded, color: c.secondary),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  for (var i = 0; i < _waterGoal; i++)
                    Icon(
                      Icons.local_drink_rounded,
                      size: 22,
                      color: i < _waterToday
                          ? c.secondary
                          : c.textSecondary.withValues(alpha: 0.3),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('পানির reminder (দিনে ৪ বার)'),
                value: _water['reminder'] == true,
                onChanged: (v) async {
                  final water = _water;
                  water['reminder'] = v;
                  await LifeTools.saveMap('water', water);
                  await LifeToolsNotifications.rescheduleAll();
                  if (mounted) setState(() {});
                },
              ),
              Row(
                children: [
                  const Text('দৈনিক লক্ষ্য:'),
                  const SizedBox(width: 8),
                  for (final g in [6, 8, 10, 12])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(LifeTools.bnNum(g)),
                        selected: _waterGoal == g,
                        onSelected: (_) async {
                          final water = _water;
                          water['goal'] = g;
                          await LifeTools.saveMap('water', water);
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'ওষুধ',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: c.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        if (_meds.isEmpty)
          const ToolEmpty('কোনো ওষুধ যোগ করা হয়নি। নিচের বোতামে যোগ করো।'),
        for (var i = 0; i < _meds.length; i++) ...[
          ToolCard(
            accent: c.income,
            order: i + 1,
            onLongPress: () async {
              if (await confirmDelete(context, '${_meds[i]['name']}')) {
                final meds = _meds..removeAt(i);
                await _saveMeds(meds);
              }
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.medication_rounded, color: c.income, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_meds[i]['name']}${(_meds[i]['dose'] as String? ?? '').isEmpty ? '' : ' · ${_meds[i]['dose']}'}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    Switch(
                      value: _meds[i]['enabled'] != false,
                      onChanged: (v) async {
                        final meds = _meds;
                        meds[i]['enabled'] = v;
                        await _saveMeds(meds);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final t in (_meds[i]['times'] as List? ?? const []))
                      FilterChip(
                        label: Text(
                          '${LifeTools.bnNum('$t')} ${((_meds[i]['taken'] as Map?)?[today] as List? ?? const []).contains('$t') ? '✓ খেয়েছি' : ''}',
                        ),
                        selected:
                            ((_meds[i]['taken'] as Map?)?[today] as List? ??
                                    const [])
                                .contains('$t'),
                        onSelected: (_) => _toggleTaken(_meds[i], '$t'),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'চেপে ধরলে মুছা যাবে',
                  style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

// ─── জন্মদিন / বিশেষ দিন ────────────────────────────────────────────────

class BirthdaysScreen extends StatefulWidget {
  const BirthdaysScreen({super.key});

  @override
  State<BirthdaysScreen> createState() => _BirthdaysScreenState();
}

class _BirthdaysScreenState extends State<BirthdaysScreen> {
  Future<void> _add() async {
    final name = TextEditingController();
    final note = TextEditingController();
    DateTime? picked;
    var advance = 3;
    final ok = await showToolSheet(
      context,
      title: 'জন্মদিন / বিশেষ দিন যোগ করো',
      fields: [
        TextField(controller: name, decoration: toolField('কার / কিসের দিন?')),
        const SizedBox(height: 10),
        StatefulBuilder(
          builder: (ctx, setSheet) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await _pickDate(ctx);
                  if (d != null) setSheet(() => picked = d);
                },
                icon: const Icon(Icons.calendar_month_rounded),
                label: Text(
                  picked == null ? 'তারিখ বেছে নাও' : _fmtDate(picked!),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [
                  for (final a in [0, 1, 3, 7])
                    ChoiceChip(
                      label: Text(
                        a == 0 ? 'আগাম নয়' : '${LifeTools.bnNum(a)} দিন আগে',
                      ),
                      selected: advance == a,
                      onSelected: (_) => setSheet(() => advance = a),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: note,
          decoration: toolField('নোট (ইচ্ছা হলে)', hint: 'উপহারের আইডিয়া…'),
        ),
      ],
    );
    if (!ok || name.text.trim().isEmpty || picked == null) return;
    await LifeTools.saveList('birthdays', [
      ...LifeTools.listOf('birthdays'),
      {
        'id': LifeTools.newId(),
        'name': name.text.trim(),
        'month': picked!.month,
        'day': picked!.day,
        'year': picked!.year,
        'advanceDays': advance,
        'note': note.text.trim(),
      },
    ]);
    await LifeToolsNotifications.rescheduleAll();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final items = LifeTools.listOf('birthdays')
      ..sort((a, b) {
        final da = ReminderMath.nextBirthday(
          (a['month'] as num).toInt(),
          (a['day'] as num).toInt(),
        ).daysLeft;
        final db = ReminderMath.nextBirthday(
          (b['month'] as num).toInt(),
          (b['day'] as num).toInt(),
        ).daysLeft;
        return da.compareTo(db);
      });
    return LifeToolScaffold(
      title: 'জন্মদিন ও বিশেষ দিন',
      subtitle: 'আগাম জানানো হবে, ভুলবে না',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: const Text('যোগ করো'),
      ),
      children: [
        if (items.isEmpty) const ToolEmpty('কোনো তারিখ যোগ করা হয়নি।'),
        for (var i = 0; i < items.length; i++) ...[
          Builder(
            builder: (context) {
              final b = items[i];
              final next = ReminderMath.nextBirthday(
                (b['month'] as num).toInt(),
                (b['day'] as num).toInt(),
              );
              final year = (b['year'] as num?)?.toInt();
              final age = year == null ? null : next.date.year - year;
              return ToolCard(
                accent: c.mediumPriority,
                order: i,
                onLongPress: () async {
                  if (await confirmDelete(context, '${b['name']}')) {
                    final all = LifeTools.listOf('birthdays')
                      ..removeWhere((e) => e['id'] == b['id']);
                    await LifeTools.saveList('birthdays', all);
                    await LifeToolsNotifications.rescheduleAll();
                    if (mounted) setState(() {});
                  }
                },
                child: Row(
                  children: [
                    Icon(Icons.cake_rounded, color: c.mediumPriority, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${b['name']}${age != null && age > 0 ? ' · ${LifeTools.bnNum(age)} বছর পূর্ণ হবে' : ''}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            '${_fmtDate(next.date)}${(b['note'] as String? ?? '').isEmpty ? '' : ' · ${b['note']}'}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Chip(
                      label: Text(
                        next.daysLeft == 0
                            ? 'আজ!'
                            : '${LifeTools.bnNum(next.daysLeft)} দিন বাকি',
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

// ─── Subscription ───────────────────────────────────────────────────────

class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  Future<void> _add() async {
    final name = TextEditingController();
    final amount = TextEditingController();
    var cycle = 'monthly';
    DateTime? last;
    final ok = await showToolSheet(
      context,
      title: 'Subscription যোগ করো',
      fields: [
        TextField(
          controller: name,
          decoration: toolField('নাম', hint: 'Netflix, Spotify…'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: toolField('টাকা'),
        ),
        const SizedBox(height: 10),
        StatefulBuilder(
          builder: (ctx, setSheet) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  for (final (value, label) in const [
                    ('weekly', 'সাপ্তাহিক'),
                    ('monthly', 'মাসিক'),
                    ('yearly', 'বার্ষিক'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: cycle == value,
                      onSelected: (_) => setSheet(() => cycle = value),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await _pickDate(ctx);
                  if (d != null) setSheet(() => last = d);
                },
                icon: const Icon(Icons.calendar_month_rounded),
                label: Text(
                  last == null
                      ? 'শেষ নবায়নের তারিখ'
                      : 'শেষ নবায়ন ${_fmtDate(last!)}',
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final amt = double.tryParse(amount.text.trim());
    if (!ok || name.text.trim().isEmpty || amt == null || last == null) return;
    await LifeTools.saveList('subscriptions', [
      ...LifeTools.listOf('subscriptions'),
      {
        'id': LifeTools.newId(),
        'name': name.text.trim(),
        'amount': amt,
        'cycle': cycle,
        'lastRenewal': last!.toIso8601String(),
        'enabled': true,
      },
    ]);
    await LifeToolsNotifications.rescheduleAll();
    if (mounted) setState(() {});
  }

  Future<void> _markPaid(Map<String, dynamic> sub) async {
    final all = LifeTools.listOf('subscriptions');
    for (final s in all) {
      if (s['id'] == sub['id']) {
        s['lastRenewal'] = DateTime.now().toIso8601String();
      }
    }
    await LifeTools.saveList('subscriptions', all);
    // অর্থের সঙ্গে যোগ: খরচ হিসেবে লিখে রাখো।
    if (Hive.isBoxOpen('expenses')) {
      await Hive.box<Expense>('expenses').add(
        Expense(
          id: LifeTools.newId(),
          title: '${sub['name']} subscription',
          amount: (sub['amount'] as num?)?.toDouble() ?? 0,
          category: 'other',
          date: DateTime.now(),
          note: 'Subscription নবায়ন',
        ),
      );
    }
    await LifeToolsNotifications.rescheduleAll();
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('নবায়ন লেখা হয়েছে, খরচেও যোগ হয়েছে')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final items = LifeTools.listOf('subscriptions');
    final monthly = items
        .where((s) => s['enabled'] != false)
        .fold<double>(
          0,
          (sum, s) =>
              sum +
              ReminderMath.monthlyCost(
                (s['amount'] as num?)?.toDouble() ?? 0,
                '${s['cycle'] ?? 'monthly'}',
              ),
        );
    return LifeToolScaffold(
      title: 'Subscription হিসাব',
      subtitle:
          'মাসে প্রায় ${LifeTools.bnNum(monthly.toStringAsFixed(0))} টাকা · বছরে ${LifeTools.bnNum((monthly * 12).toStringAsFixed(0))} টাকা',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: const Text('যোগ করো'),
      ),
      children: [
        if (items.isEmpty) const ToolEmpty('কোনো subscription যোগ করা হয়নি।'),
        for (var i = 0; i < items.length; i++) ...[
          Builder(
            builder: (context) {
              final s = items[i];
              final last = DateTime.tryParse('${s['lastRenewal'] ?? ''}');
              final next = last == null
                  ? null
                  : ReminderMath.nextRenewal(
                      last,
                      '${s['cycle'] ?? 'monthly'}',
                    );
              final daysLeft = next
                  ?.difference(
                    DateTime(
                      DateTime.now().year,
                      DateTime.now().month,
                      DateTime.now().day,
                    ),
                  )
                  .inDays;
              return ToolCard(
                accent: c.secondary,
                order: i,
                onLongPress: () async {
                  if (await confirmDelete(context, '${s['name']}')) {
                    final all = LifeTools.listOf('subscriptions')
                      ..removeWhere((e) => e['id'] == s['id']);
                    await LifeTools.saveList('subscriptions', all);
                    await LifeToolsNotifications.rescheduleAll();
                    if (mounted) setState(() {});
                  }
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.subscriptions_rounded,
                          color: c.secondary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${s['name']} · ${LifeTools.bnNum(((s['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(0))} টাকা',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        Switch(
                          value: s['enabled'] != false,
                          onChanged: (v) async {
                            final all = LifeTools.listOf('subscriptions');
                            for (final e in all) {
                              if (e['id'] == s['id']) e['enabled'] = v;
                            }
                            await LifeTools.saveList('subscriptions', all);
                            await LifeToolsNotifications.rescheduleAll();
                            if (mounted) setState(() {});
                          },
                        ),
                      ],
                    ),
                    Text(
                      next == null
                          ? ''
                          : 'পরের নবায়ন ${_fmtDate(next)}${daysLeft != null ? ' · ${LifeTools.bnNum(daysLeft)} দিন বাকি' : ''}',
                      style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => _markPaid(s),
                        icon: const Icon(Icons.check_rounded, size: 16),
                        label: const Text('নবায়ন হয়েছে'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

// ─── সঞ্চয়ের লক্ষ্য ─────────────────────────────────────────────────────

class SavingsScreen extends StatefulWidget {
  const SavingsScreen({super.key});

  @override
  State<SavingsScreen> createState() => _SavingsScreenState();
}

class _SavingsScreenState extends State<SavingsScreen> {
  Future<void> _add() async {
    final name = TextEditingController();
    final target = TextEditingController();
    final saved = TextEditingController(text: '0');
    DateTime? deadline;
    final ok = await showToolSheet(
      context,
      title: 'সঞ্চয়ের লক্ষ্য বানাও',
      fields: [
        TextField(
          controller: name,
          decoration: toolField('কিসের জন্য?', hint: 'নতুন ফোন, হজ, বই…'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: target,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: toolField('লক্ষ্য (টাকা)'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: saved,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: toolField('ইতিমধ্যে জমা (টাকা)'),
        ),
        const SizedBox(height: 10),
        StatefulBuilder(
          builder: (ctx, setSheet) => OutlinedButton.icon(
            onPressed: () async {
              final d = await _pickDate(ctx);
              if (d != null) setSheet(() => deadline = d);
            },
            icon: const Icon(Icons.calendar_month_rounded),
            label: Text(
              deadline == null
                  ? 'কবে নাগাদ চাই?'
                  : 'শেষ তারিখ ${_fmtDate(deadline!)}',
            ),
          ),
        ),
      ],
    );
    final targetAmt = double.tryParse(target.text.trim());
    if (!ok ||
        name.text.trim().isEmpty ||
        targetAmt == null ||
        deadline == null) {
      return;
    }
    await LifeTools.saveList('savings_goals', [
      ...LifeTools.listOf('savings_goals'),
      {
        'id': LifeTools.newId(),
        'name': name.text.trim(),
        'target': targetAmt,
        'saved': double.tryParse(saved.text.trim()) ?? 0,
        'deadline': deadline!.toIso8601String(),
        'deposits': <dynamic>[],
      },
    ]);
    if (mounted) setState(() {});
  }

  Future<void> _deposit(Map<String, dynamic> goal) async {
    final amount = TextEditingController();
    final ok = await showToolSheet(
      context,
      title: '${goal['name']} — জমা দাও',
      saveLabel: 'জমা করো',
      fields: [
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: toolField('টাকা'),
        ),
      ],
    );
    final amt = double.tryParse(amount.text.trim());
    if (!ok || amt == null || amt == 0) return;
    final all = LifeTools.listOf('savings_goals');
    for (final g in all) {
      if (g['id'] == goal['id']) {
        g['saved'] = ((g['saved'] as num?)?.toDouble() ?? 0) + amt;
        final deposits = (g['deposits'] as List? ?? const []).toList();
        deposits.add({'amount': amt, 'at': DateTime.now().toIso8601String()});
        g['deposits'] = deposits;
      }
    }
    await LifeTools.saveList('savings_goals', all);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final goals = LifeTools.listOf('savings_goals');
    return LifeToolScaffold(
      title: 'সঞ্চয়ের লক্ষ্য',
      subtitle: 'অল্প অল্প করে বড় লক্ষ্য',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: const Text('লক্ষ্য'),
      ),
      children: [
        if (goals.isEmpty) const ToolEmpty('কোনো লক্ষ্য বানানো হয়নি।'),
        for (var i = 0; i < goals.length; i++) ...[
          Builder(
            builder: (context) {
              final g = goals[i];
              final saved = (g['saved'] as num?)?.toDouble() ?? 0;
              final target = (g['target'] as num?)?.toDouble() ?? 0;
              final deadline =
                  DateTime.tryParse('${g['deadline'] ?? ''}') ?? DateTime.now();
              final need = SavingsMath.needed(
                saved: saved,
                target: target,
                deadline: deadline,
              );
              final progress = SavingsMath.progress(saved, target);
              return ToolCard(
                accent: c.income,
                order: i,
                onTap: () => _deposit(g),
                onLongPress: () async {
                  if (await confirmDelete(context, '${g['name']}')) {
                    final all = LifeTools.listOf('savings_goals')
                      ..removeWhere((e) => e['id'] == g['id']);
                    await LifeTools.saveList('savings_goals', all);
                    if (mounted) setState(() {});
                  }
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.savings_rounded, color: c.income, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${g['name']}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${LifeTools.bnNum((progress * 100).toStringAsFixed(0))}%',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: c.income,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        color: c.income,
                        backgroundColor: c.textSecondary.withValues(alpha: 0.2),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'জমা ${LifeTools.bnNum(saved.toStringAsFixed(0))} / ${LifeTools.bnNum(target.toStringAsFixed(0))} টাকা · শেষ ${_fmtDate(deadline)}',
                      style: TextStyle(fontSize: 12, color: c.textPrimary),
                    ),
                    Text(
                      progress >= 1
                          ? '🎉 লক্ষ্য পূরণ হয়েছে!'
                          : 'প্রতিদিন ${LifeTools.bnNum(need.perDay.toStringAsFixed(0))} · সপ্তাহে ${LifeTools.bnNum(need.perWeek.toStringAsFixed(0))} · মাসে ${LifeTools.bnNum(need.perMonth.toStringAsFixed(0))} টাকা জমালেই হবে',
                      style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'কার্ডে চাপলে জমা দেওয়া যাবে',
                      style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

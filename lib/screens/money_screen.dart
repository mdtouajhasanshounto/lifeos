import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/services/ai_enhancer.dart';
import 'package:lifeos/services/command_parser.dart';
import 'package:lifeos/services/money_intel.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/multi_box_listenable.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/money_tree.dart';
import 'package:lifeos/screens/debts_screen.dart';
import 'package:lifeos/screens/timeline_screen.dart';
import 'package:lifeos/screens/bazar_screen.dart';
import 'package:lifeos/services/bazar.dart';
import 'package:lifeos/services/debt_store.dart';
import 'package:lifeos/services/money_quick_parse.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';

class MoneyScreen extends StatefulWidget {
  const MoneyScreen({super.key});

  @override
  State<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends State<MoneyScreen> {
  static final DateFormat _txTime = DateFormat('MMM d • hh:mm a');
  static final DateFormat _timeOnly = DateFormat('hh:mm a');
  static final DateFormat _dayMonth = DateFormat('d MMMM');
  static final DateFormat _dM = DateFormat('d MMM');
  static final DateFormat _dMy = DateFormat('d MMM yyyy');

  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String? _filterCat;
  int _tab = 0;
  final _quickCtrl = TextEditingController();

  static const _tabs = [
    ('সারাংশ', Icons.dashboard_rounded),
    ('দেনা-পাওনা', Icons.balance_rounded),
    ('Tree view', Icons.account_tree_rounded),
    ('বাজার', Icons.shopping_cart_rounded),
    ('বাজেট', Icons.track_changes_rounded),
    ('Timeline', Icons.timeline_rounded),
    ('হিসাব', Icons.analytics_rounded),
  ];

  @override
  void dispose() {
    _quickCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Text(
                    'অর্থ',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(
                      () => _month = MoneyIntel.addMonth(_month, -1),
                    ),
                    icon: Icon(
                      Icons.chevron_left_rounded,
                      color: c.textSecondary,
                    ),
                  ),
                  Flexible(
                    child: Text(
                      MoneyIntel.bnMonthYear(_month),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: MoneyIntel.sameMonth(_month, DateTime.now())
                        ? null
                        : () => setState(
                            () => _month = MoneyIntel.addMonth(_month, 1),
                          ),
                    icon: Icon(
                      Icons.chevron_right_rounded,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 2),
                  IconButton.filled(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _openExpenseSheet(context, c),
                    style: IconButton.styleFrom(backgroundColor: c.primary),
                    icon: const Icon(Icons.add_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            _tabChips(c),
            const SizedBox(height: 6),
            Expanded(child: _tabBody(context, c)),
          ],
        ),
      ),
    );
  }

  Widget _tabChips(AppColors c) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _tabs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final sel = _tab == i;
          return ChoiceChip(
            avatar: Icon(
              _tabs[i].$2,
              size: 15,
              color: sel ? Colors.white : c.textSecondary,
            ),
            label: Text(_tabs[i].$1),
            selected: sel,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            selectedColor: c.primary,
            backgroundColor: c.cardColor.withValues(alpha: 0.55),
            side: BorderSide(
              color: Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.12),
            ),
            labelStyle: TextStyle(
              fontSize: 12,
              fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
              color: sel ? Colors.white : c.textSecondary,
            ),
            onSelected: (_) => setState(() => _tab = i),
          );
        },
      ),
    );
  }

  Widget _tabBody(BuildContext context, AppColors c) {
    // প্রতিটা অংশ একই পর্দায় — কোনো feature বাদ নয়।
    switch (_tab) {
      case 1:
        return const DebtsScreen(embedded: true);
      case 2:
        return ValueListenableBuilder(
          valueListenable: Hive.box<Expense>('expenses').listenable(),
          builder: (context, Box<Expense> box, _) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            physics: const BouncingScrollPhysics(),
            children: [MoneyTreeView(box: box, month: _month, c: c)],
          ),
        );
      case 3:
        // বাজার এক জায়গায়: তালিকা, পণ্য/দামের ইতিহাস, স্টক।
        return const BazarHomeScreen(embedded: true);
      case 5:
        return const TimelineScreen(embedded: true);
      default:
        // সারাংশে দেনা (debts), বাজার (bazar) ও বাজেট
        // (money_settings)-ও থাকে — সব শুনতে হবে।
        return MultiBoxListenable(
          listenables: [
            Hive.box<Expense>('expenses').listenable(),
            if (Hive.isBoxOpen('debts')) Hive.box('debts').listenable(),
            if (Hive.isBoxOpen('bazar')) Hive.box('bazar').listenable(),
            if (Hive.isBoxOpen('money_settings'))
              Hive.box('money_settings').listenable(),
          ],
          builder: (context) =>
              _buildBody(context, c, Hive.box<Expense>('expenses')),
        );
    }
  }

  Widget _buildBody(BuildContext context, AppColors c, Box<Expense> box) {
    final now = DateTime.now();
    final isCur = MoneyIntel.sameMonth(_month, now);
    final monthExps = MoneyIntel.inMonth(box, _month);
    final spend = MoneyIntel.spendOf(monthExps);
    final income = MoneyIntel.incomeOf(monthExps);
    final prev = MoneyIntel.inMonth(box, MoneyIntel.addMonth(_month, -1));
    final delta = MoneyIntel.monthDelta(spend, MoneyIntel.spendOf(prev));
    final anomalies = MoneyIntel.anomalyToday(box);

    // বাজেট tab: শুধু বাজেট কার্ড, বড় করে।
    if (_tab == 4) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        physics: const BouncingScrollPhysics(),
        children: [
          RepaintBoundary(child: _budgetCard(c, box)),
          const SizedBox(height: 12),
          RepaintBoundary(child: _categoryCard(c, box, monthExps, now)),
        ],
      );
    }

    // হিসাব tab: graph, calendar, category, recurring, অস্বাভাবিক খরচ।
    if (_tab == 6) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        physics: const BouncingScrollPhysics(),
        children: [
          RepaintBoundary(child: _quickStats(c, box, now)),
          if (anomalies.unusual) ...[
            const SizedBox(height: 12),
            RepaintBoundary(child: _anomalyCard(c, box, anomalies)),
          ],
          const SizedBox(height: 12),
          RepaintBoundary(child: _barCard(c, box)),
          const SizedBox(height: 12),
          RepaintBoundary(child: _calendarCard(c, box)),
          const SizedBox(height: 12),
          RepaintBoundary(child: _categoryCard(c, box, monthExps, now)),
          if (MoneyIntel.recurring(box).isNotEmpty) ...[
            const SizedBox(height: 12),
            RepaintBoundary(child: _recurringCard(c, box)),
          ],
        ],
      );
    }

    // সারাংশ tab।
    final sections = <Widget>[
      RepaintBoundary(child: _summaryCard(c, box, isCur, income, spend, delta)),
      const SizedBox(height: 10),
      RepaintBoundary(child: _quickAdd(c)),
      if (anomalies.unusual) ...[
        const SizedBox(height: 10),
        RepaintBoundary(child: _anomalyCard(c, box, anomalies)),
      ],
      const SizedBox(height: 10),
      RepaintBoundary(child: _categoryMini(c, monthExps)),
      const SizedBox(height: 10),
      RepaintBoundary(child: _miniRow(c)),
      const SizedBox(height: 16),
      _transactionsHeader(c, box, monthExps),
      const SizedBox(height: 8),
    ];

    if (monthExps.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        physics: const BouncingScrollPhysics(),
        children: [...sections, _emptyMonth(c)],
      );
    }

    final filtered =
        (_filterCat == null
                ? monthExps
                : monthExps.where((e) => e.category == _filterCat))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    if (filtered.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        physics: const BouncingScrollPhysics(),
        children: [
          ...sections,
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(child: Text('এই ক্যাটাগরিতে কিছু নেই')),
          ),
        ],
      );
    }

    final byDay = <DateTime, List<Expense>>{};
    for (final e in filtered) {
      final day = DateTime(e.date.year, e.date.month, e.date.day);
      (byDay[day] ??= []).add(e);
    }
    final flat = <Object>[];
    for (final day in byDay.keys) {
      flat.add(day);
      flat.addAll(byDay[day]!);
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      physics: const BouncingScrollPhysics(),
      itemCount: sections.length + flat.length,
      itemBuilder: (context, i) {
        if (i < sections.length) return sections[i];
        final obj = flat[i - sections.length];
        if (obj is DateTime)
          return RepaintBoundary(child: _dayNode(c, obj, byDay[obj]!));
        return RepaintBoundary(child: _buildExpenseCard(c, obj as Expense));
      },
    );
  }

  Widget _summaryCard(
    AppColors c,
    Box<Expense> box,
    bool isCur,
    double income,
    double spend,
    double? delta,
  ) {
    final settings = Hive.box('money_settings');
    final budgetTotal = MoneyIntel.budgets(settings).values
        .fold<double>(0, (x, y) => x + y);
    final remaining = income - spend;
    final today = MoneyIntel.daySpend(box, DateTime.now());
    // বাজেট থাকলে বাজেটের অগ্রগতি, না থাকলে আয়ের তুলনায় খরচ।
    final base = budgetTotal > 0 ? budgetTotal : income;
    final ratio = base > 0 ? (spend / base).clamp(0.0, 1.0) : 0.0;

    Widget badge(String label, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      borderRadius: BorderRadius.circular(12),
      accent: c.glow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.payments_rounded, size: 16, color: c.glow),
              const SizedBox(width: 6),
              Text(
                isCur
                    ? 'এই মাসে মোট খরচ'
                    : '${MoneyIntel.bnMonthYear(_month)}-এর মোট খরচ',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
              const Spacer(),
              if (delta != null)
                Text(
                  '${delta.abs().round()}% ${delta >= 0 ? 'বেশি' : 'কম'}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: delta >= 0 ? c.expense : c.income,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            MoneyIntel.fmt(spend),
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w900,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              badge('আয় ${MoneyIntel.fmt(income)}', c.income),
              badge(
                'বাকি ${MoneyIntel.fmt(remaining)}',
                remaining >= 0 ? c.glow : c.expense,
              ),
              badge('আজ ${MoneyIntel.fmt(today)}', c.secondary),
              if (budgetTotal > 0)
                badge('বাজেট ${MoneyIntel.fmt(budgetTotal)}', c.primary),
            ],
          ),
          if (base > 0) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                backgroundColor: c.textSecondary.withValues(alpha: 0.15),
                color: ratio >= 1
                    ? c.expense
                    : ratio >= 0.8
                    ? c.mediumPriority
                    : c.income,
                minHeight: 7,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              budgetTotal > 0
                  ? 'বাজেটের ${(ratio * 100).round()}% খরচ হয়েছে'
                  : 'আয়ের ${(ratio * 100).round()}% খরচ হয়েছে',
              style: TextStyle(fontSize: 11, color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  /// ঝটপট যোগ: "বাস ভাড়া ২০০" লিখলেই category বুঝে যোগ।
  Widget _quickAdd(AppColors c) {
    void submit() {
      final parsed = MoneyQuickParse.parse(_quickCtrl.text);
      if (parsed == null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('বুঝতে পারলাম না — যেমন লিখো: বাস ভাড়া ২০০'),
            ),
          );
        return;
      }
      Hive.box<Expense>('expenses').add(
        Expense(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          title: parsed.title,
          amount: parsed.amount,
          category: parsed.category,
          date: DateTime.now(),
        ),
      );
      _quickCtrl.clear();
      FocusScope.of(context).unfocus();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'যোগ হয়েছে: ${parsed.title} ${MoneyIntel.fmt(parsed.amount)} (${catOf(parsed.category).label})',
            ),
          ),
        );
    }

    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _quickCtrl,
            onSubmitted: (_) => submit(),
            style: TextStyle(color: c.textPrimary, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'খরচ যোগ করুন — "বাস ভাড়া ২০০"',
              hintStyle: TextStyle(color: c.textSecondary, fontSize: 12),
              prefixIcon: Icon(Icons.bolt_rounded, size: 18, color: c.glow),
              filled: true,
              fillColor: c.cardColor.withValues(alpha: 0.55),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.12),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.12),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          onPressed: submit,
          style: IconButton.styleFrom(backgroundColor: c.primary),
          icon: const Icon(Icons.add_rounded, color: Colors.white),
        ),
      ],
    );
  }

  /// Category ছোট কার্ড — চাপলে লেনদেন filter।
  Widget _categoryMini(AppColors c, List<Expense> monthExps) {
    final cats = MoneyIntel.categoryTotals(monthExps).take(6).toList();
    if (cats.isEmpty) {
      return SlimGlassCard(
        icon: Icons.pie_chart_rounded,
        title: 'কোন খাতে কত গেল',
        subtitle: 'এই মাসে এখনো খরচ নেই',
        accent: c.primary,
        decor: CardDecor.leaf,
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        mainAxisExtent: 56,
      ),
      itemCount: cats.length,
      itemBuilder: (context, i) {
        final ct = cats[i];
        final cat = catOf(ct.category);
        final sel = _filterCat == ct.category;
        return SlimGlassCard(
          icon: cat.icon,
          title: cat.label,
          subtitle: MoneyIntel.fmt(ct.total),
          accent: sel ? c.glow : c.primary,
          decor: CardDecor.values[i % CardDecor.values.length],
          order: i,
          onTap: () => setState(() => _filterCat = sel ? null : ct.category),
        );
      },
    );
  }

  /// দেনা-পাওনা ও বাজার ছোট কার্ড — চাপলে সেই tab।
  Widget _miniRow(AppColors c) {
    final debts = DebtStore.all().where((d) => !d.settled).toList();
    final lent = debts.where((d) => d.isLent).fold(0.0, (s, d) => s + d.amount);
    final borrowed = debts
        .where((d) => !d.isLent)
        .fold(0.0, (s, d) => s + d.amount);
    final shop = BazarStore.lists().fold(
      0,
      (sum, l) => sum + l.items.where((i) => !i.bought).length,
    );
    return Row(
      children: [
        Expanded(
          child: SlimGlassCard(
            icon: Icons.balance_rounded,
            title: 'দেনা-পাওনা',
            subtitle: debts.isEmpty
                ? 'কোনো হিসাব নেই'
                : 'পাওনা ${MoneyIntel.fmt(lent)} · দেনা ${MoneyIntel.fmt(borrowed)}',
            accent: c.income,
            decor: CardDecor.flower,
            onTap: () => setState(() => _tab = 1),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SlimGlassCard(
            icon: Icons.shopping_cart_rounded,
            title: 'বাজার তালিকা',
            subtitle: shop == 0 ? 'তালিকা খালি' : '$shopটি বাকি',
            accent: c.secondary,
            decor: CardDecor.butterfly,
            order: 1,
            onTap: () => setState(() => _tab = 3),
          ),
        ),
      ],
    );
  }

  Widget _quickStats(AppColors c, Box<Expense> box, DateTime now) {
    final today = MoneyIntel.daySpend(box, now);
    final week = MoneyIntel.weekSpend(box, now);
    final monthSpend = MoneyIntel.spendOf(MoneyIntel.inMonth(box, now));
    final day = now.day;
    final avg = monthSpend / (day > 0 ? day : 1);

    return GlassCard(
      padding: const EdgeInsets.all(16),
      borderRadius: BorderRadius.circular(12),
      child: Row(
        children: [
          _stat(c, 'আজ', today),
          _stat(c, 'এই সপ্তাহ', week),
          _stat(c, 'এই মাস', monthSpend),
          _stat(c, 'গড়/দিন', avg),
        ],
      ),
    );
  }

  Widget _stat(AppColors c, String label, double v) {
    return Expanded(
      child: Column(
        children: [
          Text(
            MoneyIntel.fmt(v),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 11, color: c.textSecondary)),
        ],
      ),
    );
  }

  Widget _anomalyCard(
    AppColors c,
    Box<Expense> box,
    ({double today, double avg, bool unusual, double high}) a,
  ) {
    final settings = Hive.box('money_settings');
    final note = settings.get('anomaly_note') as String? ?? '';
    return GlassCard(
      padding: const EdgeInsets.all(16),
      borderRadius: BorderRadius.circular(12),
      accent: c.expense,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.expense.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.warning_amber_rounded, color: c.expense),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'অস্বাভাবিক খরচ ⚠️',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: c.expense,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'আজ ${MoneyIntel.fmt(a.today)} — গড়ে ${MoneyIntel.fmt(a.avg)}\n(+${MoneyIntel.fmt(a.today - a.avg)})',
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
                if (note.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '📝 $note',
                    style: TextStyle(fontSize: 12, color: c.textPrimary),
                  ),
                ],
              ],
            ),
          ),
          TextButton(
            onPressed: () => _editAnomalyNote(c, note),
            child: const Text('কারণ...'),
          ),
        ],
      ),
    );
  }

  void _editAnomalyNote(AppColors c, String current) {
    final ctrl = TextEditingController(text: current);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'কেন বেশি খরচ?',
          style: TextStyle(fontSize: 16, color: c.textPrimary),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: TextStyle(color: c.textPrimary),
          decoration: InputDecoration(
            hintText: 'যেমন: নতুন হেডফোন',
            hintStyle: TextStyle(color: c.textSecondary),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('বাতিল'),
          ),
          FilledButton(
            onPressed: () {
              Hive.box('money_settings').put('anomaly_note', ctrl.text.trim());
              setState(() {});
              Navigator.pop(ctx);
            },
            child: const Text('সংরক্ষণ'),
          ),
        ],
      ),
    );
  }

  Widget _barCard(AppColors c, Box<Expense> box) {
    final series = MoneyIntel.lastNDays(box, 30);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '📈 গত ৩০ দিন',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                'মোট ${MoneyIntel.fmt(series.fold(0.0, (s, e) => s + e.total))}',
                style: TextStyle(fontSize: 11, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 90,
            child: CustomPaint(
              size: Size(double.infinity, 90),
              painter: _BarChartPainter(
                values: [for (final e in series) e.total],
                bar: c.primary,
                empty: c.textSecondary.withValues(alpha: 0.18),
                todayIndex: series.length - 1,
                todayColor: c.expense,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _calendarCard(AppColors c, Box<Expense> box) {
    final now = DateTime.now();
    final first = DateTime(_month.year, _month.month, 1);
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final offset = first.weekday - 1;
    final spends = MoneyIntel.monthDaySpends(box, _month);
    double maxSpend = 1;
    for (final s in spends) {
      if (s > maxSpend) maxSpend = s;
    }

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '📅 মাসের মানচিত্র',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                'কম → বেশি',
                style: TextStyle(fontSize: 10, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: ['র', 'সো', 'ম', 'বু', 'বৃ', 'শু', 'শ']
                .map(
                  (d) => Expanded(
                    child: Center(
                      child: Text(
                        d,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 6),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            itemCount: offset + days,
            itemBuilder: (context, i) {
              final d = i - offset + 1;
              if (d < 1 || d > days) return const SizedBox.shrink();
              final dayTotal = spends[d - 1];
              final t = maxSpend > 0
                  ? (dayTotal / maxSpend).clamp(0.0, 1.0)
                  : 0.0;
              final bg = dayTotal == 0
                  ? c.cardColor
                  : Color.lerp(
                      c.primary.withValues(alpha: 0.25),
                      c.expense,
                      t.toDouble(),
                    )!;
              final isToday = MoneyIntel.sameMonth(_month, now) && d == now.day;
              return GestureDetector(
                onTap: () => _showDaySheet(
                  c,
                  box,
                  DateTime(_month.year, _month.month, d),
                ),
                child: Container(
                  alignment: Alignment.topLeft,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isToday ? c.glow : Colors.transparent,
                      width: 1.4,
                    ),
                  ),
                  child: Text(
                    '$d',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isToday ? FontWeight.w900 : FontWeight.w600,
                      color: dayTotal == 0 ? c.textSecondary : Colors.white,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  void _showDaySheet(AppColors c, Box<Expense> box, DateTime day) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // ভেতর থেকে delete/edit করলে sheet-এই সঙ্গে সঙ্গে বদলাবে।
      builder: (ctx) => ValueListenableBuilder(
        valueListenable: box.listenable(),
        builder: (ctx, Box<Expense> liveBox, _) {
          final items =
              liveBox.values
                  .where(
                    (e) =>
                        e.date.year == day.year &&
                        e.date.month == day.month &&
                        e.date.day == day.day,
                  )
                  .toList()
                ..sort((a, b) => b.date.compareTo(a.date));
          final spend = MoneyIntel.spendOf(items);
          final cats = MoneyIntel.categoryTotals(items);
          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.7,
            ),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            decoration: BoxDecoration(
              color: c.surfaceColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.textSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      _dayMonth.format(day),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      MoneyIntel.fmt(spend),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: c.expense,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (cats.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final cct in cats)
                        Chip(
                          label: Text(
                            '${catOf(cct.category).label} ${MoneyIntel.fmt(cct.total)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: c.textSecondary,
                            ),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                const SizedBox(height: 10),
                if (items.isEmpty)
                  Expanded(
                    child: Center(
                      child: Text(
                        'কোনো লেনদেন নেই',
                        style: TextStyle(fontSize: 13, color: c.textSecondary),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) => _dayRow(c, items[i]),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _dayRow(AppColors c, Expense e) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: (e.isIncome ? c.income : c.primary).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          e.isIncome ? Icons.south_west_rounded : catOf(e.category).icon,
          size: 16,
          color: e.isIncome ? c.income : c.primary,
        ),
      ),
      title: Text(
        e.title,
        style: TextStyle(fontSize: 13, color: c.textPrimary),
      ),
      subtitle: Text(
        _timeOnly.format(e.date),
        style: TextStyle(fontSize: 10, color: c.textSecondary),
      ),
      trailing: Text(
        '${e.isIncome ? '+' : '-'}${MoneyIntel.fmt(e.amount).replaceFirst('৳', '৳')}',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: e.isIncome ? c.income : c.expense,
        ),
      ),
      onTap: () => _openExpenseSheet(context, c, existing: e),
    );
  }

  Widget _categoryCard(
    AppColors c,
    Box<Expense> box,
    List<Expense> monthExps,
    DateTime now,
  ) {
    final cats = MoneyIntel.categoryTotals(monthExps);
    if (cats.isEmpty) return const SizedBox.shrink();
    final total = cats.fold<double>(0, (s, e) => s + e.total);

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '🔥 কোথায় যাচ্ছে?',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          for (final ct in cats)
            GestureDetector(
              onTap: () => setState(
                () =>
                    _filterCat = _filterCat == ct.category ? null : ct.category,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(
                          catOf(ct.category).icon,
                          size: 15,
                          color: c.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            catOf(ct.category).label,
                            style: TextStyle(
                              fontSize: 12,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${ct.count}টি',
                          style: TextStyle(
                            fontSize: 10,
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          MoneyIntel.fmt(ct.total),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${total > 0 ? (ct.total / total * 100).round() : 0}%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: c.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: total > 0
                            ? (ct.total / total).clamp(0.0, 1.0)
                            : 0,
                        minHeight: 5,
                        backgroundColor: c.textSecondary.withValues(
                          alpha: 0.15,
                        ),
                        color: Color.lerp(
                          c.primary,
                          c.expense,
                          total > 0 ? (ct.total / total).clamp(0.0, 1.0) : 0,
                        ),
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

  Widget _budgetCard(AppColors c, Box<Expense> box) {
    final settings = Hive.box('money_settings');
    final budgets = MoneyIntel.budgets(settings);
    final cats = MoneyIntel.categoryTotals(MoneyIntel.inMonth(box, _month));
    final usedByCat = {for (final ct in cats) ct.category: ct.total};
    final rows = <Widget>[];
    for (final e
        in budgets.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value))) {
      final used = usedByCat[e.key] ?? 0;
      final ratio = e.value > 0 ? used / e.value : 0;
      final over = ratio > 1;
      final warn = !over && ratio >= 0.8;
      final color = over
          ? c.expense
          : warn
          ? c.mediumPriority
          : c.income;
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(catOf(e.key).icon, size: 15, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${catOf(e.key).label} — ${used == 0 ? 'ব্যবহার হয়নি' : 'ব্যবহৃত ${MoneyIntel.fmt(used)} / ${MoneyIntel.fmt(e.value)}'}',
                      style: TextStyle(fontSize: 12, color: c.textPrimary),
                    ),
                  ),
                  Text(
                    '${(ratio * 100).clamp(0, 100).round()}%',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: ratio.clamp(0.0, 1.0).toDouble(),
                  minHeight: 6,
                  backgroundColor: c.textSecondary.withValues(alpha: 0.15),
                  color: color,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return GlassCard(
      padding: const EdgeInsets.all(16),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '🎯 বাজেট',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => _editBudgets(c, budgets),
                child: const Text('সেট করুন'),
              ),
            ],
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'ক্যাটাগরি বাজেট সেট করলে লিমিট ট্র্যাক হবে',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            )
          else
            ...rows,
        ],
      ),
    );
  }

  void _editBudgets(AppColors c, Map<String, double> current) {
    final ctrls = <String, TextEditingController>{
      for (final cat in kMoneyCategories)
        cat.key: TextEditingController(
          text: (current[cat.key] ?? 0) == 0
              ? ''
              : (current[cat.key]!.round()).toString(),
        ),
    };
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: StatefulBuilder(
          builder: (ctx, setSheet) {
            void save() {
              final out = <String, double>{};
              for (final e in ctrls.entries) {
                final v = double.tryParse(e.value.text.replaceAll(',', ''));
                if (v != null && v > 0) out[e.key] = v;
              }
              MoneyIntel.saveBudgets(Hive.box('money_settings'), out);
              Navigator.pop(ctx);
              setState(() {});
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.textSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'ক্যাটাগরি বাজেট',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final cat in kMoneyCategories)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Icon(cat.icon, size: 16, color: c.primary),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  cat.label,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 110,
                                child: TextField(
                                  controller: ctrls[cat.key],
                                  keyboardType: TextInputType.number,
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 13,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: '০',
                                    hintStyle: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 13,
                                    ),
                                    prefixText: '৳ ',
                                    prefixStyle: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 13,
                                    ),
                                    filled: true,
                                    fillColor: c.cardColor,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton(
                    onPressed: save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'সংরক্ষণ',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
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

  Widget _recurringCard(AppColors c, Box<Expense> box) {
    final rows = MoneyIntel.recurring(box);
    if (rows.isEmpty) return const SizedBox.shrink();
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '🔁 প্রতি মাসে',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(Icons.refresh_rounded, size: 14, color: c.secondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      r.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.textPrimary),
                    ),
                  ),
                  Text(
                    MoneyIntel.fmt(r.amount),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'পরের: ${_dM.format(r.next)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: c.secondary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _transactionsHeader(
    AppColors c,
    Box<Expense> box,
    List<Expense> monthExps,
  ) {
    final cats = MoneyIntel.categoryTotals(monthExps);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'লেনদেন',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const Spacer(),
            Text(
              '${monthExps.length}টি',
              style: TextStyle(fontSize: 11, color: c.textSecondary),
            ),
          ],
        ),
        if (cats.isNotEmpty) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                FilterChip(
                  label: const Text('সব'),
                  selected: _filterCat == null,
                  visualDensity: VisualDensity.compact,
                  selectedColor: c.primary,
                  labelStyle: TextStyle(
                    color: _filterCat == null ? Colors.white : c.textSecondary,
                    fontSize: 12,
                  ),
                  onSelected: (_) => setState(() => _filterCat = null),
                ),
                const SizedBox(width: 6),
                for (final ct in cats)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(
                        '${catOf(ct.category).label} (${ct.count})',
                        style: TextStyle(fontSize: 12),
                      ),
                      selected: _filterCat == ct.category,
                      visualDensity: VisualDensity.compact,
                      selectedColor: c.primary,
                      labelStyle: TextStyle(
                        color: _filterCat == ct.category
                            ? Colors.white
                            : c.textSecondary,
                        fontSize: 12,
                      ),
                      onSelected: (_) => setState(
                        () => _filterCat = _filterCat == ct.category
                            ? null
                            : ct.category,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _dayNode(AppColors c, DateTime day, List<Expense> exps) {
    final spend = MoneyIntel.spendOf(exps);
    final income = MoneyIntel.incomeOf(exps);
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.calendar_month_rounded, size: 20, color: c.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  MoneyIntel.bnDay(day),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  '${exps.length}টি লেনদেন',
                  style: TextStyle(fontSize: 11, color: c.textSecondary),
                ),
              ],
            ),
          ),
          if (income > 0)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                '+${MoneyIntel.fmt(income)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: c.income,
                ),
              ),
            ),
          if (spend > 0)
            Text(
              '-${MoneyIntel.fmt(spend)}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: c.expense,
              ),
            ),
        ],
      ),
    );
  }

  Widget _emptyMonth(AppColors c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          children: [
            Icon(
              Icons.account_balance_wallet_rounded,
              size: 56,
              color: c.textSecondary.withValues(alpha: 0.3),
            ),
            const SizedBox(height: 12),
            Text(
              'এই মাসে কোনো হিসাব নেই',
              style: TextStyle(fontSize: 14, color: c.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              '+ চাপ দিয়ে খরচ যোগ করো',
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpenseCard(AppColors c, Expense expense) {
    final amount =
        '${expense.isIncome ? '+' : '-'}${MoneyIntel.fmt(expense.amount)}';
    final color = expense.isIncome ? c.income : c.expense;
    return Dismissible(
      key: ValueKey('exp-${expense.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.only(right: 16),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: c.expense.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(Icons.delete_outline_rounded, color: c.expense),
      ),
      onDismissed: (_) {
        final copy = Expense(
          id: expense.id,
          title: expense.title,
          amount: expense.amount,
          category: expense.category,
          date: expense.date,
          isIncome: expense.isIncome,
          note: expense.note,
        );
        expense.delete();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('মুছে গেছে: ${copy.title}'),
              action: SnackBarAction(
                label: 'ফেরত আনো',
                onPressed: () => Hive.box<Expense>('expenses').add(copy),
              ),
            ),
          );
      },
      child: GestureDetector(
        onTap: () => _openExpenseSheet(context, c, existing: expense),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.085),
                Colors.white.withValues(alpha: c.isLight ? 0.35 : 0.03),
              ],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.14),
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: (expense.isIncome ? c.income : c.primary).withValues(
                    alpha: 0.15,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  expense.isIncome
                      ? Icons.south_west_rounded
                      : catOf(expense.category).icon,
                  size: 18,
                  color: expense.isIncome ? c.income : c.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      expense.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    Text(
                      '${catOf(expense.category).label} • ${_txTime.format(expense.date)}',
                      style: TextStyle(fontSize: 11, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              Text(
                amount,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openExpenseSheet(
    BuildContext context,
    AppColors c, {
    Expense? existing,
  }) {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final amountCtrl = TextEditingController(
      text: existing == null ? '' : existing.amount.round().toString(),
    );
    final amountCtrlParsed = amountCtrl;
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    var category = existing?.category ?? 'other';
    var isIncome = existing?.isIncome ?? false;
    var date = existing?.date ?? DateTime.now();
    final smartCtrl = TextEditingController();
    String? smartHint = 'Smart: আজ ৩০০ টাকা বাজার / 120 tk lunch';
    var titleBusy = false;
    var noteBusy = false;

    Future<void> aiClean(
      TextEditingController ctrl,
      StateSetter setSheetState,
      bool busy,
      void Function(bool) setBusy,
    ) async {
      final t = ctrl.text.trim();
      if (t.isEmpty || busy) return;
      setBusy(true);
      setSheetState(() {});
      try {
        final r = await AiEnhancer.enhance(
          ctrl.text,
          allowOnline: true,
        ).timeout(const Duration(seconds: 25));
        final cleaned = r.normalized.text.trim();
        setBusy(false);
        setSheetState(() {
          if (cleaned.isNotEmpty && cleaned != ctrl.text) ctrl.text = cleaned;
        });
      } catch (_) {
        setBusy(false);
        setSheetState(() {});
      }
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          void applySmart() {
            final p = CommandParser.parse(smartCtrl.text);
            if (p == null || p.type != CommandType.expense || p.amount == null)
              return;
            titleCtrl.text = p.title;
            amountCtrlParsed.text = p.amount!.round().toString();
            setSheetState(() {
              category = p.category ?? 'other';
              if (p.deadline != null && sameDaySafe(p.deadline!))
                date = p.deadline!;
            });
          }

          Widget aiField(
            TextEditingController ctrl,
            String hint,
            bool busy,
            void Function(bool) setBusy,
          ) {
            return TextField(
              controller: ctrl,
              style: TextStyle(color: c.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: c.textSecondary, fontSize: 14),
                filled: true,
                fillColor: c.cardColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                suffixIcon: busy
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        onPressed: () =>
                            aiClean(ctrl, setSheetState, busy, setBusy),
                        visualDensity: VisualDensity.compact,
                        tooltip:
                            'AI দিয়ে গুছাও — বানান ঠিক, বাংলিশ→বাংলা/ইংরেজি',
                        icon: Icon(
                          Icons.auto_awesome_rounded,
                          size: 17,
                          color: c.glow,
                        ),
                      ),
              ),
            );
          }

          Widget field(
            TextEditingController ctrl,
            String hint, {
            bool number = false,
            TextInputType? type,
          }) {
            return TextField(
              controller: ctrl,
              keyboardType: number ? TextInputType.number : type,
              style: TextStyle(color: c.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: c.textSecondary, fontSize: 14),
                filled: true,
                fillColor: c.cardColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            );
          }

          return Container(
            height: MediaQuery.of(context).size.height * 0.78,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: c.surfaceColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: c.textSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Row(
                  children: [
                    _typeBtn(
                      c,
                      setSheetState,
                      () => isIncome = false,
                      !isIncome,
                      'খরচ',
                      c.expense,
                    ),
                    const SizedBox(width: 10),
                    _typeBtn(
                      c,
                      setSheetState,
                      () => isIncome = true,
                      isIncome,
                      'আয়',
                      c.income,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (existing == null) ...[
                  TextField(
                    controller: smartCtrl,
                    style: TextStyle(color: c.textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: smartHint,
                      hintStyle: TextStyle(
                        color: c.textSecondary.withValues(alpha: 0.7),
                        fontSize: 13,
                      ),
                      filled: true,
                      fillColor: c.cardColor,
                      suffixIcon: TextButton(
                        onPressed: applySmart,
                        child: Text(
                          '⚡',
                          style: TextStyle(color: c.glow, fontSize: 18),
                        ),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                aiField(titleCtrl, 'বিবরণ', titleBusy, (v) => titleBusy = v),
                const SizedBox(height: 12),
                field(amountCtrl, 'পরিমাণ (৳)', number: true),
                const SizedBox(height: 12),
                aiField(
                  noteCtrl,
                  'মন্তব্য (ঐচ্ছিক)',
                  noteBusy,
                  (v) => noteBusy = v,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: date,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(now().year + 1, 12, 31),
                          );
                          if (picked != null)
                            setSheetState(() => date = picked);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: c.textSecondary,
                        ),
                        icon: Icon(
                          Icons.calendar_month_rounded,
                          size: 16,
                          color: c.primary,
                        ),
                        label: Text(
                          _dMy.format(date),
                          style: TextStyle(color: c.textPrimary, fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'ক্যাটাগরি',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: kMoneyCategories.map((cat) {
                        final sel = category == cat.key;
                        return GestureDetector(
                          onTap: () => setSheetState(() => category = cat.key),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: sel
                                  ? c.primary.withValues(alpha: 0.18)
                                  : c.cardColor,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: sel ? c.primary : Colors.transparent,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  cat.icon,
                                  size: 16,
                                  color: sel ? c.primary : c.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  cat.label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: sel ? c.primary : c.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: () {
                      final amount =
                          double.tryParse(
                            amountCtrl.text.replaceAll(',', ''),
                          ) ??
                          0;
                      if (titleCtrl.text.trim().isNotEmpty && amount > 0) {
                        if (existing != null) {
                          existing.title = titleCtrl.text.trim();
                          existing.amount = amount;
                          existing.category = category;
                          existing.isIncome = isIncome;
                          existing.date = date;
                          existing.note = noteCtrl.text.trim();
                          existing.save();
                        } else {
                          Hive.box<Expense>('expenses').add(
                            Expense(
                              id: DateTime.now().millisecondsSinceEpoch
                                  .toString(),
                              title: titleCtrl.text.trim(),
                              amount: amount,
                              category: category,
                              date: date,
                              isIncome: isIncome,
                              note: noteCtrl.text.trim(),
                            ),
                          );
                        }
                      }
                      Navigator.pop(context);
                      setState(() {});
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      existing == null ? 'যোগ করুন' : 'আপডেট',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                if (existing != null)
                  TextButton.icon(
                    onPressed: () {
                      final copy = Expense(
                        id: existing.id,
                        title: existing.title,
                        amount: existing.amount,
                        category: existing.category,
                        date: existing.date,
                        isIncome: existing.isIncome,
                        note: existing.note,
                      );
                      existing.delete();
                      Navigator.pop(context);
                      setState(() {});
                      ScaffoldMessenger.of(this.context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text('মুছে গেছে: ${copy.title}'),
                            action: SnackBarAction(
                              label: 'ফেরত আনো',
                              onPressed: () =>
                                  Hive.box<Expense>('expenses').add(copy),
                            ),
                          ),
                        );
                    },
                    icon: Icon(
                      Icons.delete_outline,
                      size: 16,
                      color: c.expense,
                    ),
                    label: Text(
                      'লেনদেন মুছুন',
                      style: TextStyle(color: c.expense, fontSize: 12),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _typeBtn(
    AppColors c,
    StateSetter setState,
    VoidCallback onTap,
    bool selected,
    String label,
    Color color,
  ) {
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(onTap),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.15) : c.cardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? color : Colors.transparent),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: selected ? color : c.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

bool sameDaySafe(DateTime d) {
  final now = DateTime.now();
  return d.year == now.year && d.month == now.month && d.day == now.day;
}

DateTime now() => DateTime.now();

class _BarChartPainter extends CustomPainter {
  final List<double> values;
  final Color bar;
  final Color empty;
  final int todayIndex;
  final Color todayColor;

  _BarChartPainter({
    required this.values,
    required this.bar,
    required this.empty,
    required this.todayIndex,
    required this.todayColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final maxV = values.fold<double>(1, (m, v) => v > m ? v : m);
    final n = values.length;
    final step = size.width / n;
    final barW = step * 0.55;
    final base = size.height - 14;
    final gridPaint = Paint()
      ..color = bar.withValues(alpha: 0.10)
      ..strokeWidth = 1;
    for (var g = 1; g <= 3; g++) {
      final y = base - base * g / 3.5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    const todayX = 14;
    if (todayIndex >= 0) {
      final tx = todayIndex * step + step / 2;
      canvas.drawLine(
        Offset(tx, 0),
        Offset(tx, base),
        Paint()
          ..color = todayColor.withValues(alpha: 0.35)
          ..strokeWidth = 1,
      );
    }
    for (var i = 0; i < n; i++) {
      final h = values[i] <= 0
          ? 2.0
          : (values[i] / maxV * (base - todayX)).clamp(3.0, base - todayX);
      final x = i * step + (step - barW) / 2;
      final isToday = i == todayIndex;
      final color = values[i] <= 0 ? empty : (isToday ? todayColor : bar);
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, base - h, barW, h),
        const Radius.circular(3),
      );
      canvas.drawRRect(rrect, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter old) =>
      old.values != values || old.todayIndex != todayIndex;
}

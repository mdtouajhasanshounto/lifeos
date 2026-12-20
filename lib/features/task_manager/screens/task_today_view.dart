import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../models/expense.dart';
import '../../../../models/task.dart';
import '../../../../services/ai_enhancer.dart';
import '../../../../services/ai_tree_store.dart';
import '../../../../services/market_parser.dart' show marketNumText;
import '../../../../services/tree_text_parser.dart' show TreeBlueprint;
import '../../../../theme/app_theme.dart';
import '../../../../widgets/beautified_tree_card.dart';
import '../../../../widgets/glass_card.dart';
import '../repositories/taskflow_repositories.dart';
import '../services/task_copy_text.dart';
import '../services/task_duplicate_service.dart';
import '../services/task_operations.dart';
import '../services/task_quick_parse_service.dart';
import '../services/task_reminder_service.dart';
import '../services/taskflow_board_service.dart';
import 'task_details_screen.dart';
import 'task_edit_screen.dart';

/// নতুন "আজ" view — কাজ পর্দার প্রথম chip।
///
/// উপরে ঝটপট লেখার field (বাংলা parser: "কাল সকালে বাজার"), তারপর
/// তিন ভাগ: মেয়াদ পেরিয়েছে / আজ / শেষ হয়েছে। কার্ডে গোল টিক বোতাম,
/// priority badge, reminder চিহ্ন; কার্ড চাপলে read-only বিস্তারিত।
/// পুরনো TasksScreen-এর অনন্য feature (⋯ মেনু: সাব-কাজ, নকল, ইতিহাস,
/// আর্কাইভ, মুছুন, AI গাছ; শেষ করলে খরচ সেভের প্রশ্ন; swipe) এখানেই
/// আনা হয়েছে, যাতে route বদলালে কিছু হারিয়ে না যায়।
class TaskTodayView extends StatefulWidget {
  const TaskTodayView({super.key});

  @override
  State<TaskTodayView> createState() => _TaskTodayViewState();
}

class _TaskTodayViewState extends State<TaskTodayView> {
  final _quick = TextEditingController();
  bool _adding = false;

  /// টিক দেওয়ার মুহূর্তে ছোট্ট pulse animation-এর জন্য।
  final Set<String> _justTicked = {};

  @override
  void dispose() {
    _quick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        Hive.box<Task>('tasks').listenable(),
        ReminderRecordRepository.listenable,
      ]),
      builder: (context, _) {
        final tasks = Hive.box<Task>('tasks').values.toList();
        final groups = TaskflowBoard.todayGroups(tasks);
        final reminders = _nextReminders();
        final allEmpty =
            groups.overdue.isEmpty &&
            groups.today.isEmpty &&
            groups.doneToday.isEmpty;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            _quickField(c),
            if (allEmpty) ...[
              const SizedBox(height: 36),
              Icon(
                Icons.task_alt_rounded,
                size: 52,
                color: c.textSecondary.withValues(alpha: 0.35),
              ),
              const SizedBox(height: 12),
              Text(
                'আজ কোনো কাজ নেই',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'উপরে ঝটপট লিখে যোগ করো — যেমন “কাল সকালে বাজার”।\n'
                'সামনের কাজ ক্যালেন্ডারে, সব কাজ “আরও”-তে পাবে।',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            ] else ...[
              _section(
                c,
                'মেয়াদ পেরিয়েছে',
                Icons.alarm_rounded,
                c.expense,
                groups.overdue,
                reminders,
                emptyText: 'মেয়াদ পেরোনো কাজ নেই — ভালো চলছে।',
              ),
              _section(
                c,
                'আজ',
                Icons.today_rounded,
                c.mediumPriority,
                groups.today,
                reminders,
                emptyText: 'আজকের বাকি কাজ নেই।',
              ),
              _section(
                c,
                'শেষ হয়েছে',
                Icons.check_circle_rounded,
                c.lowPriority,
                groups.doneToday,
                reminders,
                emptyText: 'আজ এখনো কিছু শেষ হয়নি।',
              ),
            ],
          ],
        );
      },
    );
  }

  Map<String, DateTime> _nextReminders() {
    final out = <String, DateTime>{};
    for (final record in ReminderRecordRepository.all()) {
      if (!TaskReminderService.isEnabled(record)) continue;
      if (record.status != TaskReminderService.statusPending) continue;
      final current = out[record.taskId];
      if (current == null || record.scheduledAt.isBefore(current)) {
        out[record.taskId] = record.scheduledAt;
      }
    }
    return out;
  }

  Widget _quickField(AppColors c) {
    return RepaintBoundary(
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        borderRadius: BorderRadius.circular(10),
        accent: c.primary,
        child: Row(
          children: [
            Icon(Icons.bolt_rounded, size: 19, color: c.mediumPriority),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _quick,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addQuick(),
                style: TextStyle(fontSize: 13.5, color: c.textPrimary),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'ঝটপট লেখো — যেমন: কাল সকালে বাজার',
                  hintStyle: TextStyle(fontSize: 12.5, color: c.textSecondary),
                ),
              ),
            ),
            IconButton(
              tooltip: 'যোগ করো',
              visualDensity: VisualDensity.compact,
              onPressed: _adding ? null : _addQuick,
              icon: _adding
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.add_circle_rounded, color: c.primary, size: 24),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addQuick() async {
    final text = _quick.text.trim();
    if (text.isEmpty || _adding) return;
    setState(() => _adding = true);
    try {
      final parsed = TaskQuickParse.parse(text);
      final task = await TaskQuickParse.createFromText(text);
      _quick.clear();
      if (!mounted) return;
      final bits = <String>[
        if (parsed.deadline != null) _dateLabel(parsed.deadline),
        if (parsed.priority >= 2) 'জরুরি',
        if (parsed.recurrence != null) 'পুনরাবৃত্তি',
      ];
      _snack(
        bits.isEmpty
            ? '✅ “${task.title}” আজ-এ যোগ হলো'
            : '✅ “${task.title}” যোগ হলো · ${bits.join(' · ')}',
      );
    } catch (error) {
      if (mounted) _snack('যোগ হয়নি: $error');
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Widget _section(
    AppColors c,
    String title,
    IconData icon,
    Color color,
    List<Task> tasks,
    Map<String, DateTime> reminders, {
    required String emptyText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
          child: Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 7),
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(width: 7),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${tasks.length}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (tasks.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 4),
            child: Text(
              emptyText,
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
          )
        else
          for (var i = 0; i < tasks.length; i++)
            _card(c, tasks[i], reminders[tasks[i].id], order: i),
      ],
    );
  }

  Widget _card(
    AppColors c,
    Task task,
    DateTime? reminderAt, {
    required int order,
  }) {
    final overdue =
        !task.isCompleted &&
        task.deadline != null &&
        task.deadline!.isBefore(DateTime.now());
    final card = GlassCard(
      padding: const EdgeInsets.fromLTRB(10, 9, 4, 9),
      borderRadius: BorderRadius.circular(10),
      accent: task.isCompleted
          ? c.lowPriority
          : overdue
          ? c.expense
          : task.priority >= 2
          ? c.highPriority
          : null,
      onTap: () => _openDetails(task),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tickButton(c, task),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: task.priority >= 2
                        ? FontWeight.w800
                        : FontWeight.w600,
                    color: task.isCompleted ? c.textSecondary : c.textPrimary,
                    decoration: task.isCompleted
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    _badge(
                      c,
                      switch (task.priority) {
                        >= 2 => '🔥 জরুরি',
                        1 => 'মাঝারি',
                        _ => 'হালকা',
                      },
                      switch (task.priority) {
                        >= 2 => c.highPriority,
                        1 => c.mediumPriority,
                        _ => c.lowPriority,
                      },
                    ),
                    if (task.deadline != null)
                      _badge(
                        c,
                        '${overdue ? '⏰ ' : ''}${_dateLabel(task.deadline)}',
                        overdue ? c.expense : c.secondary,
                      ),
                    if (reminderAt != null && !task.isCompleted)
                      _badge(
                        c,
                        '🔔 ${_dateLabel(reminderAt)}',
                        c.mediumPriority,
                      ),
                    if (task.recurrenceObj != null)
                      _badge(c, '🔁 ${task.recurrenceObj!.label}', c.glow),
                    if (task.itemList.isNotEmpty)
                      _badge(c, '🛒 ${task.itemList.length} আইটেম', c.primary),
                    if (task.expectedCost != null)
                      _badge(
                        c,
                        '৳${marketNumText(task.expectedCost!)}',
                        c.expense,
                      ),
                    if (task.parentId != null)
                      _badge(c, 'সাব-কাজ', c.textSecondary),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'আরও',
            visualDensity: VisualDensity.compact,
            onPressed: () => _showMenu(task),
            icon: Icon(
              Icons.more_vert_rounded,
              size: 19,
              color: c.textSecondary,
            ),
          ),
        ],
      ),
    );

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Dismissible(
          key: ValueKey('today-${task.id}'),
          direction: DismissDirection.horizontal,
          background: _swipeBg(
            c,
            c.lowPriority,
            Icons.check_rounded,
            task.isCompleted ? 'আবার খোলো' : 'শেষ করো',
            Alignment.centerLeft,
          ),
          secondaryBackground: _swipeBg(
            c,
            c.expense,
            Icons.delete_outline_rounded,
            'মুছুন',
            Alignment.centerRight,
          ),
          confirmDismiss: (direction) async {
            if (direction == DismissDirection.startToEnd) {
              await _toggle(task);
              return false;
            }
            return _confirmDelete(task);
          },
          child: GestureDetector(
            onLongPress: () => _showMenu(task),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: 320 + (order % 6) * 60),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(0, 10 * (1 - t)),
                  child: child,
                ),
              ),
              child: card,
            ),
          ),
        ),
      ),
    );
  }

  Widget _tickButton(AppColors c, Task task) {
    final ticked = _justTicked.contains(task.id);
    return Semantics(
      button: true,
      label: task.isCompleted ? 'আবার খোলো' : 'শেষ করো',
      child: GestureDetector(
        key: ValueKey('tick-${task.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _toggle(task),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: AnimatedScale(
            scale: ticked ? 1.25 : 1,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutBack,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: task.isCompleted ? c.lowPriority : Colors.transparent,
                border: Border.all(
                  color: task.isCompleted ? c.lowPriority : c.textSecondary,
                  width: 2,
                ),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: task.isCompleted
                    ? const Icon(
                        Icons.check_rounded,
                        key: ValueKey('done'),
                        size: 15,
                        color: Colors.white,
                      )
                    : const SizedBox(
                        key: ValueKey('open'),
                        width: 15,
                        height: 15,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _badge(AppColors c, String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.3)),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 9.5,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    ),
  );

  Widget _swipeBg(
    AppColors c,
    Color color,
    IconData icon,
    String label,
    Alignment align,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: align,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  String _dateLabel(DateTime? date) {
    if (date == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    final diff = day.difference(today).inDays;
    final hh = date.hour.toString().padLeft(2, '0');
    final mm = date.minute.toString().padLeft(2, '0');
    if (diff == 0) return 'আজ $hh:$mm';
    if (diff == 1) return 'কাল $hh:$mm';
    if (diff == -1) return 'গতকাল $hh:$mm';
    return '${date.day}/${date.month} $hh:$mm';
  }

  void _openDetails(Task task) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => TaskDetailsScreen(taskId: task.id)),
    );
  }

  Future<void> _toggle(Task task) async {
    final completing = !task.isCompleted;
    setState(() => _justTicked.add(task.id));
    final spawned = await TaskOperations.setCompleted(task, completing);
    if (!mounted) return;
    Future<void>.delayed(const Duration(milliseconds: 260), () {
      if (mounted) setState(() => _justTicked.remove(task.id));
    });
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          completing
              ? (spawned != null
                    ? '🔁 শেষ হলো — পরের সংঘটন বসানো হলো'
                    : '✅ “${task.title}” শেষ হলো')
              : '↩️ “${task.title}” আবার খোলা হলো',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: 'ফেরাও',
          onPressed: () => TaskOperations.setCompleted(task, !completing),
        ),
      ),
    );
    // পুরনো TasksScreen-এর খরচ-সেভ প্রশ্ন — হারানো যাবে না।
    if (completing &&
        task.expectedCost != null &&
        task.expectedCost! > 0 &&
        !task.expenseSaved) {
      await _askSaveExpense(task);
    }
  }

  Future<void> _askSaveExpense(Task task) async {
    final c = AppTheme.of(context);
    final cost = task.expectedCost!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          '☑ ${task.title}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 16, color: c.textPrimary),
        ),
        content: Text(
          '৳${marketNumText(cost)} — এটা expense হিসেবে সেভ করবো?',
          style: TextStyle(fontSize: 14, color: c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('না', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.savings_rounded, size: 16),
            label: const Text('সেভ করো'),
            style: FilledButton.styleFrom(backgroundColor: c.primary),
          ),
        ],
      ),
    );
    if (!mounted) return;
    task.expenseSaved = true;
    if (ok == true) {
      var note = '🔗 Task: ${task.title}';
      final savedTree = _savedTree(task);
      if (savedTree != null) {
        final b = savedTree.blueprint;
        note = '🧠 ${b.titleEmoji} ${b.title} — ✅ ${task.title}';
      } else {
        try {
          final r = await AiEnhancer.enhance(
            _taskToText(task),
            allowOnline: true,
          ).timeout(const Duration(seconds: 15));
          if (Hive.isBoxOpen('ai_trees')) {
            AiTreeStore.save(task.id, r.tree, task: true, source: r.source);
          }
          note = '🧠 ${r.tree.titleEmoji} ${r.tree.title} — ✅ ${task.title}';
        } catch (_) {}
      }
      if (Hive.isBoxOpen('expenses')) {
        await Hive.box<Expense>('expenses').add(
          Expense(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            title: task.title,
            amount: cost,
            category: switch (task.category) {
              'Shopping' => 'shopping',
              'Health' => 'health',
              'Study' => 'education',
              'Home' => 'home',
              _ => 'other',
            },
            date: DateTime.now(),
            note: note,
          ),
        );
      }
      await TaskOperations.addHistory(
        task,
        'লিংক',
        '৳${marketNumText(cost)} Money-তে expense হিসেবে',
        action: 'expense_linked',
      );
      if (mounted) _snack('💸 ৳${marketNumText(cost)} expense হিসেবে সেভ হলো');
    } else {
      await TaskOperations.addHistory(
        task,
        'লিংক',
        'expense হিসেবে সেভ করা হলো না',
        action: 'expense_link_skipped',
      );
    }
  }

  String _taskToText(Task task) {
    final b = StringBuffer(task.title.trim());
    for (final item in task.itemList) {
      final q = item.qtyText;
      final s = '${item.name}${q.isNotEmpty ? ' $q' : ''}'.trim();
      if (s.isEmpty) continue;
      b.write(' — ');
      b.write(s);
    }
    return b.toString();
  }

  ({TreeBlueprint blueprint, String? source})? _savedTree(Task task) {
    if (!Hive.isBoxOpen('ai_trees')) return null;
    try {
      return AiTreeStore.get(task.id, task: true);
    } catch (_) {
      return null;
    }
  }

  // ── পুরনো TasksScreen-এর ⋯ মেনু ─────────────────────────────────────────

  void _showMenu(Task task) {
    final c = AppTheme.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
              const Divider(height: 1),
              _menuItem(
                sheetCtx,
                c,
                Icons.visibility_rounded,
                'বিস্তারিত',
                'কাজের সম্পূর্ণ তথ্য (read-only)',
                () => _openDetails(task),
              ),
              _menuItem(
                sheetCtx,
                c,
                Icons.tune_rounded,
                'সম্পাদনা',
                'নাম, সময়, reminder, তালিকা…',
                () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TaskEditScreen(taskId: task.id),
                    ),
                  );
                },
              ),
              _menuItem(
                sheetCtx,
                c,
                Icons.add_task_rounded,
                'সাব-কাজ',
                'ভেতরে আরেকটা কাজ বসাও',
                () => _addChild(task),
              ),
              _menuItem(
                sheetCtx,
                c,
                Icons.auto_awesome_rounded,
                'AI গাছ',
                'কাজটাকে গাছের মতো সাজিয়ে দেখো',
                () => _showAiTree(task),
              ),
              _menuItem(
                sheetCtx,
                c,
                Icons.content_copy_rounded,
                'লেখা কপি',
                'শিরোনাম ও বর্ণনা clipboard-এ',
                () async {
                  await copyTaskText(taskPlainText(task));
                  if (mounted) _snack('📋 লেখা কপি হয়েছে');
                },
              ),
              _menuItem(
                sheetCtx,
                c,
                Icons.copy_all_rounded,
                'বিস্তারিত কপি',
                'ডেডলাইন, আইটেম, সাব-কাজসহ সব',
                () async {
                  await copyTaskText(
                    taskDetailText(
                      task,
                      children: TaskOperations.childrenOf(task.id),
                    ),
                  );
                  if (mounted) _snack('📋 বিস্তারিত কপি হয়েছে');
                },
              ),
              _menuItem(
                sheetCtx,
                c,
                Icons.copy_rounded,
                'নকল',
                'সব তথ্য নকল করে নতুন কাজ',
                () async {
                  await TaskDuplicateService.duplicate(task);
                  if (mounted) _snack('📋 নকল হলো');
                },
              ),
              _menuItem(
                sheetCtx,
                c,
                Icons.history_rounded,
                'ইতিহাস',
                'পরিবর্তনের Time Machine',
                () => _showHistory(task),
              ),
              _menuItem(
                sheetCtx,
                c,
                task.archived ? Icons.unarchive_rounded : Icons.archive_rounded,
                task.archived ? 'আর্কাইভ থেকে ফেরাও' : 'আর্কাইভ',
                'তালিকা থেকে আড়াল করো',
                () async {
                  await TaskOperations.archive(task, !task.archived);
                  if (mounted) {
                    _snack(
                      task.archived ? '📦 আর্কাইভে রাখা হলো' : '↩️ ফেরানো হলো',
                    );
                  }
                },
              ),
              _menuItem(
                sheetCtx,
                c,
                Icons.delete_outline_rounded,
                'মুছুন',
                'সাব-কাজসহ পুরোপুরি ডিলিট',
                () => _confirmDelete(task),
                danger: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menuItem(
    BuildContext sheetCtx,
    AppColors c,
    IconData icon,
    String label,
    String sub,
    VoidCallback run, {
    bool danger = false,
  }) {
    return ListTile(
      leading: Icon(icon, color: danger ? c.expense : c.glow, size: 22),
      title: Text(
        label,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: danger ? c.expense : c.textPrimary,
        ),
      ),
      subtitle: Text(
        sub,
        style: TextStyle(fontSize: 11.5, color: c.textSecondary),
      ),
      onTap: () {
        Navigator.pop(sheetCtx);
        run();
      },
    );
  }

  Future<void> _addChild(Task parent) async {
    final c = AppTheme.of(context);
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'সাব-কাজ',
          style: TextStyle(fontSize: 17, color: c.textPrimary),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: TextStyle(color: c.textPrimary),
          decoration: InputDecoration(
            hintText: '${parent.title} — এর ভেতরে কাজ লিখো',
            hintStyle: TextStyle(color: c.textSecondary),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('বাতিল', style: TextStyle(color: c.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'যোগ',
              style: TextStyle(color: c.primary, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (ok != true || ctrl.text.trim().isEmpty) return;
    await TaskOperations.addSubtask(parent, ctrl.text);
    if (mounted) _snack('🧩 সাব-কাজ যোগ হলো');
  }

  Future<bool> _confirmDelete(Task task) async {
    final c = AppTheme.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          '"${task.title}" মুছে ফেলবো?',
          style: TextStyle(fontSize: 16, color: c.textPrimary),
        ),
        content: Text(
          'সাব-কাজ থাকলে সেগুলোও মুছে যাবে।',
          style: TextStyle(fontSize: 13, color: c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('বাতিল', style: TextStyle(color: c.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'মুছুন',
              style: TextStyle(color: c.expense, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      await TaskOperations.deleteSubtree(task);
      if (mounted) _snack('🗑️ মুছে ফেলা হলো');
      return true;
    }
    return false;
  }

  void _showHistory(Task task) {
    final c = AppTheme.of(context);
    final list = task.historyList;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '🕰️ ইতিহাস — ${task.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              if (list.isEmpty)
                Text(
                  'এখনো কোনো পরিবর্তন নেই',
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final h = list[index];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          h.action,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: c.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          h.detail,
                          style: TextStyle(
                            fontSize: 11,
                            color: c.textSecondary,
                          ),
                        ),
                        trailing: Text(
                          _dateLabel(h.at),
                          style: TextStyle(
                            fontSize: 10.5,
                            color: c.textSecondary,
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAiTree(Task task) {
    final c = AppTheme.of(context);
    var saved = _savedTree(task);
    var loading = false;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '✨ AI গাছ — ${task.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      icon: Icon(Icons.close_rounded, color: c.textSecondary),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (saved != null)
                  Flexible(
                    child: SingleChildScrollView(
                      child: BeautifiedTreeCard(
                        raw: _taskToText(task),
                        blueprint: saved!.blueprint,
                        aiSource: saved!.source,
                        animate: false,
                      ),
                    ),
                  )
                else
                  Text(
                    'এই কাজের AI গাছ এখনো বানানো হয়নি।',
                    style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: loading
                      ? null
                      : () async {
                          setSheetState(() => loading = true);
                          try {
                            final r = await AiEnhancer.enhance(
                              _taskToText(task),
                              allowOnline: true,
                            ).timeout(const Duration(seconds: 25));
                            if (Hive.isBoxOpen('ai_trees')) {
                              AiTreeStore.save(
                                task.id,
                                r.tree,
                                task: true,
                                source: r.source,
                              );
                            }
                            saved = (blueprint: r.tree, source: r.source);
                          } catch (_) {}
                          setSheetState(() => loading = false);
                        },
                  icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                  label: Text(saved == null ? 'গাছ বানাও' : 'আবার বানাও'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _snack(String message) {
    final c = AppTheme.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, maxLines: 2, overflow: TextOverflow.ellipsis),
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.surfaceColor,
        duration: const Duration(seconds: 3),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/glass_card.dart';
import '../models/taskflow_models.dart';
import '../repositories/taskflow_repositories.dart';
import '../services/task_operations.dart';
import '../services/taskflow_board_service.dart';
import '../widgets/taskflow_filter_bar.dart';
import '../widgets/taskflow_task_card.dart';
import 'task_details_screen.dart';
import 'task_edit_screen.dart';

enum _CalendarMode { day, week, month }

/// ক্যালেন্ডার: পুরো মাস এক glass কার্ডে, আজ সোনালি ঘেরা, দিনের নিচে
/// রঙিন বিন্দু (লাল মেয়াদ পেরিয়েছে, সোনালি জরুরি/আজ, সবুজ শেষ,
/// নীল আসছে)। দিন চাপলে নিচে সেই দিনের কাজ + যোগ করা।
/// আগের সব feature রাখা: দিন/সপ্তাহ/মাস, ফিল্টার, তারিখ বদলানো
/// (reschedule), তারিখ ছাড়া কাজের আলাদা ভাগ। Mutation সব
/// [TaskOperations] দিয়ে।
class TaskflowCalendarView extends StatefulWidget {
  const TaskflowCalendarView({super.key});

  @override
  State<TaskflowCalendarView> createState() => _TaskflowCalendarViewState();
}

class _TaskflowCalendarViewState extends State<TaskflowCalendarView> {
  _CalendarMode _mode = _CalendarMode.month;
  DateTime _selected = TaskflowBoard.dayKey(DateTime.now());
  TaskflowFilter _filter = const TaskflowFilter();
  bool _showFilter = false;

  /// মাস বদলের দিক — slide animation-এর জন্য।
  int _slideDirection = 1;

  static const _gold = Color(0xFFFFC93D);
  static const _blue = Color(0xFF4DA3FF);

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        Hive.box<Task>('tasks').listenable(),
        TaskListRepository.listenable,
        ProjectRepository.listenable,
      ]),
      builder: (context, _) {
        final all = Hive.box<Task>('tasks').values.toList();
        final lists = TaskListRepository.all();
        final projects = ProjectRepository.all();
        final listNames = {for (final list in lists) list.id: list.name};
        final tags = <String>{for (final task in all) ...?task.tags}.toList()
          ..sort();
        final filtered = TaskflowBoard.applyFilter(
          all,
          _filter,
          projects: projects,
        );
        final grouped = TaskflowBoard.calendar(filtered);
        final selectedTasks =
            grouped.byDay[TaskflowBoard.dayKey(_selected)] ?? const <Task>[];

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            _toolbar(c),
            const SizedBox(height: 10),
            RepaintBoundary(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  final slide = Tween<Offset>(
                    begin: Offset(0.12 * _slideDirection, 0),
                    end: Offset.zero,
                  ).animate(animation);
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(position: slide, child: child),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey(
                    '${_mode.name}-${_selected.year}-${_selected.month}-'
                    '${_mode == _CalendarMode.month ? 0 : _selected.day}',
                  ),
                  child: switch (_mode) {
                    _CalendarMode.month => _monthCard(c, grouped.byDay),
                    _CalendarMode.week => _weekCard(c, grouped.byDay),
                    _CalendarMode.day => _dayCard(c, grouped.byDay),
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            _legend(c),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_dateLabel(_selected)} — ${selectedTasks.length}টি কাজ',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _createForSelected(context),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('কাজ যোগ', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (selectedTasks.isEmpty)
              _empty(c, 'এই তারিখে কোনো কাজ নেই। “কাজ যোগ” চেপে বসাও।')
            else
              for (final task in selectedTasks) _card(context, task, listNames),
            const SizedBox(height: 16),
            Text(
              'তারিখ ছাড়া কাজ — ${grouped.noDeadline.length}টি',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            if (grouped.noDeadline.isEmpty)
              _empty(c, 'তারিখ ছাড়া কোনো কাজ নেই।')
            else
              for (final task in grouped.noDeadline)
                _card(context, task, listNames),
            const SizedBox(height: 10),
            _filterToggle(c, lists, projects, tags),
          ],
        );
      },
    );
  }

  Widget _filterToggle(
    AppColors c,
    List<TaskList> lists,
    List<Project> projects,
    List<String> tags,
  ) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      borderRadius: BorderRadius.circular(10),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: Material(
          type: MaterialType.transparency,
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 12),
            initiallyExpanded: _showFilter,
            onExpansionChanged: (value) => setState(() => _showFilter = value),
            leading: Icon(
              Icons.filter_alt_rounded,
              size: 18,
              color: _filter.isActive ? c.primary : c.textSecondary,
            ),
            title: Text(
              _filter.isActive ? 'ফিল্টার চালু আছে' : 'খোঁজ ও ফিল্টার',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            children: [
              TaskflowFilterBar(
                filter: _filter,
                lists: lists,
                projects: projects,
                tags: tags,
                onChanged: (value) => setState(() => _filter = value),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, Task task, Map<String, String> listNames) {
    return RepaintBoundary(
      child: TaskflowTaskCard(
        task: task,
        listName: listNames[task.listId?.trim()],
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => TaskDetailsScreen(taskId: task.id)),
        ),
        onEdit: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => TaskEditScreen(taskId: task.id)),
        ),
        onToggleComplete: () =>
            TaskOperations.setCompleted(task, !task.isCompleted),
        onReschedule: () => _reschedule(context, task),
      ),
    );
  }

  Widget _toolbar(AppColors c) {
    return Row(
      children: [
        IconButton(
          tooltip: 'আগের',
          visualDensity: VisualDensity.compact,
          onPressed: () => _shiftBy(-1),
          icon: Icon(Icons.chevron_left_rounded, color: c.textPrimary),
        ),
        Expanded(
          child: Text(
            _titleLabel(),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
        ),
        IconButton(
          tooltip: 'পরের',
          visualDensity: VisualDensity.compact,
          onPressed: () => _shiftBy(1),
          icon: Icon(Icons.chevron_right_rounded, color: c.textPrimary),
        ),
        TextButton(
          onPressed: () => setState(() {
            _slideDirection = -1;
            _selected = TaskflowBoard.dayKey(DateTime.now());
          }),
          child: const Text('আজ', style: TextStyle(fontSize: 12)),
        ),
        PopupMenuButton<_CalendarMode>(
          tooltip: 'ভিউ বাছো',
          initialValue: _mode,
          onSelected: (value) => setState(() => _mode = value),
          itemBuilder: (context) => const [
            PopupMenuItem(value: _CalendarMode.day, child: Text('দিন')),
            PopupMenuItem(value: _CalendarMode.week, child: Text('সপ্তাহ')),
            PopupMenuItem(value: _CalendarMode.month, child: Text('মাস')),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(switch (_mode) {
                  _CalendarMode.day => 'দিন',
                  _CalendarMode.week => 'সপ্তাহ',
                  _CalendarMode.month => 'মাস',
                }, style: TextStyle(fontSize: 12, color: c.textSecondary)),
                Icon(
                  Icons.arrow_drop_down_rounded,
                  size: 16,
                  color: c.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _shiftBy(int direction) {
    setState(() {
      _slideDirection = direction;
      _selected = switch (_mode) {
        _CalendarMode.day => _selected.add(Duration(days: direction)),
        _CalendarMode.week => _selected.add(Duration(days: 7 * direction)),
        _CalendarMode.month => _shiftMonth(_selected, direction),
      };
    });
  }

  /// মাস বদলালে দিন আটকে রাখে (৩১ জানুয়ারি → ফেব্রুয়ারির শেষ দিন)।
  DateTime _shiftMonth(DateTime from, int direction) {
    final target = DateTime(from.year, from.month + direction, 1);
    final lastDay = DateTime(target.year, target.month + 1, 0).day;
    return DateTime(
      target.year,
      target.month,
      from.day > lastDay ? lastDay : from.day,
    );
  }

  String _titleLabel() {
    const months = [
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
    return '${months[_selected.month - 1]} ${_selected.year}';
  }

  String _dateLabel(DateTime day) {
    const weekdays = ['সোম', 'মঙ্গল', 'বুধ', 'বৃহস্পতি', 'শুক্র', 'শনি', 'রবি'];
    final today = TaskflowBoard.isSameDay(day, DateTime.now());
    return '${weekdays[day.weekday - 1]} ${day.day}/${day.month}/${day.year}'
        '${today ? ' · আজ' : ''}';
  }

  Widget _legend(AppColors c) {
    Widget item(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 10, color: c.textSecondary)),
      ],
    );
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        item(c.expense, 'মেয়াদ পেরিয়েছে'),
        item(_gold, 'জরুরি / আজ'),
        item(c.lowPriority, 'শেষ'),
        item(_blue, 'আসছে'),
      ],
    );
  }

  Widget _weekdayHeader(AppColors c) {
    const labels = ['সো', 'ম', 'বু', 'বৃ', 'শু', 'শ', 'র'];
    return Row(
      children: [
        for (final label in labels)
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: c.textSecondary,
              ),
            ),
          ),
      ],
    );
  }

  Widget _monthCard(AppColors c, Map<DateTime, List<Task>> byDay) {
    final days = TaskflowBoard.monthGrid(_selected);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
      borderRadius: BorderRadius.circular(12),
      accent: _gold,
      child: Column(
        children: [
          _weekdayHeader(c),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              childAspectRatio: 0.92,
            ),
            itemCount: days.length,
            itemBuilder: (context, index) =>
                _dayCell(c, days[index], byDay, dimOtherMonth: true),
          ),
        ],
      ),
    );
  }

  Widget _weekCard(AppColors c, Map<DateTime, List<Task>> byDay) {
    final days = TaskflowBoard.weekOf(_selected);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
      borderRadius: BorderRadius.circular(12),
      accent: _gold,
      child: Column(
        children: [
          _weekdayHeader(c),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final day in days)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: SizedBox(height: 56, child: _dayCell(c, day, byDay)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dayCard(AppColors c, Map<DateTime, List<Task>> byDay) {
    final tasks = byDay[TaskflowBoard.dayKey(_selected)] ?? const <Task>[];
    final isToday = TaskflowBoard.isSameDay(_selected, DateTime.now());
    return GlassCard(
      padding: const EdgeInsets.all(16),
      borderRadius: BorderRadius.circular(12),
      accent: isToday ? _gold : null,
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isToday ? _gold : c.textSecondary.withValues(alpha: 0.3),
                width: isToday ? 2.2 : 1,
              ),
              color: isToday ? _gold.withValues(alpha: 0.14) : null,
            ),
            child: Text(
              '${_selected.day}',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _dateLabel(_selected),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  tasks.isEmpty
                      ? 'এই দিনে কাজ নেই'
                      : '${tasks.length}টি কাজ · '
                            '${tasks.where((t) => t.isCompleted).length}টি শেষ',
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
                const SizedBox(height: 6),
                _dots(c, tasks, _selected),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _dotColor(AppColors c, TaskDayDot dot) => switch (dot) {
    TaskDayDot.overdue => c.expense,
    TaskDayDot.urgentOrToday => _gold,
    TaskDayDot.done => c.lowPriority,
    TaskDayDot.upcoming => _blue,
  };

  Widget _dots(AppColors c, List<Task> tasks, DateTime day) {
    final dots = TaskflowBoard.dayDots(tasks, day);
    if (dots.isEmpty) return const SizedBox(height: 7);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final dot in dots)
          Padding(
            padding: const EdgeInsets.only(right: 3),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _dotColor(c, dot),
              ),
            ),
          ),
      ],
    );
  }

  Widget _dayCell(
    AppColors c,
    DateTime day,
    Map<DateTime, List<Task>> byDay, {
    bool dimOtherMonth = false,
  }) {
    final tasks = byDay[TaskflowBoard.dayKey(day)] ?? const <Task>[];
    final isToday = TaskflowBoard.isSameDay(day, DateTime.now());
    final isSelected = TaskflowBoard.isSameDay(day, _selected);
    final dim = dimOtherMonth && day.month != _selected.month;
    return Semantics(
      button: true,
      label:
          '${day.day}/${day.month}${isToday ? ' আজ' : ''}'
          '${tasks.isEmpty ? '' : ' ${tasks.length}টি কাজ'}',
      child: GestureDetector(
        onTap: () => setState(() => _selected = TaskflowBoard.dayKey(day)),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: isSelected
                ? c.primary.withValues(alpha: 0.24)
                : isToday
                ? _gold.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isToday
                  ? _gold
                  : isSelected
                  ? c.primary.withValues(alpha: 0.7)
                  : c.textSecondary.withValues(alpha: dim ? 0.06 : 0.12),
              width: isToday ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isToday || isSelected
                      ? FontWeight.w800
                      : FontWeight.w500,
                  color: dim
                      ? c.textSecondary.withValues(alpha: 0.45)
                      : isToday
                      ? _gold
                      : c.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              _dots(c, tasks, day),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(AppColors c, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(text, style: TextStyle(fontSize: 12, color: c.textSecondary)),
    );
  }

  Future<void> _createForSelected(BuildContext context) async {
    final controller = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${_dateLabel(_selected)}-এর কাজ'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'কাজের নাম'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('বাতিল'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('যোগ করো'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.isEmpty) return;
    // End of the selected local day, so the task is not born overdue.
    final deadline = DateTime(
      _selected.year,
      _selected.month,
      _selected.day,
      23,
      59,
    );
    await TaskOperations.createTask(
      title: title,
      deadline: deadline,
      historyDetail: 'ক্যালেন্ডার থেকে যোগ হলো',
    );
  }

  Future<void> _reschedule(BuildContext context, Task task) async {
    final current = task.deadline;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? _selected,
      firstDate: DateTime(DateTime.now().year - 2),
      lastDate: DateTime(DateTime.now().year + 3),
    );
    if (picked == null) return;
    // Preserve the existing time of day; only the date changes.
    final next = DateTime(
      picked.year,
      picked.month,
      picked.day,
      current?.hour ?? 23,
      current?.minute ?? 59,
      current?.second ?? 0,
    );
    await TaskOperations.reschedule(
      task,
      next,
      reason: 'ক্যালেন্ডার থেকে তারিখ বদলানো হলো',
    );
  }
}

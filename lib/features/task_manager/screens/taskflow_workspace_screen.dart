import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/glass_card.dart';
import '../../../../widgets/ocean_background.dart';
import '../../../../widgets/search_sheet.dart';
import '../../../../widgets/slim_glass_card.dart';
import '../models/taskflow_models.dart';
import '../repositories/taskflow_repositories.dart';
import '../services/task_copy_text.dart';
import '../services/task_operations.dart';
import '../services/taskflow_link_service.dart';
import '../services/taskflow_workspace_service.dart';
import 'task_details_screen.dart';
import 'taskflow_calendar_screen.dart';
import 'taskflow_kanban_screen.dart';
import 'taskflow_focus_screen.dart';
import 'taskflow_planner_screen.dart';
import 'taskflow_reminders_screen.dart';
import 'taskflow_templates_screen.dart';
import 'task_edit_center_screen.dart';
import 'task_edit_screen.dart';
import 'task_quick_capture_sheet.dart';
import 'task_recycle_bin_screen.dart';
import 'task_today_view.dart';

/// কাজ পর্দা — সহজ ৫ chip: আজ / ক্যালেন্ডার / বোর্ড / লক্ষ্য / আরও।
///
/// "আরও" চাপলে glass grid-এ বাকি সব view (ওভারভিউ, তালিকা, প্রকল্প,
/// সব কাজ, reminder, template, planner, focus, recycle bin,
/// Edit Center) — কোনো feature বাদ নয়, শুধু প্রথম পর্দা হালকা।
/// প্রতিটি view আগের মতোই [TaskOperations] দিয়ে mutation করে।
class TaskflowWorkspaceScreen extends StatefulWidget {
  /// main tab-এর ভেতরে বসলে back বোতাম লাগে না।
  final bool embedded;

  const TaskflowWorkspaceScreen({super.key, this.embedded = false});

  @override
  State<TaskflowWorkspaceScreen> createState() =>
      _TaskflowWorkspaceScreenState();
}

enum _WsTab {
  today,
  calendar,
  board,
  goals,
  overview,
  lists,
  projects,
  tasks,
  reminders,
  templates,
  planner,
  focus,
  recycle,
  editCenter,
}

const _moreTabs = <_WsTab>{
  _WsTab.overview,
  _WsTab.lists,
  _WsTab.projects,
  _WsTab.tasks,
  _WsTab.reminders,
  _WsTab.templates,
  _WsTab.planner,
  _WsTab.focus,
  _WsTab.recycle,
  _WsTab.editCenter,
};

String _tabLabel(_WsTab tab) => switch (tab) {
  _WsTab.today => 'আজ',
  _WsTab.calendar => 'ক্যালেন্ডার',
  _WsTab.board => 'বোর্ড',
  _WsTab.goals => 'লক্ষ্য',
  _WsTab.overview => 'ওভারভিউ',
  _WsTab.lists => 'তালিকা',
  _WsTab.projects => 'প্রকল্প',
  _WsTab.tasks => 'সব কাজ',
  _WsTab.reminders => 'রিমাইন্ডার',
  _WsTab.templates => 'টেমপ্লেট',
  _WsTab.planner => 'পরিকল্পনা',
  _WsTab.focus => 'ফোকাস',
  _WsTab.recycle => 'রিসাইকেল বিন',
  _WsTab.editCenter => 'Edit Center',
};

class _TaskflowWorkspaceScreenState extends State<TaskflowWorkspaceScreen> {
  _WsTab _tab = _WsTab.today;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: c.background,
      body: OceanBackground(
        child: SafeArea(
          child: Column(
            children: [
              _header(c),
              _chipBar(c),
              Expanded(
                child: IndexedStack(
                  index: _tab.index,
                  children: [
                    const RepaintBoundary(child: TaskTodayView()),
                    const RepaintBoundary(child: TaskflowCalendarView()),
                    const RepaintBoundary(child: TaskflowKanbanView()),
                    const RepaintBoundary(child: _GoalsView()),
                    const RepaintBoundary(child: _OverviewView()),
                    const RepaintBoundary(child: _ListsView()),
                    const RepaintBoundary(child: _ProjectsView()),
                    const RepaintBoundary(child: _TasksView()),
                    const RepaintBoundary(child: TaskflowRemindersView()),
                    const RepaintBoundary(child: TaskflowTemplatesView()),
                    const RepaintBoundary(child: TaskflowPlannerView()),
                    const RepaintBoundary(child: TaskflowFocusView()),
                    const RepaintBoundary(
                      child: TaskRecycleBinScreen(embedded: true),
                    ),
                    const RepaintBoundary(
                      child: TaskEditCenterScreen(embedded: true),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(AppColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 8, 0),
      child: Row(
        children: [
          if (!widget.embedded)
            IconButton(
              tooltip: 'ফিরে যাও',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: Icon(
                Icons.arrow_back_rounded,
                color: c.textPrimary,
                size: 22,
              ),
            )
          else
            const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'কাজ',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    _moreTabs.contains(_tab)
                        ? 'আরও · ${_tabLabel(_tab)}'
                        : _tabLabel(_tab),
                    key: ValueKey(_tab),
                    style: TextStyle(fontSize: 11, color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'দ্রুত ক্যাপচার',
            onPressed: _openCapture,
            icon: Icon(Icons.bolt_rounded, color: c.mediumPriority, size: 22),
          ),
          IconButton(
            tooltip: 'Edit Center',
            onPressed: () => setState(() => _tab = _WsTab.editCenter),
            icon: Icon(
              Icons.dashboard_customize_rounded,
              color: c.textSecondary,
              size: 21,
            ),
          ),
          IconButton(
            tooltip: 'স্মার্ট খোঁজ',
            onPressed: _openSearch,
            icon: Icon(
              Icons.manage_search_rounded,
              color: c.textSecondary,
              size: 21,
            ),
          ),
        ],
      ),
    );
  }

  Widget _chipBar(AppColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: Row(
        children: [
          _chip(c, _WsTab.today, Icons.today_rounded),
          _chip(c, _WsTab.calendar, Icons.calendar_month_rounded),
          _chip(c, _WsTab.board, Icons.view_kanban_rounded),
          _chip(c, _WsTab.goals, Icons.flag_rounded),
          _moreChip(c),
        ],
      ),
    );
  }

  Widget _chip(AppColors c, _WsTab tab, IconData icon) {
    final selected = _tab == tab;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(right: 7),
        child: GestureDetector(
          onTap: () => setState(() => _tab = tab),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: selected
                  ? c.primary.withValues(alpha: 0.2)
                  : c.cardColor.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected
                    ? c.primary.withValues(alpha: 0.8)
                    : c.textSecondary.withValues(alpha: 0.14),
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: selected ? c.primary : c.textSecondary,
                ),
                const SizedBox(height: 3),
                Text(
                  _tabLabel(tab),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    color: selected ? c.primary : c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _moreChip(AppColors c) {
    final selected = _moreTabs.contains(_tab);
    return Expanded(
      child: GestureDetector(
        onTap: _openMore,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? c.primary.withValues(alpha: 0.2)
                : c.cardColor.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? c.primary.withValues(alpha: 0.8)
                  : c.textSecondary.withValues(alpha: 0.14),
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.grid_view_rounded,
                size: 17,
                color: selected ? c.primary : c.textSecondary,
              ),
              const SizedBox(height: 3),
              Text(
                'আরও',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                  color: selected ? c.primary : c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openMore() {
    final c = AppTheme.of(context);
    final items =
        <({_WsTab tab, IconData icon, String subtitle, Color accent})>[
          (
            tab: _WsTab.overview,
            icon: Icons.dashboard_rounded,
            subtitle: 'আজকের অগ্রগতি',
            accent: c.primary,
          ),
          (
            tab: _WsTab.lists,
            icon: Icons.list_alt_rounded,
            subtitle: 'আমার তালিকাগুলো',
            accent: c.secondary,
          ),
          (
            tab: _WsTab.projects,
            icon: Icons.work_outline_rounded,
            subtitle: 'লক্ষ্যের প্রকল্প',
            accent: c.glow,
          ),
          (
            tab: _WsTab.tasks,
            icon: Icons.account_tree_outlined,
            subtitle: 'খোঁজ, ফিল্টার, গাছ',
            accent: c.primary,
          ),
          (
            tab: _WsTab.reminders,
            icon: Icons.notifications_active_outlined,
            subtitle: 'স্মার্ট reminder',
            accent: c.mediumPriority,
          ),
          (
            tab: _WsTab.templates,
            icon: Icons.bookmarks_outlined,
            subtitle: 'বারবারের কাজ',
            accent: c.secondary,
          ),
          (
            tab: _WsTab.planner,
            icon: Icons.auto_awesome_rounded,
            subtitle: 'AI পরিকল্পনা',
            accent: c.glow,
          ),
          (
            tab: _WsTab.focus,
            icon: Icons.timer_rounded,
            subtitle: 'মনোযোগ সেশন',
            accent: c.lowPriority,
          ),
          (
            tab: _WsTab.recycle,
            icon: Icons.restore_from_trash_rounded,
            subtitle: 'মোছা কাজ ফেরাও',
            accent: c.expense,
          ),
          (
            tab: _WsTab.editCenter,
            icon: Icons.dashboard_customize_rounded,
            subtitle: 'সব সম্পাদনা এক জায়গায়',
            accent: c.primary,
          ),
        ];
    const decors = CardDecor.values;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => SafeArea(
        child: Container(
          height: MediaQuery.of(sheetCtx).size.height * 0.72,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: c.surfaceColor.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.14),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'আরও',
                      style: TextStyle(
                        fontSize: 17,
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
              const SizedBox(height: 6),
              Expanded(
                child: GridView.builder(
                  physics: const BouncingScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 9,
                    crossAxisSpacing: 9,
                    mainAxisExtent: 62,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final selected = _tab == item.tab;
                    return SlimGlassCard(
                      icon: item.icon,
                      title: _tabLabel(item.tab),
                      subtitle: selected ? '● এখন খোলা আছে' : item.subtitle,
                      accent: item.accent,
                      decor: decors[index % decors.length],
                      order: index,
                      radius: 10,
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        setState(() => _tab = item.tab);
                      },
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

  void _openCapture() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const TaskQuickCaptureSheet(),
    );
  }

  void _openSearch() {
    final c = AppTheme.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (_) => const SearchSheet(),
    );
  }
}

// ── Shared helpers ──────────────────────────────────────────────────────────

String _statusLabel(String? status) => switch (status?.trim()) {
  'done' => 'শেষ',
  'in_progress' => 'চলছে',
  'blocked' => 'আটকে',
  'waiting' => 'অপেক্ষায়',
  _ => 'বাকি',
};

Color _statusColor(AppColors c, String? status) => switch (status?.trim()) {
  'blocked' => c.expense,
  'in_progress' => c.secondary,
  'waiting' => c.mediumPriority,
  'done' => c.lowPriority,
  _ => c.textSecondary,
};

bool _isOverdue(Task task) =>
    !task.isCompleted &&
    !task.archived &&
    task.deadline != null &&
    task.deadline!.isBefore(DateTime.now());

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

class _ProgressBar extends StatelessWidget {
  final double value;
  final Color color;
  final double height;

  const _ProgressBar({
    required this.value,
    required this.color,
    this.height = 6,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: height,
        backgroundColor: c.textSecondary.withValues(alpha: 0.14),
        color: color,
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final String text;
  final IconData icon;

  const _EmptyHint({required this.text, this.icon = Icons.inbox_rounded});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      child: Column(
        children: [
          Icon(icon, size: 34, color: c.textSecondary.withValues(alpha: 0.4)),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _TaskLine extends StatelessWidget {
  final Task task;
  final VoidCallback onComplete;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final double indent;

  const _TaskLine({
    required this.task,
    required this.onComplete,
    required this.onOpen,
    required this.onEdit,
    this.indent = 0,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final overdue = _isOverdue(task);
    final blocked = task.status?.trim() == 'blocked';
    final accent = task.isCompleted
        ? c.lowPriority
        : blocked
        ? c.expense
        : overdue
        ? c.expense
        : task.priority >= 2
        ? c.highPriority
        : null;
    return Padding(
      padding: EdgeInsets.only(left: indent, bottom: 8),
      child: GestureDetector(
        onLongPress: () => _showTaskQuickOptions(context, task, onOpen, onEdit),
        child: GlassCard(
        padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
        borderRadius: BorderRadius.circular(10),
        accent: accent,
        onTap: onOpen,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: true,
              label: task.isCompleted ? 'আবার খোলো' : 'শেষ করো',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onComplete,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: task.isCompleted
                          ? c.lowPriority
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: task.isCompleted
                            ? c.lowPriority
                            : c.textSecondary,
                        width: 1.8,
                      ),
                    ),
                    child: task.isCompleted
                        ? const Icon(
                            Icons.check_rounded,
                            size: 13,
                            color: Colors.white,
                          )
                        : null,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: task.priority >= 2
                          ? FontWeight.w700
                          : FontWeight.w600,
                      color: task.isCompleted ? c.textSecondary : c.textPrimary,
                      decoration: task.isCompleted
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 5,
                    runSpacing: 3,
                    children: [
                      _badge(
                        c,
                        _statusLabel(task.status),
                        _statusColor(c, task.status),
                      ),
                      if (blocked) _badge(c, '⛔ ব্লকড', c.expense),
                      if (task.deadline != null)
                        _badge(
                          c,
                          '${overdue ? '⏰ ' : ''}${_dateLabel(task.deadline)}',
                          overdue ? c.expense : c.secondary,
                        ),
                      if (task.priority >= 2)
                        _badge(c, '🔥 জরুরি', c.highPriority),
                      for (final tag in (task.tags ?? const <String>[]).take(2))
                        _badge(c, '#$tag', c.glow),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Edit Center',
              visualDensity: VisualDensity.compact,
              onPressed: onEdit,
              icon: Icon(
                Icons.edit_outlined,
                size: 17,
                color: c.textSecondary.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _badge(AppColors c, String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.3)),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: color),
    ),
  );
}

/// কাজের সারিতে লম্বা চাপ: copyসহ quick option।
void _showTaskQuickOptions(
  BuildContext context,
  Task task,
  VoidCallback onOpen,
  VoidCallback onEdit,
) {
  final c = AppTheme.of(context);
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.surfaceColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(Icons.content_copy_rounded, color: c.glow),
            title: const Text('লেখা কপি'),
            subtitle: const Text('শিরোনাম ও বর্ণনা clipboard-এ'),
            onTap: () async {
              Navigator.pop(sheetCtx);
              await copyTaskText(taskPlainText(task));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('📋 লেখা কপি হয়েছে')),
                );
              }
            },
          ),
          ListTile(
            leading: Icon(Icons.copy_all_rounded, color: c.glow),
            title: const Text('বিস্তারিত কপি'),
            subtitle: const Text('ডেডলাইন, আইটেম, সাব-কাজসহ সব'),
            onTap: () async {
              Navigator.pop(sheetCtx);
              await copyTaskText(
                taskDetailText(
                  task,
                  children: TaskOperations.childrenOf(task.id),
                ),
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('📋 বিস্তারিত কপি হয়েছে')),
                );
              }
            },
          ),
          ListTile(
            leading: Icon(Icons.open_in_new_rounded, color: c.glow),
            title: const Text('খুলুন'),
            onTap: () {
              Navigator.pop(sheetCtx);
              onOpen();
            },
          ),
          ListTile(
            leading: Icon(Icons.edit_outlined, color: c.glow),
            title: const Text('সম্পাদনা'),
            onTap: () {
              Navigator.pop(sheetCtx);
              onEdit();
            },
          ),
        ],
      ),
    ),
  );
}

void _openDetails(BuildContext context, Task task) {
  Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => TaskDetailsScreen(taskId: task.id)));
}

void _openEditor(BuildContext context, Task task) {
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => TaskEditScreen(taskId: task.id)));
}

Future<void> _toggle(BuildContext context, Task task) async {
  await TaskOperations.setCompleted(task, !task.isCompleted);
}

// ── Overview ────────────────────────────────────────────────────────────────

class _OverviewView extends StatelessWidget {
  const _OverviewView();

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return ValueListenableBuilder<Box<Task>>(
      valueListenable: Hive.box<Task>('tasks').listenable(),
      builder: (context, box, _) {
        final tasks = box.values.toList();
        final overdue = TaskflowWorkspace.overdue(tasks);
        final today = TaskflowWorkspace.dueToday(tasks);
        final upcoming = TaskflowWorkspace.upcoming(tasks);
        final progress = TaskflowWorkspace.todayProgress(tasks);
        final ratio = progress.total == 0
            ? 0.0
            : progress.done / progress.total;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            GlassCard(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              borderRadius: BorderRadius.circular(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'আজকের অগ্রগতি',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${progress.done}/${progress.total}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: c.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _ProgressBar(value: ratio, color: c.primary),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _stat(c, 'ওভারডিউ', overdue.length, c.expense),
                      _stat(c, 'আজ', today.length, c.secondary),
                      _stat(c, 'সামনের', upcoming.length, c.mediumPriority),
                      _stat(
                        c,
                        'শেষ',
                        tasks.where((t) => t.isCompleted).length,
                        c.lowPriority,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _quickActions(context, c),
            if (overdue.isNotEmpty) ...[
              _sectionTitle(c, '🚨 ওভারডিউ', overdue.length),
              for (final task in overdue.take(4)) _line(context, task),
            ],
            if (today.isNotEmpty) ...[
              _sectionTitle(c, '📅 আজ', today.length),
              for (final task in today.take(4)) _line(context, task),
            ],
            if (upcoming.isNotEmpty) ...[
              _sectionTitle(c, '⏭️ সামনের ৭ দিন', upcoming.length),
              for (final task in upcoming.take(4)) _line(context, task),
            ],
            if (overdue.isEmpty && today.isEmpty && upcoming.isEmpty)
              const _EmptyHint(
                text: 'আজ কোনো কাজ নেই। ⚡ চেপে দ্রুত নতুন কাজ যোগ করো।',
                icon: Icons.task_alt_rounded,
              ),
          ],
        );
      },
    );
  }

  Widget _stat(AppColors c, String label, int value, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(
            '$value',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          Text(label, style: TextStyle(fontSize: 9.5, color: c.textSecondary)),
        ],
      ),
    );
  }

  Widget _quickActions(BuildContext context, AppColors c) {
    final actions = <({IconData icon, String label, VoidCallback run})>[
      (
        icon: Icons.bolt_rounded,
        label: 'ক্যাপচার',
        run: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => const TaskQuickCaptureSheet(),
        ),
      ),
      (
        icon: Icons.tune_rounded,
        label: 'Edit Center',
        run: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const TaskEditCenterScreen())),
      ),
      (
        icon: Icons.add_task_rounded,
        label: 'দ্রুত যোগ',
        run: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => const TaskQuickCaptureSheet(),
        ),
      ),
    ];
    return SizedBox(
      height: 62,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: actions.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, index) {
          final action = actions[index];
          return SizedBox(
            width: 178,
            child: SlimGlassCard(
              icon: action.icon,
              title: action.label,
              subtitle: 'চাপ দিলেই খুলবে',
              accent: c.glow,
              decor: CardDecor.butterfly,
              order: index,
              radius: 10,
              onTap: action.run,
            ),
          );
        },
      ),
    );
  }

  Widget _sectionTitle(AppColors c, String title, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(fontSize: 11, color: c.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, Task task) {
    return _TaskLine(
      task: task,
      onComplete: () => _toggle(context, task),
      onOpen: () => _openDetails(context, task),
      onEdit: () => _openEditor(context, task),
    );
  }
}

// ── My Lists ────────────────────────────────────────────────────────────────

class _ListsView extends StatefulWidget {
  const _ListsView();

  @override
  State<_ListsView> createState() => _ListsViewState();
}

enum _ListSort { order, name, progress, newest }

class _ListsViewState extends State<_ListsView> {
  final _search = TextEditingController();
  String _query = '';
  bool _showArchived = false;
  _ListSort _sort = _ListSort.order;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        Hive.box<Task>('tasks').listenable(),
        TaskListRepository.listenable,
      ]),
      builder: (context, _) {
        final tasks = Hive.box<Task>('tasks').values.toList();
        final lists = TaskListRepository.all()
            .where((list) => _showArchived || !list.archived)
            .where(
              (list) =>
                  _query.isEmpty ||
                  list.name.toLowerCase().contains(_query.toLowerCase()),
            )
            .toList();
        // Organize: the stored order is the default; the user can also
        // sort by name, completion progress or newest first.
        lists.sort((a, b) {
          switch (_sort) {
            case _ListSort.order:
              final byOrder = a.order.compareTo(b.order);
              return byOrder != 0
                  ? byOrder
                  : a.createdAt.compareTo(b.createdAt);
            case _ListSort.name:
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            case _ListSort.progress:
              double ratio(TaskList list) {
                final p = TaskflowWorkspace.progress(
                  TaskflowWorkspace.tasksForList(list.id, tasks),
                );
                return p.total == 0 ? 0 : p.done / p.total;
              }

              return ratio(b).compareTo(ratio(a));
            case _ListSort.newest:
              return b.createdAt.compareTo(a.createdAt);
          }
        });

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    onChanged: (value) => setState(() => _query = value.trim()),
                    style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'তালিকা খোঁজো…',
                      hintStyle: TextStyle(
                        fontSize: 12,
                        color: c.textSecondary,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: c.textSecondary,
                      ),
                      filled: true,
                      fillColor: c.cardColor.withValues(alpha: 0.6),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _createList,
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('নতুন', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  '${lists.length}টি তালিকা',
                  style: TextStyle(fontSize: 11, color: c.textSecondary),
                ),
                const Spacer(),
                PopupMenuButton<_ListSort>(
                  tooltip: 'তালিকা সাজাও',
                  initialValue: _sort,
                  onSelected: (value) => setState(() => _sort = value),
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: _ListSort.order,
                      child: Text('সাজানো ক্রমে'),
                    ),
                    PopupMenuItem(value: _ListSort.name, child: Text('নামে')),
                    PopupMenuItem(
                      value: _ListSort.progress,
                      child: Text('অগ্রগতিতে'),
                    ),
                    PopupMenuItem(
                      value: _ListSort.newest,
                      child: Text('নতুন আগে'),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.sort_rounded,
                          size: 16,
                          color: c.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'সাজাও',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      setState(() => _showArchived = !_showArchived),
                  child: Text(
                    _showArchived ? 'আর্কাইভ লুকাও' : 'আর্কাইভ দেখাও',
                    style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                  ),
                ),
              ],
            ),
            if (lists.isEmpty)
              const _EmptyHint(
                text: 'কোনো TaskList নেই। “নতুন” চেপে তালিকা বানাও।',
                icon: Icons.list_alt_rounded,
              ),
            for (final list in lists) _listCard(context, c, list, tasks),
          ],
        );
      },
    );
  }

  Widget _listCard(
    BuildContext context,
    AppColors c,
    TaskList list,
    List<Task> tasks,
  ) {
    final scoped = TaskflowWorkspace.tasksForList(list.id, tasks);
    final progress = TaskflowWorkspace.progress(scoped);
    final ratio = progress.total == 0 ? 0.0 : progress.done / progress.total;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      borderRadius: BorderRadius.circular(10),
      margin: const EdgeInsets.only(bottom: 10),
      onTap: () => _openList(context, list, tasks),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(Icons.list_alt_rounded, size: 17, color: c.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        list.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      '${progress.done}/${progress.total}',
                      style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _ProgressBar(value: ratio, color: c.primary, height: 4),
              ],
            ),
          ),
          IconButton(
            tooltip: 'তালিকা কপি',
            visualDensity: VisualDensity.compact,
            onPressed: () async {
              await copyTaskText(taskListText(list.name, scoped));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('📋 তালিকা কপি হয়েছে')),
                );
              }
            },
            icon: Icon(
              Icons.content_copy_rounded,
              size: 17,
              color: c.textSecondary,
            ),
          ),
          IconButton(
            tooltip: 'তালিকা সম্পাদনা',
            visualDensity: VisualDensity.compact,
            onPressed: () => _editList(list),
            icon: Icon(Icons.tune_rounded, size: 17, color: c.textSecondary),
          ),
        ],
      ),
    );
  }

  Future<void> _createList() async {
    final name = await _askName('নতুন তালিকা', 'তালিকার নাম');
    if (name == null) return;
    await TaskListRepository.save(
      TaskList(
        id: '',
        name: name,
        order: TaskListRepository.all().length,
        createdAt: DateTime.now(),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _editList(TaskList list) async {
    final c = AppTheme.of(context);
    final name = TextEditingController(text: list.name);
    final description = TextEditingController(text: list.description);
    String? parentId = list.parentListId;
    var archived = list.archived;
    final others = TaskListRepository.all()
        .where((other) => other.id != list.id)
        .toList();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: c.surfaceColor,
          title: Text(
            'তালিকা সম্পাদনা',
            style: TextStyle(fontSize: 15, color: c.textPrimary),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  style: TextStyle(fontSize: 13, color: c.textPrimary),
                  decoration: const InputDecoration(labelText: 'নাম'),
                ),
                TextField(
                  controller: description,
                  style: TextStyle(fontSize: 12, color: c.textPrimary),
                  decoration: const InputDecoration(labelText: 'বর্ণনা'),
                ),
                DropdownButtonFormField<String?>(
                  initialValue: parentId,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('মূল তালিকা'),
                    ),
                    for (final other in others)
                      DropdownMenuItem<String?>(
                        value: other.id,
                        child: Text(other.name),
                      ),
                  ],
                  onChanged: (value) => setDialogState(() => parentId = value),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('আর্কাইভ', style: TextStyle(fontSize: 12)),
                  value: archived,
                  onChanged: (value) => setDialogState(() => archived = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('বাতিল'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('সেভ'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    if (name.text.trim().isEmpty) return;
    await TaskListRepository.save(
      TaskList(
        id: list.id,
        name: name.text.trim(),
        description: description.text.trim(),
        parentListId: parentId == list.id ? null : parentId,
        order: list.order,
        archived: archived,
        createdAt: list.createdAt,
        updatedAt: DateTime.now(),
        schema: list.schema,
        extra: list.extra,
      ),
    );
    if (mounted) setState(() {});
  }

  Future<String?> _askName(String title, String hint) async {
    final c = AppTheme.of(context);
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          title,
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: TextStyle(fontSize: 13, color: c.textPrimary),
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (value) => Navigator.pop(ctx, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('বাতিল'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('তৈরি'),
          ),
        ],
      ),
    );
    return (result == null || result.isEmpty) ? null : result;
  }

  void _openList(BuildContext context, TaskList list, List<Task> tasks) {
    final c = AppTheme.of(context);
    final scoped = TaskflowWorkspace.tasksForList(list.id, tasks);
    final progress = TaskflowWorkspace.progress(scoped);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.72,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        list.name,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      '${progress.done}/${progress.total}',
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(Icons.close_rounded, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              if (list.description.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      list.description,
                      style: TextStyle(fontSize: 11, color: c.textSecondary),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Expanded(
                child: scoped.isEmpty
                    ? const _EmptyHint(
                        text: 'এই তালিকায় এখনো কাজ নেই। Edit Center থেকে কাজ যোগ করো।',
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        children: [
                          for (final task in scoped)
                            _TaskLine(
                              task: task,
                              onComplete: () => _toggle(ctx, task),
                              onOpen: () => _openDetails(ctx, task),
                              onEdit: () => _openEditor(ctx, task),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Projects ────────────────────────────────────────────────────────────────

class _ProjectsView extends StatefulWidget {
  const _ProjectsView();

  @override
  State<_ProjectsView> createState() => _ProjectsViewState();
}

class _ProjectsViewState extends State<_ProjectsView> {
  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        Hive.box<Task>('tasks').listenable(),
        ProjectRepository.listenable,
        GoalRepository.listenable,
      ]),
      builder: (context, _) {
        final tasks = Hive.box<Task>('tasks').values.toList();
        final projects = ProjectRepository.all();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _createProject,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text(
                  'নতুন প্রজেক্ট',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ),
            if (projects.isEmpty)
              const _EmptyHint(
                text: 'কোনো প্রজেক্ট নেই। একটি লক্ষ্যের সাথে প্রজেক্ট বানাও।',
                icon: Icons.work_outline_rounded,
              ),
            for (final project in projects)
              _projectCard(context, c, project, tasks),
          ],
        );
      },
    );
  }

  Widget _projectCard(
    BuildContext context,
    AppColors c,
    Project project,
    List<Task> tasks,
  ) {
    final linked = TaskflowWorkspace.tasksForProject(project, tasks);
    final progress = TaskflowWorkspace.progress(linked);
    final ratio = progress.total == 0 ? 0.0 : progress.done / progress.total;
    final goal = TaskflowLinkService.goalOfProject(project);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      borderRadius: BorderRadius.circular(10),
      margin: const EdgeInsets.only(bottom: 10),
      onTap: () => _openProject(context, project, tasks),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.work_outline_rounded, size: 17, color: c.secondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  project.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
              Text(
                '${progress.done}/${progress.total}',
                style: TextStyle(fontSize: 10.5, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _ProgressBar(value: ratio, color: c.secondary, height: 4),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (goal != null)
                Text(
                  '🎯 ${goal.title}',
                  style: TextStyle(fontSize: 10, color: c.textSecondary),
                ),
              Text(
                'Status: ${project.status}',
                style: TextStyle(fontSize: 10, color: c.textSecondary),
              ),
              if (progress.total == 0)
                Text(
                  'লিস্ট যোগ করে কাজ লিংক করো',
                  style: TextStyle(fontSize: 10, color: c.mediumPriority),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _createProject() async {
    final c = AppTheme.of(context);
    final name = TextEditingController();
    String? goalId;
    final goals = GoalRepository.all();
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: c.surfaceColor,
          title: Text(
            'নতুন প্রজেক্ট',
            style: TextStyle(fontSize: 15, color: c.textPrimary),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                style: TextStyle(fontSize: 13, color: c.textPrimary),
                decoration: const InputDecoration(hintText: 'প্রজেক্টের নাম'),
              ),
              if (goals.isNotEmpty)
                DropdownButtonFormField<String?>(
                  initialValue: goalId,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('কোনো লক্ষ্য নেই'),
                    ),
                    for (final goal in goals)
                      DropdownMenuItem<String?>(
                        value: goal.id,
                        child: Text(goal.title),
                      ),
                  ],
                  onChanged: (value) => setDialogState(() => goalId = value),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('বাতিল'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('তৈরি'),
            ),
          ],
        ),
      ),
    );
    if (created != true || name.text.trim().isEmpty) return;
    await ProjectRepository.save(
      Project(
        id: '',
        name: name.text.trim(),
        goalId: goalId,
        createdAt: DateTime.now(),
      ),
    );
    if (mounted) setState(() {});
  }

  void _openProject(BuildContext context, Project project, List<Task> tasks) {
    final c = AppTheme.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final fresh = ProjectRepository.get(project.id) ?? project;
          final linkedLists = TaskflowWorkspace.projectListIds(fresh);
          final linkedTasks = TaskflowWorkspace.tasksForProject(fresh, tasks);
          final progress = TaskflowWorkspace.progress(linkedTasks);
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.76,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 10, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            fresh.name,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: Icon(
                            Icons.close_rounded,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _pill(c, 'Status: ${fresh.status}', c.secondary),
                        _pill(
                          c,
                          '${progress.done}/${progress.total} সম্পন্ন',
                          c.lowPriority,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.link_rounded, color: c.glow, size: 19),
                    title: Text(
                      'লিংক করা তালিকা (${linkedLists.length})',
                      style: TextStyle(fontSize: 12, color: c.textPrimary),
                    ),
                    subtitle: Text(
                      linkedLists.isEmpty
                          ? 'ট্যাপ করে তালিকা যোগ করো'
                          : linkedLists
                                .map(
                                  (id) =>
                                      TaskListRepository.get(id)?.name ?? id,
                                )
                                .join(' · '),
                      style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                    ),
                    onTap: () async {
                      await _manageLists(ctx, fresh);
                      setSheetState(() {});
                    },
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: linkedTasks.isEmpty
                        ? const _EmptyHint(
                            text: 'লিংক করা তালিকায় কাজ নেই। উপরে ট্যাপ করে তালিকা যোগ করো।',
                          )
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                            children: [
                              for (final task in linkedTasks)
                                _TaskLine(
                                  task: task,
                                  onComplete: () => _toggle(ctx, task),
                                  onOpen: () => _openDetails(ctx, task),
                                  onEdit: () => _openEditor(ctx, task),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _pill(AppColors c, String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: color.withValues(alpha: 0.3)),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 9.5,
        color: color,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Future<void> _manageLists(BuildContext context, Project project) async {
    final c = AppTheme.of(context);
    final picked = <String>{...TaskflowWorkspace.projectListIds(project)};
    final lists = TaskListRepository.all();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: c.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'প্রজেক্টের তালিকা',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('সেভ'),
                    ),
                  ],
                ),
              ),
              if (lists.isEmpty)
                const _EmptyHint(text: 'আগে My Lists-এ একটি তালিকা বানাও।'),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final list in lists)
                      CheckboxListTile(
                        dense: true,
                        value: picked.contains(list.id),
                        title: Text(list.name),
                        onChanged: (value) => setSheetState(() {
                          if (value == true) {
                            picked.add(list.id);
                          } else {
                            picked.remove(list.id);
                          }
                        }),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (saved != true) return;
    await TaskflowWorkspace.setProjectListIds(project, picked);
  }
}

// ── Goals ───────────────────────────────────────────────────────────────────

class _GoalsView extends StatefulWidget {
  const _GoalsView();

  @override
  State<_GoalsView> createState() => _GoalsViewState();
}

class _GoalsViewState extends State<_GoalsView> {
  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        Hive.box<Task>('tasks').listenable(),
        GoalRepository.listenable,
        ProjectRepository.listenable,
      ]),
      builder: (context, _) {
        final tasks = Hive.box<Task>('tasks').values.toList();
        final goals = GoalRepository.all();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _createGoal,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text(
                  'নতুন লক্ষ্য',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ),
            if (goals.isEmpty)
              const _EmptyHint(
                text: 'কোনো লক্ষ্য নেই। একটি বড় লক্ষ্য ঠিক করে প্রজেক্ট যোগ করো।',
                icon: Icons.flag_outlined,
              ),
            for (final goal in goals) _goalCard(context, c, goal, tasks),
          ],
        );
      },
    );
  }

  Widget _goalCard(
    BuildContext context,
    AppColors c,
    Goal goal,
    List<Task> tasks,
  ) {
    final projects = TaskflowWorkspace.projectsForGoal(goal.id);
    final linked = TaskflowWorkspace.tasksForGoal(goal, tasks);
    final progress = TaskflowWorkspace.progress(linked);
    final ratio = progress.total == 0 ? 0.0 : progress.done / progress.total;
    final statusLabel = switch (goal.status) {
      'paused' => 'থেমে আছে',
      'done' => 'সম্পন্ন',
      _ => 'চলছে',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SlimGlassCard(
            icon: Icons.flag_rounded,
            title: goal.title,
            subtitle:
                '${progress.done}/${progress.total} শেষ · '
                '${projects.length}টি প্রকল্প · $statusLabel'
                '${goal.targetDate != null ? ' · 🎯 ${_dateLabel(goal.targetDate)}' : ''}',
            accent: c.mediumPriority,
            decor: CardDecor.flower,
            radius: 10,
            onTap: () => _editGoal(goal),
          ),
          if (goal.description.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(
                goal.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: c.textSecondary),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 7, 4, 0),
            child: _ProgressBar(
              value: ratio,
              color: c.mediumPriority,
              height: 4,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _createGoal() async {
    final c = AppTheme.of(context);
    final title = TextEditingController();
    final description = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'নতুন লক্ষ্য',
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: title,
              autofocus: true,
              style: TextStyle(fontSize: 13, color: c.textPrimary),
              decoration: const InputDecoration(hintText: 'লক্ষ্যের নাম'),
            ),
            TextField(
              controller: description,
              style: TextStyle(fontSize: 12, color: c.textPrimary),
              decoration: const InputDecoration(hintText: 'কেন গুরুত্বপূর্ণ?'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('বাতিল'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('তৈরি'),
          ),
        ],
      ),
    );
    if (created != true || title.text.trim().isEmpty) return;
    await GoalRepository.save(
      Goal(
        id: '',
        title: title.text.trim(),
        description: description.text.trim(),
        createdAt: DateTime.now(),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _editGoal(Goal goal) async {
    final c = AppTheme.of(context);
    final title = TextEditingController(text: goal.title);
    final description = TextEditingController(text: goal.description);
    var status = goal.status;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: c.surfaceColor,
          title: Text(
            'লক্ষ্য সম্পাদনা',
            style: TextStyle(fontSize: 15, color: c.textPrimary),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                style: TextStyle(fontSize: 13, color: c.textPrimary),
                decoration: const InputDecoration(labelText: 'নাম'),
              ),
              TextField(
                controller: description,
                style: TextStyle(fontSize: 12, color: c.textPrimary),
                decoration: const InputDecoration(labelText: 'বর্ণনা'),
              ),
              DropdownButtonFormField<String>(
                initialValue: status,
                items: const [
                  DropdownMenuItem(value: 'active', child: Text('চলছে')),
                  DropdownMenuItem(value: 'paused', child: Text('থেমে আছে')),
                  DropdownMenuItem(value: 'done', child: Text('সম্পন্ন')),
                ],
                onChanged: (value) {
                  if (value != null) setDialogState(() => status = value);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('বাতিল'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('সেভ'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || title.text.trim().isEmpty) return;
    await GoalRepository.save(
      Goal(
        id: goal.id,
        title: title.text.trim(),
        description: description.text.trim(),
        parentGoalId: goal.parentGoalId,
        status: status,
        targetDate: goal.targetDate,
        createdAt: goal.createdAt,
        updatedAt: DateTime.now(),
        schema: goal.schema,
        extra: goal.extra,
      ),
    );
    if (mounted) setState(() {});
  }
}

// ── Task views (list/tree, priority, status, tags, search) ─────────────────

class _TasksView extends StatefulWidget {
  const _TasksView();

  @override
  State<_TasksView> createState() => _TasksViewState();
}

class _TasksViewState extends State<_TasksView> {
  final _search = TextEditingController();
  String _query = '';
  String _filter = 'সব';
  String? _tag;
  bool _tree = true;

  static const _filters = ['সব', 'বাকি', 'শেষ', 'জরুরি', 'চলছে', 'আটকে'];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return ValueListenableBuilder<Box<Task>>(
      valueListenable: Hive.box<Task>('tasks').listenable(),
      builder: (context, box, _) {
        final all = box.values.toList();
        final tags = <String>{};
        for (final task in all) {
          tags.addAll(task.tags ?? const <String>[]);
        }
        final filtered = _applyFilter(all);
        final rows = _tree ? _flattenTree(filtered) : _flat(filtered);

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      onChanged: (value) =>
                          setState(() => _query = value.trim()),
                      style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'কাজ, ট্যাগ বা বিভাগ খোঁজো…',
                        hintStyle: TextStyle(
                          fontSize: 12,
                          color: c.textSecondary,
                        ),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 18,
                          color: c.textSecondary,
                        ),
                        filled: true,
                        fillColor: c.cardColor.withValues(alpha: 0.6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: _tree ? 'লিস্ট ভিউ' : 'ট্রি ভিউ',
                    onPressed: () => setState(() => _tree = !_tree),
                    icon: Icon(
                      _tree
                          ? Icons.view_list_rounded
                          : Icons.account_tree_rounded,
                      size: 19,
                      color: c.secondary,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                physics: const BouncingScrollPhysics(),
                children: [
                  for (final filter in _filters)
                    _chip(
                      c,
                      filter,
                      selected: _filter == filter,
                      onTap: () => setState(() {
                        _filter = filter;
                        if (filter != 'ট্যাগ') _tag = null;
                      }),
                    ),
                  for (final tag in tags)
                    _chip(
                      c,
                      '#$tag',
                      selected: _tag == tag,
                      onTap: () =>
                          setState(() => _tag = _tag == tag ? null : tag),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: rows.isEmpty
                  ? const _EmptyHint(
                      text: 'এই ফিল্টারে কোনো কাজ নেই।',
                      icon: Icons.filter_alt_off_rounded,
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                      physics: const BouncingScrollPhysics(),
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        return _TaskLine(
                          task: row.task,
                          indent: row.depth * 18.0,
                          onComplete: () => _toggle(context, row.task),
                          onOpen: () => _openDetails(context, row.task),
                          onEdit: () => _openEditor(context, row.task),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _chip(
    AppColors c,
    String label, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? c.primary.withValues(alpha: 0.16)
                : c.cardColor.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? c.primary.withValues(alpha: 0.7)
                  : c.textSecondary.withValues(alpha: 0.12),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.primary : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  List<Task> _applyFilter(List<Task> tasks) {
    final query = _query.toLowerCase();
    return tasks.where((task) {
      if (query.isNotEmpty) {
        final haystack = [
          task.title,
          task.description ?? '',
          task.category ?? '',
          ...(task.tags ?? const <String>[]),
        ].join(' ').toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      if (_tag != null && !(task.tags ?? const <String>[]).contains(_tag)) {
        return false;
      }
      return switch (_filter) {
        'বাকি' => !task.isCompleted,
        'শেষ' => task.isCompleted,
        'জরুরি' => task.priority >= 2,
        'চলছে' => task.status?.trim() == 'in_progress',
        'আটকে' => task.status?.trim() == 'blocked',
        _ => true,
      };
    }).toList();
  }

  List<({Task task, int depth})> _flat(List<Task> tasks) {
    final out = <({Task task, int depth})>[];
    for (final task in tasks) {
      out.add((task: task, depth: 0));
    }
    out.sort(_compareRows);
    return out;
  }

  List<({Task task, int depth})> _flattenTree(List<Task> tasks) {
    final visible = tasks.toSet();
    final children = <String, List<Task>>{};
    final roots = <Task>[];
    for (final task in tasks) {
      final parent = task.parentId;
      if (parent != null && visible.any((other) => other.id == parent)) {
        (children[parent] ??= []).add(task);
      } else {
        roots.add(task);
      }
    }
    roots.sort(_compareTasks);
    final out = <({Task task, int depth})>[];
    void walk(Task task, int depth) {
      if (out.length > 400) return;
      out.add((task: task, depth: depth));
      final kids = children[task.id];
      if (kids == null) return;
      kids.sort(_compareTasks);
      for (final kid in kids) {
        walk(kid, depth + 1);
      }
    }

    for (final root in roots) {
      walk(root, 0);
    }
    return out;
  }

  int _compareRows(({Task task, int depth}) a, ({Task task, int depth}) b) =>
      _compareTasks(a.task, b.task);

  int _compareTasks(Task aa, Task bb) {
    if (aa.isCompleted != bb.isCompleted) return aa.isCompleted ? 1 : -1;
    final priority = bb.priority.compareTo(aa.priority);
    if (priority != 0) return priority;
    final ad = aa.deadline;
    final bd = bb.deadline;
    if (ad == null && bd == null) return aa.createdAt.compareTo(bb.createdAt);
    if (ad == null) return 1;
    if (bd == null) return -1;
    return ad.compareTo(bd);
  }
}

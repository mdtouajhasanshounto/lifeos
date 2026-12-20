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

/// বোর্ড (Kanban): চার column নিজের রঙে — বাকি নীল, চলছে সোনালি,
/// আটকে লালচে, শেষ সবুজ। কার্ড long-press টানলে হালকা বেঁকে ওঠে
/// (rotation + shadow), অন্য column-এ ছাড়লে [TaskOperations.moveToStatus]।
/// প্রতিটি column-এ "যোগ করুন" আছে; ফিল্টার ও কার্ডের মেনু (সরাও /
/// অগ্রাধিকার / সম্পাদনা) আগের মতোই।
class TaskflowKanbanView extends StatefulWidget {
  const TaskflowKanbanView({super.key});

  @override
  State<TaskflowKanbanView> createState() => _TaskflowKanbanViewState();
}

class _TaskflowKanbanViewState extends State<TaskflowKanbanView> {
  TaskflowFilter _filter = const TaskflowFilter();
  bool _showFilter = false;

  static const _blue = Color(0xFF4DA3FF);
  static const _gold = Color(0xFFFFC93D);

  Color _columnColor(AppColors c, String column) => switch (column) {
    TaskOperations.statusInProgress => _gold,
    TaskOperations.statusBlocked => c.expense,
    TaskOperations.statusDone => c.lowPriority,
    _ => _blue,
  };

  IconData _columnIcon(String column) => switch (column) {
    TaskOperations.statusInProgress => Icons.play_circle_rounded,
    TaskOperations.statusBlocked => Icons.block_rounded,
    TaskOperations.statusDone => Icons.check_circle_rounded,
    _ => Icons.inbox_rounded,
  };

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
        final board = TaskflowBoard.kanban(filtered);

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: _filterToggle(c, lists, projects, tags),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: SizedBox(
                      height: constraints.maxHeight - 16,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final column in TaskflowBoard.columns)
                            _column(
                              context,
                              c,
                              column,
                              board[column] ?? const <Task>[],
                              listNames,
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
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

  Widget _column(
    BuildContext context,
    AppColors c,
    String column,
    List<Task> tasks,
    Map<String, String> listNames,
  ) {
    final color = _columnColor(c, column);
    return DragTarget<Task>(
      onWillAcceptWithDetails: (details) =>
          TaskflowBoard.columnOf(details.data) != column,
      onAcceptWithDetails: (details) =>
          TaskOperations.moveToStatus(details.data, column),
      builder: (context, candidate, rejected) {
        final highlighted = candidate.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          width: 252,
          margin: const EdgeInsets.only(right: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                color.withValues(alpha: highlighted ? 0.22 : 0.12),
                color.withValues(alpha: highlighted ? 0.1 : 0.04),
              ],
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: color.withValues(alpha: highlighted ? 0.9 : 0.35),
              width: highlighted ? 1.8 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(_columnIcon(column), size: 16, color: color),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        TaskflowBoard.columnLabel(column),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${tasks.length}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: tasks.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                        child: Text(
                          highlighted
                              ? 'এখানে ছাড়ো — কাজটা এই column-এ আসবে।'
                              : 'এই column-এ কোনো কাজ নেই। কার্ড টেনে আনো, '
                                    'অথবা নিচে যোগ করো।',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: c.textSecondary,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
                        physics: const BouncingScrollPhysics(),
                        itemCount: tasks.length,
                        itemBuilder: (context, index) {
                          final task = tasks[index];
                          return RepaintBoundary(
                            child: LongPressDraggable<Task>(
                              data: task,
                              feedback: _dragFeedback(context, task, listNames),
                              childWhenDragging: Opacity(
                                opacity: 0.3,
                                child: _card(context, task, listNames),
                              ),
                              child: _card(context, task, listNames),
                            ),
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _addToColumn(context, column),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text(
                      'যোগ করুন',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: color,
                      side: BorderSide(color: color.withValues(alpha: 0.45)),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// টানার সময় কার্ড হালকা বেঁকে ওঠে — rotation, বড় shadow, সামান্য বড়।
  Widget _dragFeedback(
    BuildContext context,
    Task task,
    Map<String, String> listNames,
  ) {
    return Material(
      color: Colors.transparent,
      child: Transform.rotate(
        angle: -0.045,
        child: Transform.scale(
          scale: 1.03,
          child: Container(
            width: 232,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 22,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: _card(context, task, listNames),
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, Task task, Map<String, String> listNames) {
    return TaskflowTaskCard(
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
      onMoveTo: (status) => TaskOperations.moveToStatus(task, status),
      onPriority: (priority) =>
          TaskOperations.updateMetadata(task, {'priority': priority}),
    );
  }

  Future<void> _addToColumn(BuildContext context, String column) async {
    final controller = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('“${TaskflowBoard.columnLabel(column)}”-এ কাজ যোগ'),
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
    final task = await TaskOperations.createTask(
      title: title,
      historyDetail: 'বোর্ড থেকে যোগ হলো',
    );
    if (column != TaskOperations.statusTodo) {
      await TaskOperations.moveToStatus(task, column);
    }
  }
}

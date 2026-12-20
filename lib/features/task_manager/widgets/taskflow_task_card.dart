import 'package:flutter/material.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/glass_card.dart';
import '../services/taskflow_board_service.dart';

/// Compact task card shared by Calendar and Kanban. It only reports taps;
/// every mutation is performed by the parent through `TaskOperations`.
class TaskflowTaskCard extends StatelessWidget {
  final Task task;
  final String? listName;
  final VoidCallback onTap;
  final VoidCallback onToggleComplete;
  final VoidCallback? onEdit;
  final VoidCallback? onReschedule;
  final ValueChanged<String>? onMoveTo;
  final ValueChanged<int>? onPriority;

  const TaskflowTaskCard({
    super.key,
    required this.task,
    required this.onTap,
    required this.onToggleComplete,
    this.listName,
    this.onEdit,
    this.onReschedule,
    this.onMoveTo,
    this.onPriority,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final overdue = TaskflowBoard.isOverdue(task);
    final deadline = task.deadline;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
      borderRadius: BorderRadius.circular(10),
      margin: const EdgeInsets.only(bottom: 8),
      accent: overdue ? c.expense : _priorityColor(c, task.priority),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            tooltip: task.isCompleted ? 'আবার খোলো' : 'শেষ করো',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            onPressed: onToggleComplete,
            icon: Icon(
              task.isCompleted
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: task.isCompleted ? c.lowPriority : c.textSecondary,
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
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                    decoration: task.isCompleted
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    _meta(c, Icons.flag_rounded, switch (task.priority) {
                      2 => 'বেশি',
                      1 => 'মাঝারি',
                      _ => 'কম',
                    }, _priorityColor(c, task.priority)),
                    _meta(
                      c,
                      Icons.info_outline_rounded,
                      TaskflowBoard.columnLabel(TaskflowBoard.columnOf(task)),
                      c.textSecondary,
                    ),
                    if (listName != null && listName!.isNotEmpty)
                      _meta(
                        c,
                        Icons.list_alt_rounded,
                        listName!,
                        c.textSecondary,
                      ),
                    if (deadline != null)
                      _meta(
                        c,
                        Icons.schedule_rounded,
                        _deadlineLabel(deadline),
                        overdue ? c.expense : c.textSecondary,
                      ),
                    if (overdue)
                      _meta(
                        c,
                        Icons.warning_amber_rounded,
                        'ওভারডিউ',
                        c.expense,
                      ),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'কাজের অপশন',
            icon: Icon(
              Icons.more_vert_rounded,
              size: 18,
              color: c.textSecondary,
            ),
            onSelected: (value) {
              if (value == 'details') {
                onTap();
              } else if (value == 'edit') {
                onEdit?.call();
              } else if (value == 'reschedule') {
                onReschedule?.call();
              } else if (value.startsWith('move:')) {
                onMoveTo?.call(value.substring(5));
              } else if (value.startsWith('priority:')) {
                onPriority?.call(int.parse(value.substring(9)));
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'details', child: Text('বিস্তারিত')),
              if (onEdit != null)
                const PopupMenuItem(value: 'edit', child: Text('সম্পাদনা')),
              if (onReschedule != null)
                const PopupMenuItem(
                  value: 'reschedule',
                  child: Text('তারিখ বদলাও'),
                ),
              if (onMoveTo != null)
                for (final column in TaskflowBoard.columns)
                  PopupMenuItem(
                    value: 'move:$column',
                    child: Text('সরাও: ${TaskflowBoard.columnLabel(column)}'),
                  ),
              if (onPriority != null) ...[
                const PopupMenuItem(
                  value: 'priority:2',
                  child: Text('অগ্রাধিকার: বেশি'),
                ),
                const PopupMenuItem(
                  value: 'priority:1',
                  child: Text('অগ্রাধিকার: মাঝারি'),
                ),
                const PopupMenuItem(
                  value: 'priority:0',
                  child: Text('অগ্রাধিকার: কম'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _meta(AppColors c, IconData icon, String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 11, color: color),
        const SizedBox(width: 3),
        Text(text, style: TextStyle(fontSize: 10, color: color)),
      ],
    );
  }

  Color _priorityColor(AppColors c, int priority) => switch (priority) {
    2 => c.highPriority,
    1 => c.mediumPriority,
    _ => c.lowPriority,
  };

  String _deadlineLabel(DateTime deadline) {
    final day = deadline.day.toString().padLeft(2, '0');
    final month = deadline.month.toString().padLeft(2, '0');
    final hour = deadline.hour.toString().padLeft(2, '0');
    final minute = deadline.minute.toString().padLeft(2, '0');
    return '$day/$month ${deadline.year} $hour:$minute';
  }
}

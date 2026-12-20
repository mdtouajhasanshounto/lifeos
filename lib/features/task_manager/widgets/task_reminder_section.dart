import 'package:flutter/material.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../models/taskflow_models.dart';
import '../repositories/taskflow_repositories.dart';
import '../services/task_reminder_service.dart';

/// Reminder management inside the centralized Task Editor. Changes apply
/// immediately through [TaskReminderService] (they are not part of the
/// editor's save/discard cycle) and never mutate the task itself.
class TaskReminderSection extends StatelessWidget {
  final Task task;
  final DateTime? deadline;

  const TaskReminderSection({
    super.key,
    required this.task,
    required this.deadline,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AnimatedBuilder(
      animation: ReminderRecordRepository.listenable,
      builder: (context, _) {
        final records = TaskReminderService.forTask(task.id);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.notifications_active_outlined,
                  size: 17,
                  color: c.primary,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'রিমাইন্ডার',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'রিমাইন্ডার যোগ',
                  icon: Icon(Icons.add_rounded, size: 19, color: c.primary),
                  onSelected: (value) => _add(context, value),
                  itemBuilder: (context) => [
                    if (deadline != null)
                      for (final offset in TaskReminderService.relativePresets)
                        PopupMenuItem(
                          value: 'rel:$offset',
                          child: Text(_offsetLabel(offset)),
                        ),
                    const PopupMenuItem(
                      value: 'custom',
                      child: Text('নিজের তারিখ ও সময়'),
                    ),
                  ],
                ),
              ],
            ),
            if (records.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  deadline == null
                      ? 'কোনো রিমাইন্ডার নেই। + চেপে নিজের সময় বাছো, অথবা আগে deadline দাও।'
                      : 'কোনো রিমাইন্ডার নেই। + চেপে deadline-এর আগে মনে করিয়ে দিতে বলো।',
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
              )
            else
              for (final record in records) _row(context, c, record),
          ],
        );
      },
    );
  }

  Widget _row(BuildContext context, AppColors c, ReminderRecord record) {
    final enabled = TaskReminderService.isEnabled(record);
    final title = TaskReminderService.titleOf(record);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(
            enabled
                ? Icons.notifications_active_rounded
                : Icons.notifications_off_outlined,
            size: 17,
            color: enabled ? c.primary : c.textSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.isEmpty ? _whenLabel(record.scheduledAt) : title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  [
                    if (title.isNotEmpty) _whenLabel(record.scheduledAt),
                    if (TaskReminderService.kindOf(record) ==
                        TaskReminderService.kindRelative)
                      _offsetLabel(TaskReminderService.offsetOf(record) ?? 0),
                    record.status,
                  ].join(' · '),
                  style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
          Switch(
            value: enabled,
            onChanged: (value) => TaskReminderService.setEnabled(record, value),
          ),
          IconButton(
            tooltip: 'রিমাইন্ডার মুছো',
            visualDensity: VisualDensity.compact,
            onPressed: () => TaskReminderService.deleteReminder(record),
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 18,
              color: c.expense,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _add(BuildContext context, String value) async {
    if (value.startsWith('rel:')) {
      final offset = int.parse(value.substring(4));
      // Relative reminders need the task's stored deadline; the editor
      // deadline field may differ until saved.
      final stored = Task(
        id: task.id,
        title: task.title,
        createdAt: task.createdAt,
        deadline: deadline ?? task.deadline,
      );
      await TaskReminderService.addRelative(stored, [offset]);
      return;
    }
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: deadline ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(deadline ?? now),
    );
    if (time == null) return;
    await TaskReminderService.createCustom(
      task: task,
      scheduledAt: DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  String _offsetLabel(int offset) => switch (offset) {
    0 => 'deadline-এর সময়',
    5 => '৫ মিনিট আগে',
    10 => '১০ মিনিট আগে',
    30 => '৩০ মিনিট আগে',
    60 => '১ ঘণ্টা আগে',
    1440 => '১ দিন আগে',
    _ => '$offset মিনিট আগে',
  };

  String _whenLabel(DateTime when) {
    final day = when.day.toString().padLeft(2, '0');
    final month = when.month.toString().padLeft(2, '0');
    final hour = when.hour.toString().padLeft(2, '0');
    final minute = when.minute.toString().padLeft(2, '0');
    return '$day/$month/${when.year} $hour:$minute';
  }
}

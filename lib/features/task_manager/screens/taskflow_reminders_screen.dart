import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/glass_card.dart';
import '../models/taskflow_models.dart';
import '../repositories/taskflow_repositories.dart';
import '../services/task_operations.dart';
import '../services/task_reminder_service.dart';
import 'task_details_screen.dart';
import 'task_edit_screen.dart';

/// Phase 5 Upcoming Reminders view. Records come from the existing
/// ReminderRecord box; every action goes through [TaskReminderService].
class TaskflowRemindersView extends StatefulWidget {
  const TaskflowRemindersView({super.key});

  @override
  State<TaskflowRemindersView> createState() => _TaskflowRemindersViewState();
}

class _TaskflowRemindersViewState extends State<TaskflowRemindersView> {
  bool? _permissionGranted;
  bool? _exactAllowed;

  @override
  void initState() {
    super.initState();
    _refreshPermission();
  }

  Future<void> _refreshPermission() async {
    final granted = await TaskReminderService.notificationsEnabled();
    final exact = await TaskReminderService.exactAllowed();
    if (!mounted) return;
    setState(() {
      _permissionGranted = granted;
      _exactAllowed = exact;
    });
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
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final tomorrow = today.add(const Duration(days: 1));
        final dayAfter = today.add(const Duration(days: 2));
        final records = ReminderRecordRepository.all();
        bool active(ReminderRecord r) =>
            TaskReminderService.isEnabled(r) &&
            r.status == TaskReminderService.statusPending;
        final todayList = records
            .where(
              (r) =>
                  active(r) &&
                  !r.scheduledAt.isBefore(today) &&
                  r.scheduledAt.isBefore(tomorrow),
            )
            .toList();
        final tomorrowList = records
            .where(
              (r) =>
                  active(r) &&
                  !r.scheduledAt.isBefore(tomorrow) &&
                  r.scheduledAt.isBefore(dayAfter),
            )
            .toList();
        final later = records
            .where((r) => active(r) && !r.scheduledAt.isBefore(dayAfter))
            .toList();
        final past = records
            .where(
              (r) =>
                  r.status == TaskReminderService.statusExpired ||
                  r.status == TaskReminderService.statusDismissed ||
                  (active(r) && r.scheduledAt.isBefore(today)),
            )
            .toList();

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            if (_permissionGranted == false) _permissionBanner(c),
            if (_permissionGranted == true && _exactAllowed == false)
              _exactBanner(c),
            if (records.isEmpty)
              _empty(
                c,
                'কোনো রিমাইন্ডার নেই। কোনো কাজের Editor খুলে রিমাইন্ডার যোগ করো।',
              ),
            _section(context, c, 'আজ', todayList),
            _section(context, c, 'আগামীকাল', tomorrowList),
            _section(context, c, 'পরে', later),
            _section(context, c, 'মেয়াদ শেষ / বাদ', past),
          ],
        );
      },
    );
  }

  Widget _permissionBanner(AppColors c) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(10),
      margin: const EdgeInsets.only(bottom: 12),
      accent: c.expense,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'নোটিফিকেশনের অনুমতি নেই',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'অনুমতি ছাড়া রিমাইন্ডার পর্দায় আসবে না। রেকর্ড সংরক্ষিত থাকবে, অনুমতি দিলে আবার schedule হবে।',
            style: TextStyle(fontSize: 11.5, color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () async {
              await TaskReminderService.requestPermission();
              await TaskReminderService.reconcile();
              await _refreshPermission();
            },
            child: const Text('অনুমতি দাও', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _exactBanner(AppColors c) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        'Exact alarm অনুমতি নেই, তাই রিমাইন্ডার কয়েক মিনিট দেরিতে আসতে পারে।',
        style: TextStyle(fontSize: 11.5, color: c.mediumPriority),
      ),
    );
  }

  Widget _section(
    BuildContext context,
    AppColors c,
    String label,
    List<ReminderRecord> records,
  ) {
    if (records.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 8),
          child: Text(
            '$label — ${records.length}টি',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
        ),
        for (final record in records) _card(context, c, record),
      ],
    );
  }

  Widget _card(BuildContext context, AppColors c, ReminderRecord record) {
    final task = TaskOperations.findById(record.taskId);
    final title = TaskReminderService.titleOf(record);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      borderRadius: BorderRadius.circular(10),
      margin: const EdgeInsets.only(bottom: 8),
      accent: c.primary,
      onTap: task == null
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TaskDetailsScreen(taskId: task.id),
              ),
            ),
      child: Row(
        children: [
          Icon(Icons.notifications_active_rounded, size: 19, color: c.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task?.title ?? 'কাজটি আর নেই',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  [
                    _whenLabel(record.scheduledAt),
                    if (title.isNotEmpty) title,
                    TaskReminderService.kindOf(record) ==
                            TaskReminderService.kindRelative
                        ? 'deadline-ভিত্তিক'
                        : 'নিজের সময়',
                    record.status,
                  ].join(' · '),
                  style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'রিমাইন্ডারের অপশন',
            icon: Icon(
              Icons.more_vert_rounded,
              size: 18,
              color: c.textSecondary,
            ),
            onSelected: (value) => _action(context, record, value),
            itemBuilder: (context) => [
              if (task != null)
                const PopupMenuItem(value: 'edit', child: Text('কাজ সম্পাদনা')),
              const PopupMenuItem(
                value: 'snooze5',
                child: Text('স্নুজ: ৫ মিনিট'),
              ),
              const PopupMenuItem(
                value: 'snooze10',
                child: Text('স্নুজ: ১০ মিনিট'),
              ),
              const PopupMenuItem(
                value: 'snooze30',
                child: Text('স্নুজ: ৩০ মিনিট'),
              ),
              const PopupMenuItem(
                value: 'snooze60',
                child: Text('স্নুজ: ১ ঘণ্টা'),
              ),
              const PopupMenuItem(
                value: 'snoozeTomorrow',
                child: Text('স্নুজ: আগামীকাল সকাল'),
              ),
              const PopupMenuItem(value: 'dismiss', child: Text('বাদ দাও')),
              const PopupMenuItem(value: 'delete', child: Text('মুছে ফেলো')),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _action(
    BuildContext context,
    ReminderRecord record,
    String value,
  ) async {
    switch (value) {
      case 'edit':
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TaskEditScreen(taskId: record.taskId),
          ),
        );
      case 'snooze5':
        await TaskReminderService.snooze(
          record,
          by: const Duration(minutes: 5),
        );
      case 'snooze10':
        await TaskReminderService.snooze(
          record,
          by: const Duration(minutes: 10),
        );
      case 'snooze30':
        await TaskReminderService.snooze(
          record,
          by: const Duration(minutes: 30),
        );
      case 'snooze60':
        await TaskReminderService.snooze(record, by: const Duration(hours: 1));
      case 'snoozeTomorrow':
        await TaskReminderService.snooze(record, tomorrow: true);
      case 'dismiss':
        await TaskReminderService.dismiss(record);
      case 'delete':
        await TaskReminderService.deleteReminder(record);
    }
  }

  Widget _empty(AppColors c, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Text(
        text,
        style: TextStyle(fontSize: 12.5, color: c.textSecondary),
      ),
    );
  }

  String _whenLabel(DateTime when) {
    final day = when.day.toString().padLeft(2, '0');
    final month = when.month.toString().padLeft(2, '0');
    final hour = when.hour.toString().padLeft(2, '0');
    final minute = when.minute.toString().padLeft(2, '0');
    return '$day/$month/${when.year} $hour:$minute';
  }
}

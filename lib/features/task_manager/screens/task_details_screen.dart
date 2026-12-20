import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/ocean_background.dart';
import '../models/task_category.dart';
import '../models/task_profile.dart';
import '../repositories/task_cover_repository.dart';
import '../repositories/task_profile_repository.dart';
import '../repositories/task_version_repository.dart';
import '../services/task_copy_text.dart';
import '../services/task_operations.dart';
import '../widgets/task_cover_view.dart';
import '../widgets/task_ui.dart';

/// Read-only task details.
///
/// Deliberately has **no edit button** and no metadata form. Only operational
/// actions are exposed: complete/reopen, checklist (subtask) progress and a
/// focus session. All metadata editing lives in the centralized Edit Center.
class TaskDetailsScreen extends StatefulWidget {
  final String taskId;

  const TaskDetailsScreen({super.key, required this.taskId});

  @override
  State<TaskDetailsScreen> createState() => _TaskDetailsScreenState();
}

class _TaskDetailsScreenState extends State<TaskDetailsScreen> {
  late final Listenable _refresh = Listenable.merge([
    Hive.box<Task>('tasks').listenable(),
    TaskProfileRepository.listenable,
    TaskCoverRepository.listenable,
  ]);

  Task? _task;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    // The whole scaffold is rebuilt on task/profile/cover changes so the
    // read-only body and the operational action bar always stay in sync.
    return AnimatedBuilder(
      animation: _refresh,
      builder: (context, _) {
        final task = TaskOperations.findById(widget.taskId);
        _task = task;
        return Scaffold(
          backgroundColor: c.background,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            title: const Text('কাজের বিস্তারিত'),
            actions: [
              if (task != null)
                IconButton(
                  tooltip: 'বিস্তারিত কপি',
                  icon: Icon(
                    Icons.content_copy_rounded,
                    color: c.textPrimary,
                  ),
                  onPressed: () async {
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
            ],
          ),
          body: OceanBackground(
            child: task == null
                ? Center(
                    child: Text(
                      'কাজটি পাওয়া যায়নি',
                      style: TextStyle(color: c.textSecondary),
                    ),
                  )
                : _details(c, task),
          ),
          bottomNavigationBar: task == null ? null : _actionBar(c),
        );
      },
    );
  }

  Widget _details(AppColors c, Task task) {
    final profile = TaskProfileRepository.get(task.id);
    final cover = TaskCoverRepository.get(task.id);
    final category = TaskCategoryCatalog.resolve(task.category);
    final children = TaskOperations.childrenOf(task.id);
    final completedChildren = children.where((e) => e.isCompleted).length;
    final history = task.historyList;
    final versions = TaskVersionRepository.history(task.id);
    final attachments = profile.attachments;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      physics: const BouncingScrollPhysics(),
      children: [
        TaskCoverView(
          task: task,
          config: cover,
          height: 178,
          subtitle: task.deadline == null
              ? null
              : 'ডেডলাইন • ${taskDateLabel(task.deadline)}',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            TaskTagChip(
              label: task.isCompleted
                  ? '✅ সম্পন্ন'
                  : (task.archived ? '🗄️ আর্কাইভড' : '⏳ চলমান'),
              color: task.isCompleted
                  ? c.lowPriority
                  : (task.archived ? c.textSecondary : c.mediumPriority),
            ),
            TaskTagChip(
              label: '${category.emoji} ${category.label}',
              color: c.secondary,
            ),
            TaskTagChip(
              label: '${taskPriorityLabel(task.priority)} অগ্রাধিকার',
              color: taskPriorityColor(c, task.priority),
            ),
            if (task.recurrenceObj != null)
              TaskTagChip(
                label: '🔁 ${task.recurrenceObj!.label}',
                color: c.glow,
              ),
          ],
        ),
        if (profile.tags.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in profile.tags)
                TaskTagChip(label: '# $tag', color: c.primary),
            ],
          ),
        ],
        const SizedBox(height: 14),
        if ((task.description ?? '').trim().isNotEmpty)
          TaskSectionCard(
            title: 'বর্ণনা',
            emoji: '📝',
            child: SelectableText(
              task.description!,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: c.textPrimary.withValues(alpha: 0.92),
              ),
            ),
          ),
        TaskSectionCard(
          title: 'সময় ও তারিখ',
          emoji: '📅',
          child: Column(
            children: [
              TaskInfoRow(
                label: 'শুরুর তারিখ',
                value: taskDateLabel(profile.startAt),
                icon: Icons.play_circle_outline_rounded,
              ),
              TaskInfoRow(
                label: 'ডেডলাইন',
                value: taskDateLabel(task.deadline),
                icon: Icons.event_rounded,
                color:
                    task.deadline != null &&
                        task.deadline!.isBefore(DateTime.now()) &&
                        !task.isCompleted
                    ? c.expense
                    : null,
              ),
              TaskInfoRow(
                label: 'রিমাইন্ডার',
                value: _reminderText(profile, task),
                icon: Icons.notifications_active_outlined,
              ),
              TaskInfoRow(
                label: 'আনুমানিক সময়',
                value: taskDurationLabel(task.estimatedMinutes),
                icon: Icons.hourglass_empty_rounded,
              ),
              TaskInfoRow(
                label: 'ব্যয়িত সময়',
                value: taskDurationLabel(task.actualMinutes),
                icon: Icons.timer_outlined,
              ),
              if (task.estimatedMinutes > 0) ...[
                const SizedBox(height: 2),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (task.actualMinutes / task.estimatedMinutes).clamp(
                      0.0,
                      1.0,
                    ),
                    minHeight: 5,
                    backgroundColor: c.cardColor,
                    color: task.actualMinutes > task.estimatedMinutes
                        ? c.expense
                        : c.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
        TaskSectionCard(
          title: 'সাব-কাজ ও অগ্রগতি',
          emoji: '🧩',
          trailing: Text(
            '$completedChildren/${children.length}',
            style: TextStyle(fontSize: 11.5, color: c.textSecondary),
          ),
          child: children.isEmpty
              ? const TaskEmptyHint(text: 'এখনো কোনো সাব-কাজ নেই')
              : Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: children.isEmpty
                            ? 0
                            : completedChildren / children.length,
                        minHeight: 5,
                        backgroundColor: c.cardColor,
                        color: c.glow,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final child in children)
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () async {
                          await TaskOperations.toggleSubtask(child);
                          if (mounted) setState(() {});
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Icon(
                                child.isCompleted
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                size: 19,
                                color: child.isCompleted
                                    ? c.lowPriority
                                    : c.textSecondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  child.title,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: child.isCompleted
                                        ? c.textSecondary
                                        : c.textPrimary,
                                    decoration: child.isCompleted
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        TaskSectionCard(
          title: 'সংযুক্তি',
          emoji: '📎',
          child: attachments.isEmpty
              ? const TaskEmptyHint(text: 'কোনো সংযুক্তি নেই')
              : Column(
                  children: [
                    for (final attachment in attachments)
                      _attachmentTile(c, attachment),
                  ],
                ),
        ),
        TaskSectionCard(
          title: 'ব্যক্তিগত নোট',
          emoji: '🗒️',
          child: (profile.notes ?? '').trim().isEmpty
              ? const TaskEmptyHint(text: 'কোনো নোট নেই')
              : Text(
                  profile.notes!,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: c.textPrimary.withValues(alpha: 0.9),
                  ),
                ),
        ),
        if (profile.customFields.isNotEmpty || profile.legacyFields.isNotEmpty)
          TaskSectionCard(
            title: 'কাস্টম তথ্য',
            emoji: '✨',
            child: Column(
              children: [
                for (final entry in profile.customFields.entries)
                  TaskInfoRow(label: entry.key, value: entry.value),
                for (final entry in profile.legacyFields.entries)
                  TaskInfoRow(
                    label: 'সাবেক • ${entry.key}',
                    value: '${entry.value}',
                    icon: Icons.archive_outlined,
                  ),
              ],
            ),
          ),
        if (profile.relatedTaskIds.isNotEmpty)
          TaskSectionCard(
            title: 'সম্পর্কিত কাজ',
            emoji: '🔗',
            child: _relatedTasks(c, profile),
          ),
        TaskSectionCard(
          title: 'অ্যাক্টিভিটি',
          emoji: '🕰️',
          trailing: Text(
            '${history.length}',
            style: TextStyle(fontSize: 11.5, color: c.textSecondary),
          ),
          child: history.isEmpty
              ? const TaskEmptyHint(text: 'এখনো কোনো অ্যাক্টিভিটি নেই')
              : Column(
                  children: [
                    for (final entry in history.take(12))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              margin: const EdgeInsets.only(top: 5),
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: c.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${entry.action} — ${entry.detail}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    taskDateLabel(entry.at),
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        if (versions.isNotEmpty)
          TaskSectionCard(
            title: 'সংস্করণ ইতিহাস',
            emoji: '🧬',
            child: Text(
              '${versions.length}টি সংরক্ষিত সংস্করণ • সর্বশেষ '
              '${taskDateLabel(DateTime.tryParse((versions.first['at'] as String?) ?? ''))}',
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
          ),
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.cardColor.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.textSecondary.withValues(alpha: 0.12)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 15,
                color: c.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'এই স্ক্রিন read-only। কাজের তথ্য সম্পাদনা করতে Manage Tasks → Edit Center ব্যবহার করুন।',
                  style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _attachmentTile(AppColors c, TaskAttachment attachment) {
    final file = File(attachment.path);
    final exists = file.existsSync();
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: !exists
          ? null
          : () {
              if (attachment.kind == 'image') {
                showDialog<void>(
                  context: context,
                  builder: (_) => Dialog(
                    backgroundColor: Colors.black,
                    insetPadding: const EdgeInsets.all(16),
                    child: InteractiveViewer(
                      child: Image.file(file, fit: BoxFit.contain),
                    ),
                  ),
                );
              }
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(
              exists ? Icons.image_outlined : Icons.broken_image_outlined,
              size: 18,
              color: exists ? c.primary : c.expense,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                attachmentName(attachment),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: exists ? c.textPrimary : c.textSecondary,
                  decoration: exists ? null : TextDecoration.lineThrough,
                ),
              ),
            ),
            if (!exists)
              Text(
                'ফাইল নেই',
                style: TextStyle(fontSize: 10, color: c.expense),
              ),
          ],
        ),
      ),
    );
  }

  Widget _relatedTasks(AppColors c, TaskProfile profile) {
    final chips = <Widget>[];
    for (final id in profile.relatedTaskIds.take(12)) {
      final other = TaskOperations.findById(id);
      if (other == null) continue;
      chips.add(
        TaskTagChip(
          label: other.title,
          color: c.glow,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => TaskDetailsScreen(taskId: other.id),
            ),
          ),
        ),
      );
    }
    if (chips.isEmpty) {
      return const TaskEmptyHint(text: 'সম্পর্কিত কাজ পাওয়া যায়নি');
    }
    return Wrap(spacing: 6, runSpacing: 6, children: chips);
  }

  String _reminderText(TaskProfile profile, Task task) {
    final own = profile.reminderAt == null
        ? null
        : taskDateLabel(profile.reminderAt);
    final recurrence = task.recurrenceObj;
    if (recurrence == null) return own ?? 'নির্ধারিত নয়';
    final time =
        '${recurrence.hour.toString().padLeft(2, '0')}:'
        '${recurrence.minute.toString().padLeft(2, '0')}';
    return own == null
        ? '${recurrence.label}, $time'
        : '$own • ${recurrence.label}';
  }

  Widget _actionBar(AppColors c) {
    final task = _task!;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(
          color: c.surfaceColor.withValues(alpha: 0.98),
          border: Border(
            top: BorderSide(color: c.textSecondary.withValues(alpha: 0.12)),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _openFocusSheet(task),
                icon: const Icon(Icons.center_focus_strong_rounded, size: 18),
                label: const Text('ফোকাস সেশন'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.glow,
                  side: BorderSide(color: c.glow.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _toggleComplete(task),
                icon: Icon(
                  task.isCompleted ? Icons.replay_rounded : Icons.check_rounded,
                  size: 18,
                ),
                label: Text(task.isCompleted ? 'আবার খোলো' : 'শেষ করো'),
                style: FilledButton.styleFrom(
                  backgroundColor: task.isCompleted
                      ? c.textSecondary
                      : c.lowPriority,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleComplete(Task task) async {
    final completing = !task.isCompleted;
    final spawned = await TaskOperations.setCompleted(task, completing);
    if (!mounted) return;
    setState(() {});
    _snack(
      completing
          ? (spawned == null
                ? '✅ কাজ শেষ হয়েছে'
                : '✅ শেষ — 🔁 পরের সংঘটনও তৈরি হয়েছে')
          : '↩️ আবার খোলা হলো',
    );
  }

  void _openFocusSheet(Task task) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FocusSessionSheet(
        task: task,
        onFinished: (minutes) async {
          await TaskOperations.addFocusMinutes(task, minutes);
          if (mounted) setState(() {});
        },
      ),
    );
  }

  void _snack(String message) {
    final c = AppTheme.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, textAlign: TextAlign.center),
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.surfaceColor,
        duration: const Duration(seconds: 2),
      ),
    );
  }
}

/// Simple, battery-friendly focus timer. Adds elapsed minutes to the task's
/// actual duration only when the user stops the session.
class _FocusSessionSheet extends StatefulWidget {
  final Task task;
  final Future<void> Function(int minutes) onFinished;

  const _FocusSessionSheet({required this.task, required this.onFinished});

  @override
  State<_FocusSessionSheet> createState() => _FocusSessionSheetState();
}

class _FocusSessionSheetState extends State<_FocusSessionSheet> {
  static const _presets = [15, 25, 45, 60];
  int _target = 25;
  int _elapsedSeconds = 0;
  Timer? _timer;
  bool _running = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    _timer?.cancel();
    setState(() => _running = true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _elapsedSeconds++);
      if (_elapsedSeconds >= _target * 60) {
        _stop(auto: true);
      }
    });
  }

  Future<void> _stop({bool auto = false}) async {
    _timer?.cancel();
    if (!mounted) return;
    final minutes = (_elapsedSeconds / 60).ceil().clamp(0, 24 * 60).toInt();
    setState(() => _running = false);
    if (minutes > 0) {
      await widget.onFinished(minutes);
    }
    if (!mounted) return;
    Navigator.of(context).maybePop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          auto
              ? '🎯 $_target মিনিটের ফোকাস সম্পন্ন'
              : '⏱️ $minutes মিনিট যোগ হলো',
          textAlign: TextAlign.center,
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String get _clock {
    final remaining = (_target * 60 - _elapsedSeconds).clamp(0, 24 * 60 * 60);
    final m = remaining ~/ 60;
    final s = remaining % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🎯', style: TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ফোকাস সেশন',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  _timer?.cancel();
                  Navigator.of(context).maybePop();
                },
                icon: Icon(Icons.close_rounded, color: c.textSecondary),
              ),
            ],
          ),
          Text(
            widget.task.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: c.textSecondary),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              _clock,
              style: TextStyle(
                fontSize: 44,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
                color: c.glow,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (final preset in _presets)
                ChoiceChip(
                  label: Text('$preset মি'),
                  selected: _target == preset,
                  onSelected: _running
                      ? null
                      : (_) => setState(() {
                          _target = preset;
                          _elapsedSeconds = 0;
                        }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _running ? null : _start,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(_running ? 'চলছে…' : 'শুরু করো'),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _running ? () => _stop() : null,
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('থামাও'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.expense,
                    side: BorderSide(color: c.expense.withValues(alpha: 0.5)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

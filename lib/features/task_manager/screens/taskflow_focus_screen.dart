import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/glass_card.dart';
import '../models/taskflow_models.dart';
import '../repositories/taskflow_repositories.dart';
import '../services/task_focus_service.dart';
import '../services/task_operations.dart';

/// Phase 9 focus/Pomodoro + productivity analytics dashboard.
class TaskflowFocusView extends StatefulWidget {
  const TaskflowFocusView({super.key});

  @override
  State<TaskflowFocusView> createState() => _TaskflowFocusViewState();
}

class _TaskflowFocusViewState extends State<TaskflowFocusView> {
  Timer? _ticker;
  PomodoroConfig _config = const PomodoroConfig();
  String? _selectedTaskId;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && TaskFocusService.activeSession() != null) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        Hive.box<Task>('tasks').listenable(),
        FocusSessionRepository.listenable,
      ]),
      builder: (context, _) {
        final tasks = Hive.box<Task>('tasks').values.toList();
        final open = tasks.where((t) => !t.isCompleted && !t.archived).toList();
        final session = TaskFocusService.activeSession();
        final summary = TaskAnalyticsService.summarize(
          tasks,
          FocusSessionRepository.all(),
        );

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            Text(
              'ফোকাস ও Pomodoro',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            if (session == null)
              _startCard(context, c, open)
            else
              _activeCard(context, c, session, tasks),
            const SizedBox(height: 18),
            Text(
              'উৎপাদনশীলতা',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _stat(c, 'আজ শেষ', '${summary.completedToday}'),
                _stat(c, 'এই সপ্তাহে', '${summary.completedWeek}'),
                _stat(c, 'এই মাসে', '${summary.completedMonth}'),
                _stat(c, 'ওভারডিউ', '${summary.overdue}'),
                _stat(
                  c,
                  'শেষের হার',
                  '${(summary.completionRate * 100).round()}%',
                ),
                _stat(c, 'সপ্তাহের ফোকাস', '${summary.focusMinutesWeek} মিনিট'),
                _stat(
                  c,
                  'বাকি আনুমানিক',
                  '${summary.estimatedMinutesOpen} মিনিট',
                ),
                _stat(c, 'আসল সময়', '${summary.actualMinutesCompleted} মিনিট'),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'গত ৭ দিনে শেষ করা কাজ',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            _weekBars(c, summary.last7DaysCompleted),
          ],
        );
      },
    );
  }

  Widget _startCard(BuildContext context, AppColors c, List<Task> open) {
    _selectedTaskId ??= open.isEmpty ? null : open.first.id;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (open.isEmpty)
            Text(
              'খোলা কাজ নেই। আগে একটি কাজ যোগ করো।',
              style: TextStyle(fontSize: 12.5, color: c.textSecondary),
            )
          else ...[
            DropdownButtonFormField<String>(
              initialValue: _selectedTaskId,
              decoration: const InputDecoration(labelText: 'কোন কাজে ফোকাস?'),
              items: [
                for (final task in open.take(50))
                  DropdownMenuItem(
                    value: task.id,
                    child: Text(
                      task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _selectedTaskId = value),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final minutes in [15, 25, 45, 60])
                  ChoiceChip(
                    label: Text('$minutes মিনিট'),
                    selected: _config.focusMinutes == minutes,
                    onSelected: (_) => setState(
                      () => _config = PomodoroConfig(
                        focusMinutes: minutes,
                        shortBreakMinutes: _config.shortBreakMinutes,
                        longBreakMinutes: _config.longBreakMinutes,
                        cyclesBeforeLongBreak: _config.cyclesBeforeLongBreak,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _selectedTaskId == null
                  ? null
                  : () => TaskFocusService.start(
                      _selectedTaskId!,
                      config: _config,
                    ),
              icon: const Icon(Icons.play_arrow_rounded, size: 17),
              label: const Text('ফোকাস শুরু', style: TextStyle(fontSize: 12)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _activeCard(
    BuildContext context,
    AppColors c,
    FocusSession session,
    List<Task> tasks,
  ) {
    final task = TaskOperations.findById(session.taskId);
    final elapsed = TaskFocusService.elapsedSeconds(session);
    final target =
        ((session.extra['focusMinutes'] as num?)?.toInt() ?? 25) * 60;
    final remaining = target - elapsed;
    final running =
        TaskFocusService.stateOf(session) == TaskFocusService.stateRunning;
    String clock(int seconds) {
      final safe = seconds < 0 ? 0 : seconds;
      final m = (safe ~/ 60).toString().padLeft(2, '0');
      final s = (safe % 60).toString().padLeft(2, '0');
      return '$m:$s';
    }

    return GlassCard(
      padding: const EdgeInsets.all(16),
      borderRadius: BorderRadius.circular(10),
      accent: c.primary,
      child: Column(
        children: [
          Text(
            task?.title ?? 'কাজ',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            clock(remaining),
            style: TextStyle(
              fontSize: 42,
              fontWeight: FontWeight.w800,
              color: remaining < 0 ? c.expense : c.primary,
            ),
          ),
          Text(
            'কেটেছে ${clock(elapsed)} · ${running ? 'চলছে' : 'থামানো'}',
            style: TextStyle(fontSize: 11.5, color: c.textSecondary),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              if (running)
                OutlinedButton.icon(
                  onPressed: () => TaskFocusService.pause(session),
                  icon: const Icon(Icons.pause_rounded, size: 16),
                  label: const Text('থামাও'),
                )
              else
                FilledButton.icon(
                  onPressed: () => TaskFocusService.resume(session),
                  icon: const Icon(Icons.play_arrow_rounded, size: 16),
                  label: const Text('আবার শুরু'),
                ),
              FilledButton.icon(
                onPressed: () async {
                  await TaskFocusService.finish(session);
                  if (task != null) {
                    await TaskOperations.addFocusMinutes(
                      task,
                      (elapsed / 60).round(),
                    );
                  }
                },
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('শেষ'),
              ),
              TextButton(
                onPressed: () =>
                    TaskFocusService.finish(session, cancelled: true),
                child: const Text('বাতিল'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(AppColors c, String label, String value) {
    return SizedBox(
      width: 150,
      child: GlassCard(
        padding: const EdgeInsets.all(12),
        borderRadius: BorderRadius.circular(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: c.primary,
              ),
            ),
            Text(label, style: TextStyle(fontSize: 11, color: c.textSecondary)),
          ],
        ),
      ),
    );
  }

  Widget _weekBars(AppColors c, List<int> values) {
    final max = values.fold<int>(1, (a, b) => a > b ? a : b);
    const labels = ['৬দি', '৫দি', '৪দি', '৩দি', '২দি', 'গতকাল', 'আজ'];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Column(
              children: [
                Text(
                  '${values[i]}',
                  style: TextStyle(fontSize: 10, color: c.textSecondary),
                ),
                const SizedBox(height: 4),
                Container(
                  height: 12 + 64 * (values[i] / max),
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: c.primary.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  labels[i],
                  style: TextStyle(fontSize: 9.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

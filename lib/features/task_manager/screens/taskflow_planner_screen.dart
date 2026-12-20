import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/glass_card.dart';
import '../models/taskflow_models.dart';
import '../repositories/taskflow_repositories.dart';
import '../services/task_cloud_planner_service.dart';
import '../services/task_local_ai_service.dart';
import 'task_details_screen.dart';

/// Phase 7 local plan + Phase 8 cloud AI planner with preview/approval.
/// Nothing here mutates tasks without an explicit tap.
class TaskflowPlannerView extends StatefulWidget {
  const TaskflowPlannerView({super.key});

  @override
  State<TaskflowPlannerView> createState() => _TaskflowPlannerViewState();
}

class _TaskflowPlannerViewState extends State<TaskflowPlannerView> {
  final _prompt = TextEditingController();
  bool _generating = false;
  String? _error;
  final Set<int> _selected = {};

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        Hive.box<Task>('tasks').listenable(),
        AIPlanDraftRepository.listenable,
      ]),
      builder: (context, _) {
        final tasks = Hive.box<Task>('tasks').values.toList();
        final plan = TaskLocalAiService.dailyPlan(tasks);
        final duplicates = TaskLocalAiService.possibleDuplicates(tasks);
        final drafts = AIPlanDraftRepository.all()
            .where((d) => d.status == 'draft')
            .toList();

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            Text(
              'আজকের সাজানো পরিকল্পনা (অফলাইন)',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'মোট আনুমানিক কাজ: ${TaskLocalAiService.workloadMinutes(tasks)} মিনিট। '
              'এটি শুধু পরামর্শ — নিজে থেকে কিছু বদলায় না।',
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
            const SizedBox(height: 10),
            if (plan.isEmpty)
              Text(
                'খোলা কোনো কাজ নেই।',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              ),
            for (var i = 0; i < plan.length && i < 15; i++)
              GlassCard(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                borderRadius: BorderRadius.circular(10),
                margin: const EdgeInsets.only(bottom: 8),
                accent: plan[i].blocked ? c.expense : c.primary,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TaskDetailsScreen(taskId: plan[i].task.id),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: c.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            plan[i].task.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            plan[i].reason,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: plan[i].blocked
                                  ? c.expense
                                  : c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (duplicates.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'সম্ভাব্য একই কাজ: ${duplicates.length} জোড়া',
                style: TextStyle(fontSize: 12, color: c.mediumPriority),
              ),
              for (final pair in duplicates.take(5))
                Text(
                  '• ${pair.$1.title} ↔ ${pair.$2.title}',
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
            ],
            const SizedBox(height: 18),
            Text(
              'Cloud AI পরিকল্পনা',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'শুধু তোমার লেখা পরিকল্পনার অনুরোধটাই provider-এর কাছে যাবে; '
              'কাজের তালিকা বা key যাবে না। প্রস্তাব আগে দেখে অনুমোদন দিলেই কাজ তৈরি হবে।',
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _prompt,
              maxLines: 3,
              style: TextStyle(fontSize: 13, color: c.textPrimary),
              decoration: InputDecoration(
                hintText: 'যেমন: Plan my English study for 7 days',
                hintStyle: TextStyle(fontSize: 12, color: c.textSecondary),
                filled: true,
                fillColor: c.cardColor.withValues(alpha: 0.6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _generating ? null : _generate,
              icon: _generating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_rounded, size: 16),
              label: Text(
                _generating ? 'ভাবছে…' : 'পরিকল্পনা বানাও',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 11.5, color: c.expense),
                ),
              ),
            for (final draft in drafts) _draftCard(context, c, draft),
          ],
        );
      },
    );
  }

  Widget _draftCard(BuildContext context, AppColors c, AIPlanDraft draft) {
    final items = TaskCloudPlannerService.itemsOf(draft);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      borderRadius: BorderRadius.circular(10),
      margin: const EdgeInsets.only(top: 12),
      accent: c.secondary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            draft.summary.isEmpty ? 'AI প্রস্তাব' : draft.summary,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < items.length; i++)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _selected.contains(i),
              onChanged: (value) => setState(() {
                if (value == true) {
                  _selected.add(i);
                } else {
                  _selected.remove(i);
                }
              }),
              title: Text(
                items[i].title,
                style: TextStyle(fontSize: 12.5, color: c.textPrimary),
              ),
              subtitle: Text(
                [
                  'অগ্রাধিকার ${items[i].priority}',
                  if (items[i].estimatedMinutes > 0)
                    '${items[i].estimatedMinutes} মিনিট',
                  if (items[i].subtasks.isNotEmpty)
                    '${items[i].subtasks.length}টি ধাপ',
                ].join(' · '),
                style: TextStyle(fontSize: 10.5, color: c.textSecondary),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => _apply(draft, null),
                child: const Text(
                  'সব অনুমোদন',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
              OutlinedButton(
                onPressed: _selected.isEmpty
                    ? null
                    : () => _apply(draft, {..._selected}),
                child: const Text('বাছাগুলো', style: TextStyle(fontSize: 11.5)),
              ),
              TextButton(
                onPressed: () => TaskCloudPlannerService.rejectDraft(draft),
                child: const Text('বাদ দাও', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _generate() async {
    setState(() {
      _generating = true;
      _error = null;
    });
    final draft = await TaskCloudPlannerService.generateDraft(_prompt.text);
    if (!mounted) return;
    setState(() {
      _generating = false;
      if (draft == null) {
        _error =
            'AI পরিকল্পনা পাওয়া যায়নি। Online AI চালু আছে কিনা, key ও সংযোগ দেখো; '
            'অফলাইন পরিকল্পনা ওপরে আছেই।';
      } else {
        _selected
          ..clear()
          ..addAll(
            List.generate(
              TaskCloudPlannerService.itemsOf(draft).length,
              (i) => i,
            ),
          );
      }
    });
  }

  Future<void> _apply(AIPlanDraft draft, Set<int>? selected) async {
    final created = await TaskCloudPlannerService.applyDraft(
      draft,
      selectedIndexes: selected,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${created.length}টি কাজ তৈরি হলো')));
    setState(_selected.clear);
  }
}

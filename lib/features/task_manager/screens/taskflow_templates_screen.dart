import 'package:flutter/material.dart';

import '../../../../theme/app_theme.dart';
import '../../../../widgets/glass_card.dart';
import '../repositories/task_template_repository.dart';
import '../services/task_template_service.dart';
import 'task_details_screen.dart';

/// Phase 6 template library: preview, instantiate, duplicate, delete.
class TaskflowTemplatesView extends StatefulWidget {
  const TaskflowTemplatesView({super.key});

  @override
  State<TaskflowTemplatesView> createState() => _TaskflowTemplatesViewState();
}

class _TaskflowTemplatesViewState extends State<TaskflowTemplatesView> {
  @override
  void initState() {
    super.initState();
    TaskTemplateService.ensureYoutubeTemplate();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AnimatedBuilder(
      animation: TaskTemplateRepository.listenable,
      builder: (context, _) {
        final templates = TaskTemplateRepository.all();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'টেমপ্লেট লাইব্রেরি',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _create(context),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('নতুন', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (templates.isEmpty)
              Text(
                'কোনো টেমপ্লেট নেই।',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              ),
            for (final template in templates) _card(context, c, template),
          ],
        );
      },
    );
  }

  Widget _card(BuildContext context, AppColors c, TaskTemplate template) {
    final stages = TaskTemplateService.stagesOf(template);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      borderRadius: BorderRadius.circular(10),
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.dashboard_customize_rounded,
                size: 18,
                color: c.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  template.name,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'টেমপ্লেটের অপশন',
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 18,
                  color: c.textSecondary,
                ),
                onSelected: (value) async {
                  if (value == 'duplicate') {
                    await TaskTemplateService.duplicate(template);
                  } else if (value == 'delete') {
                    await TaskTemplateRepository.delete(template.id);
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'duplicate', child: Text('কপি করো')),
                  PopupMenuItem(value: 'delete', child: Text('মুছে ফেলো')),
                ],
              ),
            ],
          ),
          if (template.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                template.description,
                style: TextStyle(fontSize: 11.5, color: c.textSecondary),
              ),
            ),
          const SizedBox(height: 8),
          for (var i = 0; i < stages.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '${i + 1}. ${stages[i].title}'
                '${stages[i].estimatedMinutes > 0 ? ' · ${stages[i].estimatedMinutes} মিনিট' : ''}',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => _use(context, template),
            icon: const Icon(Icons.play_arrow_rounded, size: 16),
            label: const Text(
              'এই টেমপ্লেটে কাজ বানাও',
              style: TextStyle(fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _use(BuildContext context, TaskTemplate template) async {
    final controller = TextEditingController(text: template.title);
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(template.name),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'মূল কাজের নাম'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('বাতিল'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('বানাও'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.isEmpty || !context.mounted) return;
    final parent = await TaskTemplateService.instantiate(
      template,
      title: title,
    );
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => TaskDetailsScreen(taskId: parent.id)),
    );
  }

  Future<void> _create(BuildContext context) async {
    final name = TextEditingController();
    final stagesText = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('নতুন টেমপ্লেট'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'টেমপ্লেটের নাম'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: stagesText,
              maxLines: 5,
              decoration: const InputDecoration(
                hintText: 'প্রতি লাইনে একটি ধাপ',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('বাতিল'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('সংরক্ষণ'),
          ),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      await TaskTemplateService.createTemplate(
        name: name.text,
        stages: [
          for (final line in stagesText.text.split('\n'))
            if (line.trim().isNotEmpty) TemplateStage(title: line.trim()),
        ],
      );
    }
    name.dispose();
    stagesText.dispose();
  }
}

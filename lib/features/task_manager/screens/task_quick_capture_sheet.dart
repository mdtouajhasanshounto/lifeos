import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../models/task.dart';
import '../../../../services/ai_settings.dart';
import '../../../../theme/app_theme.dart';
import '../models/task_category.dart';
import '../repositories/task_cover_repository.dart';
import '../repositories/task_profile_repository.dart';
import '../repositories/task_template_repository.dart';
import '../services/task_ai_assistant.dart';
import '../widgets/task_cover_view.dart';
import '../widgets/task_ui.dart';

/// Very small capture form: title + a few optional defaults, saved instantly.
///
/// It never blocks on AI or images, so capture always works offline.
class TaskQuickCaptureSheet extends StatefulWidget {
  const TaskQuickCaptureSheet({super.key});

  @override
  State<TaskQuickCaptureSheet> createState() => _TaskQuickCaptureSheetState();
}

class _TaskQuickCaptureSheetState extends State<TaskQuickCaptureSheet> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  String? _category;
  int _priority = 1;
  DateTime? _deadline;
  bool _saving = false;

  static const _uuid = Uuid();

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final spec = TaskCategoryCatalog.resolve(_category);
    final preview = Task(
      id: 'preview',
      title: _title.text.trim().isEmpty ? 'নতুন কাজ' : _title.text.trim(),
      category: _category,
      createdAt: DateTime.now(),
    );
    final templates = TaskTemplateRepository.all();

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        18,
        12,
        18,
        18 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: c.textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('⚡', style: TextStyle(fontSize: 19)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'দ্রুত ক্যাপচার',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                if (templates.isNotEmpty)
                  PopupMenuButton<String>(
                    tooltip: 'টেমপ্লেট',
                    icon: Icon(Icons.bookmarks_outlined, color: c.secondary),
                    onSelected: (id) {
                      TaskTemplate? template;
                      for (final item in templates) {
                        if (item.id == id) {
                          template = item;
                          break;
                        }
                      }
                      if (template != null) _applyTemplate(template);
                    },
                    itemBuilder: (_) => [
                      for (final template in templates)
                        PopupMenuItem(
                          value: template.id,
                          child: Text(
                            template.name,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.close_rounded, color: c.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 4),
            TaskCoverView(
              task: preview,
              config: null,
              height: 92,
              showTitle: false,
              borderRadius: BorderRadius.circular(14),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              autofocus: true,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() {}),
              style: TextStyle(fontSize: 14, color: c.textPrimary),
              decoration: _decoration(c, 'কী করতে হবে?'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _description,
              minLines: 1,
              maxLines: 3,
              style: TextStyle(fontSize: 12.5, color: c.textPrimary),
              decoration: _decoration(c, 'বর্ণনা (ঐচ্ছিক)'),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ActionChip(
                  avatar: Text(
                    spec.emoji,
                    style: const TextStyle(fontSize: 13),
                  ),
                  label: Text(spec.label),
                  onPressed: _pickCategory,
                ),
                for (final value in [0, 1, 2])
                  ChoiceChip(
                    label: Text(taskPriorityLabel(value)),
                    selected: _priority == value,
                    onSelected: (_) => setState(() => _priority = value),
                  ),
                ActionChip(
                  avatar: Icon(
                    Icons.event_rounded,
                    size: 15,
                    color: c.textSecondary,
                  ),
                  label: Text(
                    _deadline == null ? 'ডেডলাইন' : taskShortDate(_deadline),
                  ),
                  onPressed: _pickDeadline,
                ),
                if (_deadline != null)
                  ActionChip(
                    avatar: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: c.textSecondary,
                    ),
                    label: const Text('তারিখ সরাও'),
                    onPressed: () => setState(() => _deadline = null),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _aiDraft,
                    icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: const Text(
                      'AI ড্রাফট',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_rounded, size: 17),
                    label: Text(_saving ? 'সেভ…' : 'যোগ করো'),
                    style: FilledButton.styleFrom(
                      backgroundColor: c.primary,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              AiSettings.onlineEnabled
                  ? 'AI শুধু ফর্ম পূরণের প্রস্তাব দেবে — যোগ করার আগে তুমি দেখবে।'
                  : 'AI বন্ধ থাকলেও দ্রুত ক্যাপচার পুরোপুরি কাজ করবে।',
              style: TextStyle(fontSize: 9.5, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _decoration(AppColors c, String hint) => InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(fontSize: 12, color: c.textSecondary),
    filled: true,
    fillColor: c.background.withValues(alpha: 0.35),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
  );

  void _applyTemplate(TaskTemplate template) {
    setState(() {
      _title.text = template.title;
      _description.text = template.description;
      _category = template.category;
      _priority = template.priority;
    });
  }

  Future<void> _pickCategory() async {
    final c = AppTheme.of(context);
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: c.surfaceColor,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final spec in TaskCategoryCatalog.all)
              ListTile(
                leading: Text(spec.emoji, style: const TextStyle(fontSize: 17)),
                title: Text(spec.label),
                onTap: () => Navigator.pop(ctx, spec.key),
              ),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _category = picked);
  }

  Future<void> _pickDeadline() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _deadline ?? now,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 10),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_deadline ?? now),
    );
    if (time == null) return;
    setState(() {
      _deadline = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _aiDraft() async {
    final text = _title.text.trim();
    if (text.isEmpty) {
      _snack('আগে এক লাইনে লেখো');
      return;
    }
    if (!AiSettings.onlineEnabled) {
      _snack('Online AI বন্ধ — More → AI ENGINE থেকে চালু করো');
      return;
    }
    final c = AppTheme.of(context);
    final consent = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'AI-তে পাঠাবে?',
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: Text(
          'তোমার লেখা “$text” ${AiSettings.provider} সার্ভারে পাঠানো হবে। '
          'ফলাফল শুধু প্রস্তাব; যোগ করার আগে তুমি যাচাই করবে।',
          style: TextStyle(fontSize: 12, height: 1.45, color: c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('না', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('পাঠাও'),
          ),
        ],
      ),
    );
    if (consent != true) return;
    _snack('AI ভাবছে…');
    final draft = await TaskAiAssistant.draftTask(text);
    if (!mounted) return;
    if (draft == null) {
      _snack('AI উত্তর দিতে পারছে না — offline আছ?');
      return;
    }
    final apply = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'AI প্রস্তাব',
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: Text(
          [
            if (draft.title != null) 'শিরোনাম: ${draft.title}',
            if (draft.category != null)
              'বিভাগ: ${TaskCategoryCatalog.labelOf(draft.category)}',
            if (draft.priority != null)
              'অগ্রাধিকার: ${taskPriorityLabel(draft.priority!)}',
            if (draft.deadline != null)
              'ডেডলাইন: ${taskDateLabel(draft.deadline)}',
            if (draft.tags.isNotEmpty) 'ট্যাগ: ${draft.tags.join(', ')}',
          ].join('\n'),
          style: TextStyle(fontSize: 12, height: 1.5, color: c.textPrimary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('বাতিল', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ফর্মে বসাও'),
          ),
        ],
      ),
    );
    if (apply != true) return;
    setState(() {
      if (draft.title != null) _title.text = draft.title!;
      if (draft.description != null) _description.text = draft.description!;
      if (draft.category != null) _category = draft.category;
      if (draft.priority != null) _priority = draft.priority!;
      if (draft.deadline != null) _deadline = draft.deadline;
    });
    _snack('ফর্মে বসানো হলো — যাচাই করে যোগ করো');
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      _snack('শিরোনাম দিতে হবে');
      return;
    }
    setState(() => _saving = true);
    try {
      final now = DateTime.now();
      final task = Task(
        id: _uuid.v4(),
        title: title,
        description: _description.text.trim().isEmpty
            ? null
            : _description.text.trim(),
        priority: _priority,
        createdAt: now,
        deadline: _deadline,
        category: _category,
        history: [
          {
            'at': now.toIso8601String(),
            'action': 'তৈরি',
            'detail': 'দ্রুত ক্যাপচার',
          },
        ],
      );
      await Hive.box<Task>('tasks').add(task);

      // Deterministic cover config is not written here; auto mode is the
      // default and needs no row at all.
      final profile = TaskProfileRepository.get(task.id);
      profile.fieldsCategory = _category;
      await TaskProfileRepository.put(profile);
      await TaskCoverRepository.delete(task.id);

      if (!mounted) return;
      _snack('✅ “$title” যোগ হয়েছে');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        _snack('যোগ হয়নি: $error');
      }
    }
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

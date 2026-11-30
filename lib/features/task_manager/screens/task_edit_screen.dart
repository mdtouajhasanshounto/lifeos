import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../../models/task.dart';
import '../../../../services/ai_settings.dart';
import '../../../../theme/app_theme.dart';
import '../models/task_category.dart';
import '../models/task_cover_config.dart';
import '../models/task_field.dart';
import '../models/task_profile.dart';
import '../repositories/task_cover_repository.dart';
import '../repositories/task_profile_repository.dart';
import '../repositories/task_template_repository.dart';
import '../repositories/task_trash_repository.dart';
import '../repositories/task_version_repository.dart';
import '../services/reschedule_service.dart';
import '../services/task_ai_assistant.dart';
import '../services/task_category_service.dart';
import '../services/task_cover_service.dart';
import '../services/task_cover_store.dart';
import '../services/task_duplicate_service.dart';
import '../services/task_operations.dart';
import '../services/task_snapshot.dart';
import '../widgets/task_cover_view.dart';
import '../widgets/task_ui.dart';

/// Full metadata editor for one task.
///
/// This is the only screen in LifeOS that edits task metadata. It is reached
/// exclusively from the centralized Task Edit Center (and nowhere from ordinary
/// cards, the details screen or other modules).
class TaskEditScreen extends StatefulWidget {
  final String taskId;

  const TaskEditScreen({super.key, required this.taskId});

  @override
  State<TaskEditScreen> createState() => _TaskEditScreenState();
}

class _TaskEditScreenState extends State<TaskEditScreen> {
  Task? _task;
  late TaskProfile _profile;
  late TaskCoverConfig _cover;
  TaskProfile? _originalProfile;

  final _title = TextEditingController();
  final _description = TextEditingController();
  final _notes = TextEditingController();
  final _estimated = TextEditingController();
  final _tagInput = TextEditingController();
  final _fieldControllers = <String, TextEditingController>{};

  String? _category;
  int _priority = 1;
  DateTime? _deadline;
  DateTime? _startAt;
  DateTime? _reminderAt;
  List<String> _tags = [];
  List<String> _related = [];
  Map<String, String> _customFields = {};
  final List<String> _newSubtasks = [];
  final List<TaskAttachment> _attachments = [];

  String _coverMode = TaskCoverConfig.modeAuto;
  String? _coverStyleKey;
  String? _coverImagePath;

  Map<String, String> _errors = {};
  List<Task> _duplicates = [];
  bool _saving = false;
  bool _dirty = false;
  bool _ready = false;

  static const _uuid = Uuid();

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final task = TaskOperations.findById(widget.taskId);
    if (task == null) return;
    _task = task;
    _profile = TaskProfileRepository.get(task.id);
    _originalProfile = TaskProfile.fromMap(_profile.toMap());
    _cover = TaskCoverRepository.get(task.id);

    _title.text = task.title;
    _description.text = task.description ?? '';
    _notes.text = _profile.notes ?? '';
    _estimated.text = task.estimatedMinutes > 0
        ? task.estimatedMinutes.toString()
        : '';
    _category = task.category;
    _priority = task.priority;
    _deadline = task.deadline;
    _startAt = _profile.startAt;
    _reminderAt = _profile.reminderAt;
    _tags = [..._profile.tags];
    _related = [..._profile.relatedTaskIds];
    _customFields = {..._profile.customFields};
    _attachments
      ..clear()
      ..addAll(_profile.attachments);

    for (final entry in _profile.fields.entries) {
      final value = entry.value?.toString() ?? '';
      if (value.isNotEmpty) {
        _fieldControllers.putIfAbsent(
          entry.key,
          () => TextEditingController(text: value),
        );
      }
    }

    _coverMode = _cover.mode;
    _coverStyleKey = _cover.styleKey;
    _coverImagePath = _cover.imagePath;

    _dirty = false;
    _ready = true;
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _notes.dispose();
    _estimated.dispose();
    _tagInput.dispose();
    for (final controller in _fieldControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlFor(String key) => _fieldControllers.putIfAbsent(
    key,
    () => TextEditingController(text: _profile.fields[key]?.toString() ?? ''),
  );

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final task = _task;
    if (!_ready || task == null) {
      return Scaffold(
        backgroundColor: c.background,
        appBar: AppBar(backgroundColor: Colors.transparent),
        body: Center(
          child: Text(
            'কাজটি পাওয়া যায়নি',
            style: TextStyle(color: c.textSecondary),
          ),
        ),
      );
    }

    final spec = TaskCategoryCatalog.resolve(_category);
    final fields = spec.fields;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: Icon(Icons.close_rounded, color: c.textPrimary),
          onPressed: _confirmDiscard,
        ),
        title: const Text('Task সম্পাদনা'),
        actions: [
          IconButton(
            tooltip: 'টেমপ্লেট হিসেবে সেভ',
            onPressed: _saveAsTemplate,
            icon: Icon(Icons.bookmark_add_outlined, color: c.textSecondary),
          ),
          IconButton(
            tooltip: 'রিসাইকেল বিনে ফেলো',
            onPressed: _softDelete,
            icon: Icon(Icons.delete_outline_rounded, color: c.expense),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        physics: const BouncingScrollPhysics(),
        children: [
          _coverEditor(c, task),
          const SizedBox(height: 14),
          TaskSectionCard(
            title: 'মূল তথ্য',
            emoji: '📌',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label(c, 'শিরোনাম'),
                TextField(
                  controller: _title,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _onTitleChanged(),
                  style: TextStyle(fontSize: 13.5, color: c.textPrimary),
                  decoration: _inputDecoration(c, hint: 'কাজের নাম'),
                ),
                if (_duplicates.isNotEmpty) _duplicateWarning(c),
                const SizedBox(height: 12),
                _label(c, 'বর্ণনা'),
                TextField(
                  controller: _description,
                  minLines: 2,
                  maxLines: 5,
                  onChanged: (_) => _markDirty(),
                  style: TextStyle(fontSize: 13, color: c.textPrimary),
                  decoration: _inputDecoration(c, hint: 'বিস্তারিত (ঐচ্ছিক)'),
                ),
                const SizedBox(height: 12),
                _label(c, 'বিভাগ'),
                _categoryPicker(c, spec),
                const SizedBox(height: 12),
                _label(c, 'অগ্রাধিকার'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final value in [0, 1, 2])
                      ChoiceChip(
                        label: Text(taskPriorityLabel(value)),
                        selected: _priority == value,
                        onSelected: (_) {
                          setState(() => _priority = value);
                          _markDirty();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _label(c, 'সময় ও তারিখ'),
                _dateTile(
                  c,
                  icon: Icons.play_circle_outline_rounded,
                  label: 'শুরুর তারিখ',
                  value: _startAt,
                  onPick: () async {
                    final picked = await _pickDateTime(_startAt);
                    if (picked != null) {
                      setState(() => _startAt = picked);
                      _markDirty();
                    }
                  },
                  onClear: () {
                    setState(() => _startAt = null);
                    _markDirty();
                  },
                ),
                _dateTile(
                  c,
                  icon: Icons.event_rounded,
                  label: 'ডেডলাইন',
                  value: _deadline,
                  onPick: () async {
                    final picked = await _pickDateTime(_deadline);
                    if (picked != null) {
                      setState(() => _deadline = picked);
                      _markDirty();
                    }
                  },
                  onClear: () {
                    setState(() => _deadline = null);
                    _markDirty();
                  },
                ),
                _dateTile(
                  c,
                  icon: Icons.notifications_active_outlined,
                  label: 'রিমাইন্ডার',
                  value: _reminderAt,
                  onPick: () async {
                    final picked = await _pickDateTime(_reminderAt);
                    if (picked != null) {
                      setState(() => _reminderAt = picked);
                      _markDirty();
                    }
                  },
                  onClear: () {
                    setState(() => _reminderAt = null);
                    _markDirty();
                  },
                ),
                const SizedBox(height: 6),
                TaskInfoRow(
                  label: 'আনুমানিক সময়',
                  value: taskDurationLabel(task.estimatedMinutes),
                  icon: Icons.hourglass_empty_rounded,
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: _estimated,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => _markDirty(),
                  style: TextStyle(fontSize: 13, color: c.textPrimary),
                  decoration: _inputDecoration(c, hint: 'কত মিনিট লাগবে?'),
                ),
                if (_rescheduleSuggestion() != null) ...[
                  const SizedBox(height: 8),
                  _suggestionBanner(c, _rescheduleSuggestion()!),
                ],
              ],
            ),
          ),
          TaskSectionCard(
            title: '${spec.emoji} ${spec.label} — নির্দিষ্ট তথ্য',
            emoji: '🧾',
            child: fields.isEmpty
                ? const TaskEmptyHint(
                    text: 'এই বিভাগে নির্দিষ্ট কোনো ফিল্ড নেই — কাস্টম ফিল্ড ব্যবহার করো',
                  )
                : Column(
                    children: [
                      for (final field in fields) _categoryField(c, field),
                    ],
                  ),
          ),
          TaskSectionCard(
            title: 'ট্যাগ',
            emoji: '🏷️',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_tags.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tag in _tags)
                        InputChip(
                          label: Text(
                            tag,
                            style: const TextStyle(fontSize: 10.5),
                          ),
                          onDeleted: () {
                            setState(() => _tags.remove(tag));
                            _markDirty();
                          },
                        ),
                    ],
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _tagInput,
                        style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                        onSubmitted: (_) => _addTag(),
                        decoration: _inputDecoration(c, hint: 'নতুন ট্যাগ'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      onPressed: _addTag,
                      icon: const Icon(Icons.add_rounded, size: 18),
                    ),
                  ],
                ),
              ],
            ),
          ),
          TaskSectionCard(
            title: 'ব্যক্তিগত নোট',
            emoji: '🗒️',
            child: TextField(
              controller: _notes,
              minLines: 3,
              maxLines: 8,
              onChanged: (_) => _markDirty(),
              style: TextStyle(fontSize: 12.5, color: c.textPrimary),
              decoration: _inputDecoration(c, hint: 'শুধু তুমি দেখবে'),
            ),
          ),
          TaskSectionCard(
            title: 'সংযুক্তি',
            emoji: '📎',
            trailing: TextButton.icon(
              onPressed: _pickAttachment,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 16),
              label: const Text('ছবি', style: TextStyle(fontSize: 11)),
            ),
            child: _attachments.isEmpty
                ? const TaskEmptyHint(text: 'কোনো সংযুক্তি নেই (শুধু ছবি)')
                : Column(
                    children: [
                      for (final attachment in _attachments)
                        Row(
                          children: [
                            Icon(
                              Icons.image_outlined,
                              size: 17,
                              color: c.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                attachmentName(attachment),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: c.textPrimary,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: c.textSecondary,
                              ),
                              onPressed: () {
                                setState(() => _attachments.remove(attachment));
                                _markDirty();
                              },
                            ),
                          ],
                        ),
                    ],
                  ),
          ),
          TaskSectionCard(
            title: 'কাস্টম ফিল্ড',
            emoji: '✨',
            trailing: TextButton.icon(
              onPressed: _addCustomField,
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('যোগ', style: TextStyle(fontSize: 11)),
            ),
            child: _customFields.isEmpty
                ? const TaskEmptyHint(text: 'নিজের মতো যেকোনো তথ্য যোগ করো')
                : Column(
                    children: [
                      for (final entry in _customFields.entries)
                        Row(
                          children: [
                            Expanded(
                              child: TaskInfoRow(
                                label: entry.key,
                                value: entry.value,
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: c.textSecondary,
                              ),
                              onPressed: () {
                                setState(() => _customFields.remove(entry.key));
                                _markDirty();
                              },
                            ),
                          ],
                        ),
                    ],
                  ),
          ),
          TaskSectionCard(
            title: 'সম্পর্কিত কাজ',
            emoji: '🔗',
            trailing: TextButton.icon(
              onPressed: _pickRelatedTasks,
              icon: const Icon(Icons.add_link_rounded, size: 16),
              label: const Text('যোগ', style: TextStyle(fontSize: 11)),
            ),
            child: _related.isEmpty
                ? const TaskEmptyHint(text: 'কোনো সম্পর্কিত কাজ নেই')
                : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final id in _related)
                        if (TaskOperations.findById(id) case final other?)
                          TaskTagChip(
                            label: other.title,
                            color: c.glow,
                            onTap: () {
                              setState(() => _related.remove(id));
                              _markDirty();
                            },
                          ),
                    ],
                  ),
          ),
          if (_newSubtasks.isNotEmpty)
            TaskSectionCard(
              title: 'নতুন সাব-কাজ',
              emoji: '🧩',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TaskEmptyHint(
                    text: 'সেভ করলে এগুলো কাজের নিচে যোগ হবে',
                  ),
                  for (final text in _newSubtasks)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '• $text',
                            style: TextStyle(
                              fontSize: 12,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: c.textSecondary,
                          ),
                          onPressed: () =>
                              setState(() => _newSubtasks.remove(text)),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          if (_profile.legacyFields.isNotEmpty)
            TaskSectionCard(
              title: 'সংরক্ষিত পুরোনো তথ্য',
              emoji: '🗃️',
              child: Column(
                children: [
                  const TaskEmptyHint(
                    text: 'বিভাগ বদলালেও এই তথ্যগুলো মুছে যায়নি',
                  ),
                  for (final entry in _profile.legacyFields.entries)
                    TaskInfoRow(
                      label: entry.key,
                      value: '${entry.value}',
                      icon: Icons.archive_outlined,
                    ),
                ],
              ),
            ),
          _aiCard(c, task),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_rounded, size: 18),
            label: Text(_saving ? 'সেভ হচ্ছে…' : 'সেভ করো'),
            style: OutlinedButton.styleFrom(
              foregroundColor: c.primary,
              side: BorderSide(color: c.primary.withValues(alpha: 0.5)),
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('সেভ ও ফেরো'),
            style: FilledButton.styleFrom(
              backgroundColor: c.primary,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 10),
          _integrityNote(c),
        ],
      ),
    );
  }

  // ── UI helpers ──────────────────────────────────────────────────────────

  InputDecoration _inputDecoration(AppColors c, {String? hint}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 12, color: c.textSecondary),
      filled: true,
      fillColor: c.background.withValues(alpha: 0.35),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.textSecondary.withValues(alpha: 0.2)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.textSecondary.withValues(alpha: 0.2)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.primary),
      ),
    );
  }

  Widget _label(AppColors c, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.3,
        color: c.textSecondary,
      ),
    ),
  );

  Widget _coverEditor(AppColors c, Task task) {
    final previewTask = Task(
      id: task.id,
      title: _title.text.trim().isEmpty ? task.title : _title.text.trim(),
      category: _category,
      createdAt: task.createdAt,
    );
    final previewConfig = _previewCoverConfig();
    final styles = TaskCoverService.stylesFor(previewTask);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TaskCoverView(
          task: previewTask,
          config: previewConfig,
          height: 154,
          subtitle: 'কভার প্রিভিউ',
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(
              'কভার',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: c.textSecondary,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: _pickCoverImage,
              icon: const Icon(Icons.upload_rounded, size: 15),
              label: const Text('নিজের ছবি', style: TextStyle(fontSize: 11)),
            ),
            if (_coverMode == TaskCoverConfig.modeCustom)
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _coverMode = TaskCoverConfig.modeAuto;
                    _coverImagePath = null;
                  });
                  _markDirty();
                },
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 15,
                  color: c.expense,
                ),
                label: Text(
                  'ছবি সরাও',
                  style: TextStyle(fontSize: 11, color: c.expense),
                ),
              ),
          ],
        ),
        SizedBox(
          height: 62,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: styles.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              if (index == 0) {
                final selected = _coverMode == TaskCoverConfig.modeAuto;
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _coverMode = TaskCoverConfig.modeAuto;
                      _coverImagePath = null;
                    });
                    _markDirty();
                  },
                  child: Container(
                    width: 62,
                    decoration: BoxDecoration(
                      color: c.cardColor.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? c.primary : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 18,
                          color: c.primary,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'অটো',
                          style: TextStyle(fontSize: 9, color: c.textSecondary),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final style = styles[index - 1];
              final selected =
                  _coverMode == TaskCoverConfig.modeStyle &&
                  _coverStyleKey == style.key;
              return GestureDetector(
                onTap: () {
                  setState(() {
                    _coverMode = TaskCoverConfig.modeStyle;
                    _coverStyleKey = style.key;
                    _coverImagePath = null;
                  });
                  _markDirty();
                },
                child: Container(
                  width: 62,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(style.startColor), Color(style.endColor)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? Colors.white : Colors.transparent,
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    TaskCategoryCatalog.iconForKey(style.iconKey),
                    size: 20,
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  TaskCoverConfig _previewCoverConfig() {
    if (_coverMode == TaskCoverConfig.modeCustom && _coverImagePath != null) {
      return TaskCoverConfig(
        taskId: widget.taskId,
        mode: TaskCoverConfig.modeCustom,
        imagePath: _coverImagePath,
      );
    }
    return TaskCoverConfig(
      taskId: widget.taskId,
      mode: _coverMode,
      styleKey: _coverStyleKey,
    );
  }

  Widget _categoryPicker(AppColors c, TaskCategorySpec spec) {
    return GestureDetector(
      onTap: _pickCategory,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: c.background.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.textSecondary.withValues(alpha: 0.2)),
        ),
        child: Row(
          children: [
            Text(spec.emoji, style: const TextStyle(fontSize: 15)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                spec.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
            ),
            Icon(Icons.expand_more_rounded, size: 18, color: c.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _categoryField(AppColors c, TaskFieldSpec field) {
    final controller = _ctrlFor(field.key);
    final error = _errors[field.key];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                field.label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
              if (field.required)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Text('*', style: TextStyle(color: c.expense)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (field.type == TaskFieldType.choice && field.choices.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final choice in field.choices)
                  ChoiceChip(
                    label: Text(choice, style: const TextStyle(fontSize: 10.5)),
                    selected: controller.text == choice,
                    onSelected: (_) {
                      controller.text = choice;
                      _markDirty();
                      setState(() {});
                    },
                  ),
              ],
            )
          else
            TextField(
              controller: controller,
              minLines: field.type == TaskFieldType.multiline ? 2 : 1,
              maxLines: field.type == TaskFieldType.multiline ? 4 : 1,
              keyboardType:
                  field.type == TaskFieldType.number ||
                      field.type == TaskFieldType.duration
                  ? TextInputType.number
                  : TextInputType.text,
              inputFormatters:
                  field.type == TaskFieldType.number ||
                      field.type == TaskFieldType.duration
                  ? [FilteringTextInputFormatter.digitsOnly]
                  : null,
              onChanged: (value) {
                _errors.remove(field.key);
                _markDirty();
              },
              style: TextStyle(fontSize: 12.5, color: c.textPrimary),
              decoration: _inputDecoration(
                c,
                hint: field.hint,
              ).copyWith(errorText: error),
            ),
        ],
      ),
    );
  }

  Widget _duplicateWarning(AppColors c) {
    return Container(
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: c.mediumPriority.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.mediumPriority.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.copy_all_rounded, size: 15, color: c.mediumPriority),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              'মিলে যাওয়া কাজ পাওয়া গেছে: '
              '${_duplicates.take(3).map((e) => '“${e.title}”').join(', ')}',
              style: TextStyle(fontSize: 10.5, color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dateTile(
    AppColors c, {
    required IconData icon,
    required String label,
    required DateTime? value,
    required VoidCallback onPick,
    required VoidCallback onClear,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Icon(icon, size: 16, color: c.textSecondary),
          const SizedBox(width: 8),
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              taskDateLabel(value),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
          ),
          if (value != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onClear,
              icon: Icon(Icons.close_rounded, size: 15, color: c.textSecondary),
            ),
          TextButton(
            onPressed: onPick,
            child: const Text('বদলাও', style: TextStyle(fontSize: 10.5)),
          ),
        ],
      ),
    );
  }

  RescheduleSuggestion? _rescheduleSuggestion() {
    final task = _task;
    if (task == null) return null;
    if (task.deadline == null) return null;
    final suggestion = RescheduleService.suggest(task);
    if (task.deadline!.isAfter(DateTime.now())) return null;
    return suggestion;
  }

  Widget _suggestionBanner(AppColors c, RescheduleSuggestion suggestion) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      decoration: BoxDecoration(
        color: c.glow.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.glow.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.auto_fix_high_rounded, size: 15, color: c.glow),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              suggestion.reason,
              style: TextStyle(fontSize: 10.5, color: c.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () {
              setState(() => _deadline = suggestion.date);
              _markDirty();
            },
            child: Text(
              'প্রয়োগ',
              style: TextStyle(fontSize: 10.5, color: c.glow),
            ),
          ),
        ],
      ),
    );
  }

  Widget _aiCard(AppColors c, Task task) {
    return TaskSectionCard(
      title: 'AI সহকারী',
      emoji: '🤖',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'AI শুধু প্রস্তাব (draft) দেবে। কোনো কাজ নিজে থেকে বদলাবে না — '
            'তুমি অনুমতি দিলে তবেই ফর্মে বসবে, সেভও তুমি করবে।',
            style: TextStyle(fontSize: 10.5, color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _runAiDraft(task),
                icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                label: const Text(
                  'উন্নতির ড্রাফট',
                  style: TextStyle(fontSize: 11),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _runAiSummary(task),
                icon: const Icon(Icons.summarize_rounded, size: 16),
                label: const Text('সারসংক্ষেপ', style: TextStyle(fontSize: 11)),
              ),
              OutlinedButton.icon(
                onPressed: () => _runAiCover(task),
                icon: const Icon(Icons.palette_outlined, size: 16),
                label: const Text(
                  'কভার সাজেশন',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                AiSettings.onlineEnabled
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_off_outlined,
                size: 13,
                color: AiSettings.onlineEnabled
                    ? c.lowPriority
                    : c.textSecondary,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  AiSettings.onlineEnabled
                      ? 'Online AI চালু (${AiSettings.provider})'
                      : 'Online AI বন্ধ — More → AI ENGINE থেকে চালু করো',
                  style: TextStyle(fontSize: 9.5, color: c.textSecondary),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _integrityNote(AppColors c) {
    return Text(
      'আইডি, ইতিহাস, নোট, সংযুক্তি ও completion অপরিবর্তিত থাকে। '
      'বিভাগ বদলালে আগের বিভাগের তথ্য “সংরক্ষিত পুরোনো তথ্য”-তে থাকে।',
      style: TextStyle(
        fontSize: 9.5,
        height: 1.4,
        color: c.textSecondary.withValues(alpha: 0.8),
      ),
    );
  }

  // ── Meta mutations ──────────────────────────────────────────────────────

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  void _onTitleChanged() {
    final similar = TaskDuplicateService.findSimilar(
      _title.text,
      Hive.box<Task>('tasks').values,
      ignoreId: widget.taskId,
    );
    setState(() => _duplicates = similar);
    _markDirty();
  }

  void _addTag() {
    final tag = _tagInput.text.trim();
    if (tag.isEmpty) return;
    if (!_tags.contains(tag)) {
      setState(() => _tags.add(tag));
      _markDirty();
    }
    _tagInput.clear();
  }

  Future<void> _pickCategory() async {
    final c = AppTheme.of(context);
    final options = TaskCategoryCatalog.withCurrent(_category);
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: c.surfaceColor,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final spec in options)
              ListTile(
                leading: Text(spec.emoji, style: const TextStyle(fontSize: 17)),
                title: Text(spec.label),
                subtitle: spec.builtIn
                    ? (spec.fields.isEmpty
                          ? null
                          : Text(
                              spec.fields.map((f) => f.label).join(' • '),
                              style: TextStyle(
                                fontSize: 9.5,
                                color: c.textSecondary,
                              ),
                            ))
                    : Text(
                        'কাস্টম',
                        style: TextStyle(fontSize: 9.5, color: c.textSecondary),
                      ),
                trailing: TaskCategoryCatalog.resolve(_category).key == spec.key
                    ? Icon(Icons.check_rounded, color: c.primary)
                    : null,
                onTap: () => Navigator.pop(ctx, spec.key),
              ),
            ListTile(
              leading: Icon(Icons.add_rounded, color: c.primary),
              title: const Text('নতুন কাস্টম বিভাগ…'),
              onTap: () async {
                Navigator.pop(ctx);
                final name = await _promptText(
                  'নতুন বিভাগের নাম',
                  hint: 'যেমন: গবেষণা',
                );
                if (name == null || name.trim().isEmpty) return;
                _applyCategory(name.trim());
              },
            ),
          ],
        ),
      ),
    );
    if (picked != null) _applyCategory(picked);
  }

  void _applyCategory(String category) {
    setState(() {
      _category = category;
      _errors = {};
    });
    _markDirty();
  }

  Future<String?> _promptText(String title, {String hint = ''}) async {
    final c = AppTheme.of(context);
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          title,
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('বাতিল', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('ঠিক আছে'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _addCustomField() async {
    final key = await _promptText(
      'কাস্টম ফিল্ডের নাম',
      hint: 'যেমন: Reference',
    );
    if (key == null || key.trim().isEmpty) return;
    if (!mounted) return;
    final value = await _promptText('${key.trim()} এর মান');
    if (value == null) return;
    setState(() => _customFields[key.trim()] = value.trim());
    _markDirty();
  }

  Future<void> _pickRelatedTasks() async {
    final c = AppTheme.of(context);
    final all =
        Hive.box<Task>('tasks').values
            .where((t) => t.id != widget.taskId)
            .toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
    final chosen = <String>{..._related};
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surfaceColor,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.62,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      Text(
                        'সম্পর্কিত কাজ বাছাই',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('ঠিক আছে'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: all.isEmpty
                      ? Center(
                          child: Text(
                            'আর কোনো কাজ নেই',
                            style: TextStyle(color: c.textSecondary),
                          ),
                        )
                      : ListView(
                          children: [
                            for (final task in all)
                              CheckboxListTile(
                                dense: true,
                                value: chosen.contains(task.id),
                                title: Text(
                                  task.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: c.textPrimary,
                                  ),
                                ),
                                onChanged: (value) {
                                  setSheet(() {
                                    if (value == true) {
                                      chosen.add(task.id);
                                    } else {
                                      chosen.remove(task.id);
                                    }
                                  });
                                },
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    setState(() => _related = chosen.toList());
    _markDirty();
  }

  Future<void> _pickCoverImage() async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final path = await TaskCoverStore.importCover(file);
      if (path == null || !mounted) return;
      setState(() {
        _coverMode = TaskCoverConfig.modeCustom;
        _coverImagePath = path;
      });
      _markDirty();
    } catch (_) {
      if (mounted) _snack('ছবি নেওয়া যায়নি');
    }
  }

  Future<void> _pickAttachment() async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final path = await TaskCoverStore.importAttachment(file);
      if (path == null || !mounted) return;
      final name = file.name.isEmpty ? 'ছবি' : file.name;
      setState(() {
        _attachments.add(TaskAttachment(name: name, path: path, kind: 'image'));
      });
      _markDirty();
    } catch (_) {
      if (mounted) _snack('সংযুক্তি নেওয়া যায়নি');
    }
  }

  Future<DateTime?> _pickDateTime(DateTime? current) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 10),
    );
    if (date == null) return null;
    if (!mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current ?? now),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  // ── AI (draft-only, explicit consent) ───────────────────────────────────

  Future<bool> _aiConsent() async {
    if (!AiSettings.onlineEnabled) {
      _snack('Online AI বন্ধ — More → AI ENGINE থেকে চালু করো');
      return false;
    }
    final c = AppTheme.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'AI-তে পাঠাবে?',
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: Text(
          'এই কাজের শিরোনাম, বর্ণনা, নোট ও ট্যাগ ${AiSettings.provider} '
          'সার্ভারে পাঠানো হবে। শুধু তুমি “পাঠাও” চাপলে এটা হবে। '
          'ফলাফল শুধু প্রস্তাব — সেভ করার আগে তুমি যাচাই করবে।',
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
    return ok == true;
  }

  Future<void> _runAiDraft(Task task) async {
    if (!await _aiConsent()) return;
    if (!mounted) return;
    _snack('AI ড্রাফট তৈরি হচ্ছে…');
    final draft = await TaskAiAssistant.suggestForTask(task, _profile);
    if (!mounted) return;
    if (draft == null) {
      _snack('AI এখন উত্তর দিতে পারছে না — offline মোডে আছ?');
      return;
    }
    await _showDraft(draft);
  }

  Future<void> _runAiSummary(Task task) async {
    if (!await _aiConsent()) return;
    if (!mounted) return;
    _snack('সারসংক্ষেপ তৈরি হচ্ছে…');
    final summary = await TaskAiAssistant.summarize(task, _profile);
    if (!mounted) return;
    if (summary == null) {
      _snack('সারসংক্ষেপ পাওয়া যায়নি');
      return;
    }
    final c = AppTheme.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'সারসংক্ষেপ',
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: Text(
          summary,
          style: TextStyle(fontSize: 12.5, height: 1.5, color: c.textPrimary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('বন্ধ'),
          ),
        ],
      ),
    );
  }

  Future<void> _runAiCover(Task task) async {
    if (!await _aiConsent()) return;
    if (!mounted) return;
    final styles = TaskCoverService.stylesFor(task);
    _snack('কভার সাজেশন আসছে…');
    final key = await TaskAiAssistant.suggestCoverStyle(
      task,
      styles.map((e) => e.key).toList(),
    );
    if (!mounted) return;
    if (key == null) {
      _snack('এই মুহূর্তে কভার সাজেশন পাওয়া যায়নি');
      return;
    }
    setState(() {
      _coverMode = TaskCoverConfig.modeStyle;
      _coverStyleKey = key;
      _coverImagePath = null;
    });
    _markDirty();
    _snack('সাজেশন প্রয়োগ হলো — সেভ করলে থাকবে');
  }

  Future<void> _showDraft(AiTaskDraft draft) async {
    final c = AppTheme.of(context);
    final rows = <(String, String)>[
      if (draft.title != null) ('শিরোনাম', draft.title!),
      if (draft.description != null) ('বর্ণনা', draft.description!),
      if (draft.category != null)
        ('বিভাগ', TaskCategoryCatalog.labelOf(draft.category)),
      if (draft.priority != null)
        ('অগ্রাধিকার', taskPriorityLabel(draft.priority!)),
      if (draft.deadline != null) ('ডেডলাইন', taskDateLabel(draft.deadline)),
      if (draft.estimatedMinutes != null)
        ('আনুমানিক সময়', taskDurationLabel(draft.estimatedMinutes!)),
      if (draft.tags.isNotEmpty) ('ট্যাগ', draft.tags.join(', ')),
      if (draft.subtasks.isNotEmpty) ('সাব-কাজ', draft.subtasks.join(' • ')),
    ];
    if (rows.isEmpty) {
      _snack('AI কোনো ব্যবহারযোগ্য প্রস্তাব দেয়নি');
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
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.$1,
                        style: TextStyle(fontSize: 9.5, color: c.textSecondary),
                      ),
                      Text(
                        row.$2,
                        style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                      ),
                    ],
                  ),
                ),
              Text(
                'এখনো কিছু সেভ হয়নি। “ফর্মে বসাও” চাপলে ফর্মে বসবে; '
                'তারপর নিজে যাচাই করে সেভ করো।',
                style: TextStyle(
                  fontSize: 10,
                  height: 1.4,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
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
      if (draft.estimatedMinutes != null) {
        _estimated.text = draft.estimatedMinutes.toString();
      }
      for (final tag in draft.tags) {
        if (!_tags.contains(tag)) _tags.add(tag);
      }
      for (final subtask in draft.subtasks) {
        if (!_newSubtasks.contains(subtask)) _newSubtasks.add(subtask);
      }
    });
    _markDirty();
    await _evaluateDraftMissingFields();
  }

  Future<void> _evaluateDraftMissingFields() async {
    final spec = TaskCategoryCatalog.resolve(_category);
    if (spec.fields.isEmpty) return;
    final errors = TaskCategoryService.validate(spec.key, {
      for (final field in spec.fields) field.key: _ctrlFor(field.key).text,
    });
    setState(() => _errors = errors);
    if (errors.isNotEmpty) {
      _snack('${errors.length}টি নির্দিষ্ট ফিল্ড পূরণ করতে হবে');
    }
  }

  // ── Save / delete / templates ───────────────────────────────────────────

  Future<void> _save() async {
    if (_saving) return;
    final task = _task;
    if (task == null) return;
    final title = _title.text.trim();
    if (title.isEmpty) {
      _snack('শিরোনাম দিতে হবে');
      return;
    }

    final spec = TaskCategoryCatalog.resolve(_category);
    final targetKeys = spec.fields.map((f) => f.key).toSet();
    final typed = <String, String>{};
    for (final entry in _fieldControllers.entries) {
      final value = entry.value.text.trim();
      if (value.isNotEmpty) typed[entry.key] = value;
    }
    final errors = TaskCategoryService.validate(spec.key, typed);
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      _snack('${errors.length}টি নির্দিষ্ট ফিল্ড পূরণ করতে হবে');
      return;
    }

    final moved = <String, dynamic>{
      for (final entry in typed.entries)
        if (!targetKeys.contains(entry.key)) entry.key: entry.value,
    };
    final legacy = <String, dynamic>{...(_profile.legacyFields), ...moved};

    setState(() => _saving = true);
    try {
      final beforeTask = TaskSnapshot.toMap(task);
      final beforeProfile = _originalProfile?.toMap() ?? _profile.toMap();
      final previousCoverPath = _cover.imagePath;

      task.title = title;
      task.description = _description.text.trim().isEmpty
          ? null
          : _description.text.trim();
      task.category = _category;
      task.priority = _priority;
      task.deadline = _deadline;
      final estimated = int.tryParse(_estimated.text.trim()) ?? 0;
      task.estimatedMinutes = estimated.clamp(0, 24 * 60);
      task.addHistory('সম্পাদনা', 'Task Edit Center থেকে তথ্য আপডেট');
      await task.save();

      final profile = TaskProfileRepository.get(task.id);
      profile
        ..startAt = _startAt
        ..reminderAt = _reminderAt
        ..tags = [..._tags]
        ..notes = _notes.text.trim().isEmpty ? null : _notes.text.trim()
        ..attachments = [..._attachments]
        ..fields = typed
        ..fieldsCategory = spec.key
        ..legacyFields = legacy
        ..customFields = {..._customFields}
        ..relatedTaskIds = [..._related];
      await TaskProfileRepository.put(profile);

      final cover = TaskCoverConfig(
        taskId: task.id,
        mode: _coverMode,
        imagePath: _coverMode == TaskCoverConfig.modeCustom
            ? _coverImagePath
            : null,
        styleKey: _coverMode == TaskCoverConfig.modeStyle
            ? _coverStyleKey
            : null,
      );
      await TaskCoverRepository.put(cover);

      if (previousCoverPath != null && previousCoverPath != cover.imagePath) {
        await TaskCoverStore.deleteIfOrphan(previousCoverPath);
      }

      await TaskVersionRepository.record(task.id, {
        'task': beforeTask,
        'profile': beforeProfile,
      });

      if (_newSubtasks.isNotEmpty) {
        final box = Hive.box<Task>('tasks');
        var order = TaskOperations.childrenOf(task.id).length;
        for (final text in _newSubtasks) {
          final child = Task(
            id: _uuid.v4(),
            title: text,
            createdAt: DateTime.now(),
            parentId: task.id,
            order: order++,
            category: task.category,
          )..addHistory('তৈরি', 'AI প্রস্তাব থেকে সাব-কাজ');
          await box.add(child);
        }
      }

      if (!mounted) return;
      _snack('✅ সেভ হয়েছে');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        _snack('সেভ হয়নি: $error');
      }
    }
  }

  Future<void> _softDelete() async {
    final task = _task;
    if (task == null) return;
    final c = AppTheme.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'রিসাইকেল বিনে ফেলবে?',
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: Text(
          'এই কাজ ও এর সাব-কাজ রিসাইকেল বিনে যাবে। পরে Edit Center → '
          'Recycle Bin থেকে ফিরিয়ে আনা যাবে।',
          style: TextStyle(fontSize: 12, height: 1.45, color: c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('না', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: c.expense),
            child: const Text('রিসাইকেল বিনে ফেলো'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await TaskTrashRepository.softDelete(_subtree(task));
    if (!mounted) return;
    _snack('🗑️ রিসাইকেল বিনে সরানো হয়েছে');
    Navigator.of(context).pop(true);
  }

  List<Task> _subtree(Task root) {
    final out = <Task>[root];
    final queue = <String>[root.id];
    while (queue.isNotEmpty) {
      final parent = queue.removeAt(0);
      final children = Hive.box<Task>('tasks').values
          .where((t) => t.parentId == parent)
          .toList();
      for (final child in children) {
        out.add(child);
        queue.add(child.id);
      }
    }
    return out;
  }

  Future<void> _saveAsTemplate() async {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final spec = TaskCategoryCatalog.resolve(_category);
    final fields = <String, dynamic>{};
    for (final entry in _fieldControllers.entries) {
      final value = entry.value.text.trim();
      if (value.isNotEmpty) fields[entry.key] = value;
    }
    await TaskTemplateRepository.save(
      TaskTemplate(
        id: _uuid.v4(),
        name: title,
        title: title,
        description: _description.text.trim(),
        category: _category,
        priority: _priority,
        estimatedMinutes: int.tryParse(_estimated.text.trim()) ?? 0,
        tags: [..._tags],
        fields: fields,
        customFields: {..._customFields},
        createdAt: DateTime.now(),
      ),
    );
    if (!mounted) return;
    _snack('📋 টেমপ্লেট সেভ হয়েছে (${spec.label})');
  }

  Future<void> _confirmDiscard() async {
    if (!_dirty) {
      Navigator.of(context).maybePop();
      return;
    }
    final c = AppTheme.of(context);
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'পরিবর্তন বাতিল?',
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: Text(
          'সেভ না করা পরিবর্তনগুলো হারিয়ে যাবে।',
          style: TextStyle(fontSize: 12, color: c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('থাক', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: c.expense),
            child: const Text('বাতিল করো'),
          ),
        ],
      ),
    );
    if (result == true && mounted) Navigator.of(context).maybePop();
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

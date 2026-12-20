import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../models/task_category.dart';
import '../repositories/task_cover_repository.dart';
import '../repositories/task_filter_repository.dart';
import '../repositories/task_profile_repository.dart';
import '../repositories/task_trash_repository.dart';
import '../services/task_operations.dart';
import '../widgets/task_cover_view.dart';
import '../widgets/task_ui.dart';
import 'task_backup_sheet.dart';
import 'task_edit_screen.dart';
import 'task_quick_capture_sheet.dart';
import 'task_recycle_bin_screen.dart';

/// The single place where task metadata is edited.
///
/// Details cards/screens never expose an edit form; both the ordinary task list
/// and the details screen route here for every metadata change.
class TaskEditCenterScreen extends StatefulWidget {
  /// কাজ পর্দার "আরও" view হিসেবে বসলে নিজের AppBar/back থাকে না।
  final bool embedded;

  const TaskEditCenterScreen({super.key, this.embedded = false});

  @override
  State<TaskEditCenterScreen> createState() => _TaskEditCenterScreenState();
}

enum _TaskSort { modified, deadline, priority, title }

class _TaskEditCenterScreenState extends State<TaskEditCenterScreen> {
  final _search = TextEditingController();
  String? _category;
  String _status = 'all'; // all | pending | done
  int _priority = -1;
  bool _archivedOnly = false;
  _TaskSort _sort = _TaskSort.modified;
  final Set<String> _selected = <String>{};
  bool _selecting = false;

  late final Listenable _refresh = Listenable.merge([
    Hive.box<Task>('tasks').listenable(),
    TaskProfileRepository.listenable,
    TaskCoverRepository.listenable,
    TaskFilterRepository.listenable,
  ]);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: widget.embedded ? Colors.transparent : c.background,
      appBar: widget.embedded
          ? null
          : AppBar(
              backgroundColor: Colors.transparent,
              leading: IconButton(
                icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              title: const Text('Task Edit Center'),
              actions: [
                IconButton(
                  tooltip: 'রিসাইকেল বিন',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const TaskRecycleBinScreen(),
                    ),
                  ),
                  icon: Icon(
                    Icons.restore_from_trash_rounded,
                    color: c.textSecondary,
                  ),
                ),
                IconButton(
                  tooltip: 'ব্যাকআপ',
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const TaskBackupSheet(),
                  ),
                  icon: Icon(Icons.backup_rounded, color: c.textSecondary),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'task-quick-capture',
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => const TaskQuickCaptureSheet(),
        ),
        backgroundColor: c.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.bolt_rounded),
        label: const Text('দ্রুত ক্যাপচার'),
      ),
      body: Column(
        children: [
          if (widget.embedded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Edit Center',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'রিসাইকেল বিন',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const TaskRecycleBinScreen(),
                      ),
                    ),
                    icon: Icon(
                      Icons.restore_from_trash_rounded,
                      color: c.textSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'ব্যাকআপ',
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (_) => const TaskBackupSheet(),
                    ),
                    icon: Icon(Icons.backup_rounded, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          Expanded(
            child: AnimatedBuilder(
              animation: _refresh,
              builder: (context, _) {
                final tasks = Hive.box<Task>('tasks').values.toList();
                final filtered = _filter(tasks);
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: _searchField(c),
                    ),
                    _filterBar(c),
                    if (_selecting) _selectionBar(c, filtered),
                    Expanded(
                      child: filtered.isEmpty
                          ? _empty(c)
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                              physics: const BouncingScrollPhysics(),
                              itemCount: filtered.length,
                              itemBuilder: (context, index) =>
                                  _row(c, filtered[index]),
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchField(AppColors c) {
    return TextField(
      controller: _search,
      onChanged: (_) => setState(() {}),
      style: TextStyle(fontSize: 13, color: c.textPrimary),
      decoration: InputDecoration(
        hintText: 'নাম, বর্ণনা, ট্যাগ বা নোট খোঁজো',
        hintStyle: TextStyle(fontSize: 12, color: c.textSecondary),
        prefixIcon: Icon(
          Icons.search_rounded,
          size: 20,
          color: c.textSecondary,
        ),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: c.textSecondary,
                ),
                onPressed: () {
                  _search.clear();
                  setState(() {});
                },
              ),
        filled: true,
        fillColor: c.cardColor.withValues(alpha: 0.6),
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _filterBar(AppColors c) {
    final saved = TaskFilterRepository.all();
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        children: [
          _dropdownChip(
            c,
            icon: Icons.category_rounded,
            label: _category == null
                ? 'সব বিভাগ'
                : TaskCategoryCatalog.labelOf(_category),
            onTap: _pickCategory,
          ),
          _chip(
            c,
            label: 'বাকি',
            selected: _status == 'pending',
            onTap: () => setState(
              () => _status = _status == 'pending' ? 'all' : 'pending',
            ),
          ),
          _chip(
            c,
            label: 'সম্পন্ন',
            selected: _status == 'done',
            onTap: () =>
                setState(() => _status = _status == 'done' ? 'all' : 'done'),
          ),
          _dropdownChip(
            c,
            icon: Icons.local_fire_department_rounded,
            label: _priority < 0
                ? 'সব অগ্রাধিকার'
                : taskPriorityLabel(_priority),
            onTap: _pickPriority,
          ),
          _dropdownChip(
            c,
            icon: Icons.sort_rounded,
            label: switch (_sort) {
              _TaskSort.modified => 'সাম্প্রতিক',
              _TaskSort.deadline => 'ডেডলাইন',
              _TaskSort.priority => 'অগ্রাধিকার',
              _TaskSort.title => 'নাম',
            },
            onTap: _pickSort,
          ),
          _chip(
            c,
            label: '🗄️ আর্কাইভ',
            selected: _archivedOnly,
            onTap: () => setState(() {
              _archivedOnly = !_archivedOnly;
              _selected.clear();
              _selecting = false;
            }),
          ),
          _chip(
            c,
            label: '⭐ সেভড ফিল্টার',
            selected: false,
            onTap: () => _openSavedFilters(saved),
          ),
          if (_selecting)
            _chip(
              c,
              label: 'বাতিল',
              selected: false,
              onTap: () => setState(() {
                _selecting = false;
                _selected.clear();
              }),
            ),
        ],
      ),
    );
  }

  Widget _chip(
    AppColors c, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? c.primary.withValues(alpha: 0.18)
                : c.cardColor.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? c.primary
                  : c.textSecondary.withValues(alpha: 0.14),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.primary : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _dropdownChip(
    AppColors c, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: c.cardColor.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.textSecondary.withValues(alpha: 0.14)),
          ),
          child: Row(
            children: [
              Icon(icon, size: 14, color: c.textSecondary),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(fontSize: 11, color: c.textSecondary),
              ),
              const SizedBox(width: 3),
              Icon(Icons.expand_more_rounded, size: 14, color: c.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _selectionBar(AppColors c, List<Task> visible) {
    final selectedTasks = visible
        .where((t) => _selected.contains(t.id))
        .toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      color: c.primary.withValues(alpha: 0.08),
      child: Row(
        children: [
          Text(
            '${_selected.length} নির্বাচিত',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: c.primary,
            ),
          ),
          const Spacer(),
          PopupMenuButton<String>(
            tooltip: 'বাল্ক অ্যাকশন',
            icon: Icon(Icons.bolt_rounded, color: c.primary, size: 20),
            onSelected: (value) => _bulkAction(value, selectedTasks),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'archive', child: Text('আর্কাইভ করো')),
              PopupMenuItem(
                value: 'unarchive',
                child: Text('আর্কাইভ থেকে ফেরাও'),
              ),
              PopupMenuItem(value: 'complete', child: Text('শেষ করো')),
              PopupMenuItem(
                value: 'priority2',
                child: Text('অগ্রাধিকার: জরুরি'),
              ),
              PopupMenuItem(
                value: 'priority1',
                child: Text('অগ্রাধিকার: মাঝারি'),
              ),
              PopupMenuItem(value: 'priority0', child: Text('অগ্রাধিকার: কম')),
              PopupMenuItem(value: 'trash', child: Text('রিসাইকেল বিনে ফেলো')),
            ],
          ),
          IconButton(
            tooltip: 'নির্বাচন বাতিল',
            onPressed: () => setState(() {
              _selecting = false;
              _selected.clear();
            }),
            icon: Icon(Icons.close_rounded, size: 20, color: c.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _row(AppColors c, Task task) {
    final profile = TaskProfileRepository.get(task.id);
    final cover = TaskCoverRepository.get(task.id);
    final category = TaskCategoryCatalog.resolve(task.category);
    final selected = _selected.contains(task.id);
    final modified = profile.updatedAt.isAfter(task.createdAt)
        ? profile.updatedAt
        : task.createdAt;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: c.cardColor.withValues(alpha: selected ? 0.85 : 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected ? c.primary : c.textSecondary.withValues(alpha: 0.12),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          if (_selecting) {
            setState(() {
              if (!_selected.remove(task.id)) _selected.add(task.id);
            });
          } else {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TaskEditScreen(taskId: task.id),
              ),
            );
          }
        },
        onLongPress: () => setState(() {
          _selecting = true;
          _selected.add(task.id);
        }),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
          child: Row(
            children: [
              SizedBox(
                width: 52,
                child: TaskCoverView(
                  task: task,
                  config: cover,
                  height: 52,
                  showTitle: false,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: task.isCompleted
                            ? c.textSecondary
                            : c.textPrimary,
                        decoration: task.isCompleted
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 5,
                      runSpacing: 3,
                      children: [
                        TaskTagChip(
                          label: '${category.emoji} ${category.label}',
                          color: c.secondary,
                        ),
                        if (task.archived)
                          TaskTagChip(
                            label: 'আর্কাইভড',
                            color: c.textSecondary,
                          ),
                        if (task.isCompleted)
                          TaskTagChip(label: 'সম্পন্ন', color: c.lowPriority),
                        if (profile.tags.take(2).isNotEmpty)
                          for (final tag in profile.tags.take(2))
                            TaskTagChip(label: '#$tag', color: c.primary),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${taskPriorityLabel(task.priority)} • '
                      'সংশোধিত ${DateFormat('d MMM, h:mm a').format(modified)}',
                      style: TextStyle(fontSize: 10, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              if (task.deadline != null)
                Icon(
                  task.deadline!.isBefore(DateTime.now()) && !task.isCompleted
                      ? Icons.warning_amber_rounded
                      : Icons.event_rounded,
                  size: 17,
                  color:
                      task.deadline!.isBefore(DateTime.now()) &&
                          !task.isCompleted
                      ? c.expense
                      : c.textSecondary,
                ),
              const SizedBox(width: 4),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.chevron_right_rounded,
                color: selected ? c.primary : c.textSecondary,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(AppColors c) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            _archivedOnly ? Icons.inventory_2_outlined : Icons.task_alt_rounded,
            size: 54,
            color: c.textSecondary.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 10),
          Text(
            _archivedOnly ? 'আর্কাইভে কিছু নেই' : 'কোনো কাজ মেলেনি',
            style: TextStyle(fontSize: 14, color: c.textSecondary),
          ),
        ],
      ),
    );
  }

  List<Task> _filter(List<Task> tasks) {
    final query = _search.text.trim().toLowerCase();
    final result = <Task>[];
    for (final task in tasks) {
      if (_archivedOnly ? !task.archived : task.archived) continue;
      if (_status == 'pending' && task.isCompleted) continue;
      if (_status == 'done' && !task.isCompleted) continue;
      if (_priority >= 0 && task.priority != _priority) continue;
      if (_category != null) {
        final current = TaskCategoryCatalog.resolve(task.category).key;
        if (current.toLowerCase() != _category!.toLowerCase()) continue;
      }
      if (query.isNotEmpty) {
        final profile = TaskProfileRepository.get(task.id);
        final haystack = [
          task.title,
          task.description ?? '',
          task.category ?? '',
          profile.tags.join(' '),
          profile.notes ?? '',
          profile.fields.values.join(' '),
          profile.customFields.values.join(' '),
        ].join(' ').toLowerCase();
        if (!haystack.contains(query)) continue;
      }
      result.add(task);
    }
    result.sort((a, b) {
      switch (_sort) {
        case _TaskSort.deadline:
          final ad = a.deadline;
          final bd = b.deadline;
          if (ad == null && bd == null) return 0;
          if (ad == null) return 1;
          if (bd == null) return -1;
          return ad.compareTo(bd);
        case _TaskSort.priority:
          final byPriority = b.priority.compareTo(a.priority);
          return byPriority != 0
              ? byPriority
              : a.createdAt.compareTo(b.createdAt);
        case _TaskSort.title:
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case _TaskSort.modified:
          final ap = TaskProfileRepository.get(a.id).updatedAt;
          final bp = TaskProfileRepository.get(b.id).updatedAt;
          final aTime = ap.isAfter(a.createdAt) ? ap : a.createdAt;
          final bTime = bp.isAfter(b.createdAt) ? bp : b.createdAt;
          return bTime.compareTo(aTime);
      }
    });
    return result;
  }

  Future<void> _pickCategory() async {
    final c = AppTheme.of(context);
    final picked = await showModalBottomSheet<String?>(
      context: context,
      backgroundColor: c.surfaceColor,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('সব বিভাগ'),
              trailing: _category == null
                  ? Icon(Icons.check_rounded, color: c.primary)
                  : null,
              onTap: () => Navigator.pop(ctx, ''),
            ),
            for (final spec in TaskCategoryCatalog.all)
              ListTile(
                leading: Text(spec.emoji, style: const TextStyle(fontSize: 16)),
                title: Text(spec.label),
                trailing: _category?.toLowerCase() == spec.key.toLowerCase()
                    ? Icon(Icons.check_rounded, color: c.primary)
                    : null,
                onTap: () => Navigator.pop(ctx, spec.key),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    setState(() => _category = picked.isEmpty ? null : picked);
  }

  Future<void> _pickPriority() async {
    final c = AppTheme.of(context);
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: c.surfaceColor,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in [-1, 0, 1, 2])
              ListTile(
                title: Text(
                  value < 0 ? 'সব অগ্রাধিকার' : taskPriorityLabel(value),
                ),
                trailing: _priority == value
                    ? Icon(Icons.check_rounded, color: c.primary)
                    : null,
                onTap: () => Navigator.pop(ctx, value),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    setState(() => _priority = picked);
  }

  Future<void> _pickSort() async {
    final c = AppTheme.of(context);
    final picked = await showModalBottomSheet<_TaskSort>(
      context: context,
      backgroundColor: c.surfaceColor,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in _TaskSort.values)
              ListTile(
                title: Text(switch (value) {
                  _TaskSort.modified => 'সাম্প্রতিক পরিবর্তিত',
                  _TaskSort.deadline => 'ডেডলাইন অনুযায়ী',
                  _TaskSort.priority => 'অগ্রাধিকার অনুযায়ী',
                  _TaskSort.title => 'নাম অনুযায়ী',
                }),
                trailing: _sort == value
                    ? Icon(Icons.check_rounded, color: c.primary)
                    : null,
                onTap: () => Navigator.pop(ctx, value),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    setState(() => _sort = picked);
  }

  Future<void> _bulkAction(String action, List<Task> selectedTasks) async {
    if (selectedTasks.isEmpty) return;
    if (action == 'trash') {
      final ok = await _confirm(
        'রিসাইকেল বিনে ফেলবে?',
        '${selectedTasks.length}টি কাজ (সাব-কাজসহ) সরানো হবে। পরে ফিরিয়ে আনা যাবে।',
      );
      if (!ok) return;
      for (final task in selectedTasks) {
        final subtree = _subtree(task);
        await TaskTrashRepository.softDelete(subtree);
      }
    } else {
      for (final task in selectedTasks) {
        switch (action) {
          case 'archive':
            await TaskOperations.archive(task, true);
            break;
          case 'unarchive':
            await TaskOperations.archive(task, false);
            break;
          case 'complete':
            await TaskOperations.setCompleted(task, true);
            break;
          case 'priority0':
            await TaskOperations.updateMetadata(task, {'priority': 0});
            break;
          case 'priority1':
            await TaskOperations.updateMetadata(task, {'priority': 1});
            break;
          case 'priority2':
            await TaskOperations.updateMetadata(task, {'priority': 2});
            break;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    _snack('বাল্ক অ্যাকশন সম্পন্ন');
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

  Future<bool> _confirm(String title, String body) async {
    final c = AppTheme.of(context);
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          title,
          style: TextStyle(fontSize: 16, color: c.textPrimary),
        ),
        content: Text(
          body,
          style: TextStyle(fontSize: 13, color: c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('না', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: c.expense),
            child: const Text('হ্যাঁ'),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _openSavedFilters(List<SavedTaskFilter> saved) async {
    final c = AppTheme.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surfaceColor,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.bookmark_add_rounded, color: c.primary),
              title: const Text('বর্তমান ফিল্টার সেভ করো'),
              onTap: () async {
                Navigator.pop(ctx);
                await _saveCurrentFilter();
              },
            ),
            if (saved.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'এখনো সেভ করা ফিল্টার নেই',
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
              ),
            for (final filter in saved)
              ListTile(
                leading: Icon(Icons.bookmark_rounded, color: c.secondary),
                title: Text(filter.name),
                subtitle: Text(
                  [
                    if (filter.query.isNotEmpty) '“${filter.query}”',
                    if (filter.category != null)
                      TaskCategoryCatalog.labelOf(filter.category),
                    if (filter.archivedOnly) 'আর্কাইভ',
                  ].join(' • '),
                  style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                ),
                trailing: IconButton(
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: c.expense,
                  ),
                  onPressed: () async {
                    await TaskFilterRepository.delete(filter.id);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
                onTap: () {
                  setState(() {
                    _search.text = filter.query;
                    _category = filter.category;
                    _status = filter.status;
                    _priority = filter.priority;
                    _sort = _TaskSort.values.firstWhere(
                      (e) => e.name == filter.sort,
                      orElse: () => _TaskSort.modified,
                    );
                    _archivedOnly = filter.archivedOnly;
                  });
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveCurrentFilter() async {
    final c = AppTheme.of(context);
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'ফিল্টারের নাম',
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'যেমন: জরুরি পড়াশোনা'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('বাতিল', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('সেভ'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await TaskFilterRepository.save(
      SavedTaskFilter(
        id: const Uuid().v4(),
        name: name,
        query: _search.text.trim(),
        category: _category,
        status: _status,
        priority: _priority,
        sort: _sort.name,
        archivedOnly: _archivedOnly,
      ),
    );
    if (mounted) setState(() {});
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

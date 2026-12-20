import 'package:flutter/material.dart';

import '../../../../theme/app_theme.dart';
import '../models/taskflow_models.dart';
import '../services/taskflow_board_service.dart';

/// Shared search + filter controls for the Calendar and Kanban views.
/// Pure presentation: it only reports a new [TaskflowFilter], it never
/// touches a Task record.
class TaskflowFilterBar extends StatelessWidget {
  final TaskflowFilter filter;
  final ValueChanged<TaskflowFilter> onChanged;
  final List<TaskList> lists;
  final List<Project> projects;
  final List<String> tags;

  const TaskflowFilterBar({
    super.key,
    required this.filter,
    required this.onChanged,
    required this.lists,
    required this.projects,
    required this.tags,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          onChanged: (value) => onChanged(filter.copyWith(query: value)),
          style: TextStyle(fontSize: 12.5, color: c.textPrimary),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'কাজ খোঁজো…',
            hintStyle: TextStyle(fontSize: 12, color: c.textSecondary),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 18,
              color: c.textSecondary,
            ),
            filled: true,
            fillColor: c.cardColor.withValues(alpha: 0.6),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: [
              _menu<String>(
                c,
                label: _listLabel(),
                items: [
                  const PopupMenuItem(value: '', child: Text('সব তালিকা')),
                  for (final list in lists)
                    PopupMenuItem(value: list.id, child: Text(list.name)),
                ],
                onSelected: (value) => onChanged(
                  value.isEmpty
                      ? filter.copyWith(clearList: true)
                      : filter.copyWith(listId: value),
                ),
              ),
              _menu<String>(
                c,
                label: _projectLabel(),
                items: [
                  const PopupMenuItem(value: '', child: Text('সব প্রজেক্ট')),
                  for (final project in projects)
                    PopupMenuItem(value: project.id, child: Text(project.name)),
                ],
                onSelected: (value) => onChanged(
                  value.isEmpty
                      ? filter.copyWith(clearProject: true)
                      : filter.copyWith(projectId: value),
                ),
              ),
              _menu<int>(
                c,
                label: filter.priority == null
                    ? 'অগ্রাধিকার'
                    : 'অগ্রাধিকার ${filter.priority}',
                items: const [
                  PopupMenuItem(value: -1, child: Text('সব অগ্রাধিকার')),
                  PopupMenuItem(value: 2, child: Text('বেশি')),
                  PopupMenuItem(value: 1, child: Text('মাঝারি')),
                  PopupMenuItem(value: 0, child: Text('কম')),
                ],
                onSelected: (value) => onChanged(
                  value < 0
                      ? filter.copyWith(clearPriority: true)
                      : filter.copyWith(priority: value),
                ),
              ),
              _menu<String>(
                c,
                label: filter.status == null
                    ? 'অবস্থা'
                    : TaskflowBoard.columnLabel(filter.status!),
                items: [
                  const PopupMenuItem(value: '', child: Text('সব অবস্থা')),
                  for (final column in TaskflowBoard.columns)
                    PopupMenuItem(
                      value: column,
                      child: Text(TaskflowBoard.columnLabel(column)),
                    ),
                ],
                onSelected: (value) => onChanged(
                  value.isEmpty
                      ? filter.copyWith(clearStatus: true)
                      : filter.copyWith(status: value),
                ),
              ),
              if (tags.isNotEmpty)
                _menu<String>(
                  c,
                  label: filter.tag == null ? 'ট্যাগ' : '#${filter.tag}',
                  items: [
                    const PopupMenuItem(value: '', child: Text('সব ট্যাগ')),
                    for (final tag in tags)
                      PopupMenuItem(value: tag, child: Text('#$tag')),
                  ],
                  onSelected: (value) => onChanged(
                    value.isEmpty
                        ? filter.copyWith(clearTag: true)
                        : filter.copyWith(tag: value),
                  ),
                ),
              _chip(
                c,
                label: 'ওভারডিউ',
                selected: filter.overdueOnly,
                onTap: () => onChanged(
                  filter.copyWith(overdueOnly: !filter.overdueOnly),
                ),
              ),
              _chip(
                c,
                label: 'শেষ হয়েছে',
                selected: filter.completedOnly,
                onTap: () => onChanged(
                  filter.copyWith(completedOnly: !filter.completedOnly),
                ),
              ),
              _chip(
                c,
                label: filter.from == null && filter.to == null
                    ? 'তারিখের পরিসর'
                    : 'তারিখ বাছা আছে',
                selected: filter.from != null || filter.to != null,
                onTap: () => _pickRange(context),
              ),
              if (filter.isActive)
                _chip(
                  c,
                  label: 'ফিল্টার মুছো',
                  selected: false,
                  icon: Icons.restart_alt_rounded,
                  onTap: () => onChanged(const TaskflowFilter()),
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _listLabel() {
    for (final list in lists) {
      if (list.id == filter.listId) return list.name;
    }
    return 'তালিকা';
  }

  String _projectLabel() {
    for (final project in projects) {
      if (project.id == filter.projectId) return project.name;
    }
    return 'প্রজেক্ট';
  }

  Future<void> _pickRange(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 3),
      initialDateRange: filter.from != null && filter.to != null
          ? DateTimeRange(start: filter.from!, end: filter.to!)
          : null,
    );
    if (picked != null) {
      onChanged(filter.copyWith(from: picked.start, to: picked.end));
    }
  }

  Widget _menu<T>(
    AppColors c, {
    required String label,
    required List<PopupMenuEntry<T>> items,
    required ValueChanged<T> onSelected,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: PopupMenuButton<T>(
        onSelected: onSelected,
        itemBuilder: (context) => items,
        child: _chipBody(c, label: label, selected: false, arrow: true),
      ),
    );
  }

  Widget _chip(
    AppColors c, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: _chipBody(c, label: label, selected: selected, icon: icon),
      ),
    );
  }

  Widget _chipBody(
    AppColors c, {
    required String label,
    required bool selected,
    bool arrow = false,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: selected
            ? c.primary.withValues(alpha: 0.18)
            : c.cardColor.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected
              ? c.primary.withValues(alpha: 0.7)
              : c.textSecondary.withValues(alpha: 0.14),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: c.textSecondary),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.primary : c.textSecondary,
            ),
          ),
          if (arrow)
            Icon(
              Icons.arrow_drop_down_rounded,
              size: 15,
              color: c.textSecondary,
            ),
        ],
      ),
    );
  }
}

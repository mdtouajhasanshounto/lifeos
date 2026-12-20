import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../models/task_profile.dart';

String taskPriorityLabel(int priority) => switch (priority) {
  2 => 'জরুরি',
  1 => 'মাঝারি',
  _ => 'কম',
};

Color taskPriorityColor(AppColors c, int priority) => switch (priority) {
  2 => c.highPriority,
  1 => c.mediumPriority,
  _ => c.lowPriority,
};

String taskDateLabel(DateTime? date) => date == null
    ? 'নির্ধারিত নয়'
    : DateFormat('d MMM yyyy, h:mm a').format(date);

String taskShortDate(DateTime? date) =>
    date == null ? '—' : DateFormat('d MMM yyyy').format(date);

String taskDurationLabel(int minutes) {
  if (minutes <= 0) return 'নির্ধারিত নয়';
  if (minutes < 60) return '$minutes মিনিট';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours ঘণ্টা' : '$hours ঘণ্টা $rest মিনিট';
}

class TaskSectionCard extends StatelessWidget {
  final String title;
  final String? emoji;
  final Widget child;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  const TaskSectionCard({
    super.key,
    required this.title,
    this.emoji,
    required this.child,
    this.trailing,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: padding ?? const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: c.cardColor.withValues(alpha: c.isLight ? 0.9 : 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.textSecondary.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (emoji != null) ...[
                Text(emoji!, style: const TextStyle(fontSize: 15)),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                    color: c.textPrimary,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class TaskInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;
  final Color? color;

  const TaskInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: color ?? c.textSecondary),
            const SizedBox(width: 8),
          ],
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TaskTagChip extends StatelessWidget {
  final String label;
  final Color? color;
  final VoidCallback? onTap;

  const TaskTagChip({super.key, required this.label, this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final tint = color ?? c.primary;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tint.withValues(alpha: 0.32)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: tint,
        ),
      ),
    );
    return onTap == null ? chip : GestureDetector(onTap: onTap, child: chip);
  }
}

class TaskEmptyHint extends StatelessWidget {
  final String text;
  final IconData icon;

  const TaskEmptyHint({
    super.key,
    required this.text,
    this.icon = Icons.inbox_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: c.textSecondary.withValues(alpha: 0.5)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small cover thumbnail used by the Edit Center list and related-task chips.
class TaskCoverThumb extends StatelessWidget {
  final Task task;
  final ImageProvider? image;
  final double size;

  const TaskCoverThumb({
    super.key,
    required this.task,
    this.image,
    this.size = 54,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: size,
        height: size,
        child: image == null
            ? const ColoredBox(color: Colors.transparent)
            : Image(image: image!, fit: BoxFit.cover),
      ),
    );
  }
}

String attachmentName(TaskAttachment attachment) {
  if (attachment.name.trim().isNotEmpty) return attachment.name;
  final parts = attachment.path.split(RegExp(r'[/\\]'));
  return parts.isEmpty ? 'সংযুক্তি' : parts.last;
}

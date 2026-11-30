import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../models/task.dart';
import '../../../../theme/app_theme.dart';
import '../models/task_category.dart';
import '../models/task_cover_config.dart';
import '../services/task_cover_service.dart';

/// Lightweight, deterministic cover. Uses gradients + a Material icon (no
/// network, no bitmap assets), and falls back to the generated art when a
/// user image is missing on disk.
class TaskCoverView extends StatelessWidget {
  final Task task;
  final TaskCoverConfig? config;
  final double height;
  final BorderRadius borderRadius;
  final bool showTitle;
  final String? subtitle;
  final Widget? trailing;

  const TaskCoverView({
    super.key,
    required this.task,
    required this.config,
    this.height = 168,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.showTitle = true,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final style = TaskCoverService.styleFor(task, config);
    final coverPath = config?.hasCustomImage == true ? config!.imagePath : null;
    final customFile = coverPath == null ? null : File(coverPath);

    final generated = _GeneratedCover(task: task, style: style);
    final background = customFile != null && customFile.existsSync()
        ? Image.file(
            customFile,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => generated,
          )
        : generated;

    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            background,
            if (customFile != null && customFile.existsSync())
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.55),
                    ],
                  ),
                ),
              ),
            if (showTitle)
              Positioned(
                left: 16,
                right: 16,
                bottom: 14,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            TaskCategoryCatalog.labelOf(task.category),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: Colors.white.withValues(alpha: 0.82),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            task.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              height: 1.2,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white.withValues(alpha: 0.75),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            if (showTitle)
              Positioned(
                top: 12,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Text(
                    '${TaskCategoryCatalog.emojiOf(task.category)} ${TaskCategoryCatalog.labelOf(task.category)}',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary.withValues(alpha: 0.9),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GeneratedCover extends StatelessWidget {
  final Task task;
  final TaskCoverStyle style;

  const _GeneratedCover({required this.task, required this.style});

  @override
  Widget build(BuildContext context) {
    final start = Color(style.startColor);
    final end = Color(style.endColor);
    final accent = Color(style.accentColor);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [start, end],
        ),
      ),
      child: CustomPaint(
        painter: _MotifPainter(accent: accent),
        child: Align(
          alignment: const Alignment(0.55, -0.15),
          child: Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.10),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.25),
                width: 1.2,
              ),
            ),
            child: Icon(
              TaskCategoryCatalog.iconForKey(style.iconKey),
              color: Colors.white.withValues(alpha: 0.92),
              size: 30,
            ),
          ),
        ),
      ),
    );
  }
}

/// A few soft circles + a diagonal sheen. Cheap enough for low-end devices and
/// fully deterministic.
class _MotifPainter extends CustomPainter {
  final Color accent;

  const _MotifPainter({required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.06);
    canvas.drawCircle(Offset(size.width * 0.12, size.height * 0.18), 54, paint);
    canvas.drawCircle(
      Offset(size.width * 0.92, size.height * 0.86),
      92,
      Paint()..color = accent.withValues(alpha: 0.16),
    );
    final path = Path()
      ..moveTo(size.width * 0.62, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height * 0.55)
      ..close();
    canvas.drawPath(
      path,
      Paint()..color = Colors.white.withValues(alpha: 0.04),
    );
  }

  @override
  bool shouldRepaint(_MotifPainter oldDelegate) => oldDelegate.accent != accent;
}

/// Formats the "last modified" line used by the Edit Center.
String taskModifiedLabel(Task task, DateTime profileUpdatedAt) {
  final stamp = profileUpdatedAt.isAfter(task.createdAt)
      ? profileUpdatedAt
      : task.createdAt;
  return DateFormat('d MMM, h:mm a').format(stamp);
}

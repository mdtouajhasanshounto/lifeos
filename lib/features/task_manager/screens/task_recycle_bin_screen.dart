import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../theme/app_theme.dart';
import '../repositories/task_trash_repository.dart';

/// Restore-only recycle bin. Permanent deletion is explicit and confirmed.
class TaskRecycleBinScreen extends StatelessWidget {
  /// কাজ পর্দার "আরও" view হিসেবে বসলে নিজের AppBar/back থাকে না;
  /// শিরোনাম ও "সব খালি" বোতাম slim header-এ থাকে।
  final bool embedded;

  const TaskRecycleBinScreen({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: embedded ? Colors.transparent : c.background,
      appBar: embedded
          ? null
          : AppBar(
              backgroundColor: Colors.transparent,
              leading: IconButton(
                icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              title: const Text('Recycle Bin'),
              actions: [
                IconButton(
                  tooltip: 'সব খালি করো',
                  onPressed: () => _clearAll(context),
                  icon: Icon(Icons.delete_forever_rounded, color: c.expense),
                ),
              ],
            ),
      body: Column(
        children: [
          if (embedded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'রিসাইকেল বিন',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'সব খালি করো',
                    onPressed: () => _clearAll(context),
                    icon: Icon(Icons.delete_forever_rounded, color: c.expense),
                  ),
                ],
              ),
            ),
          Expanded(
            child: AnimatedBuilder(
              animation: TaskTrashRepository.listenable,
              builder: (context, _) {
                final entries = TaskTrashRepository.entries();
                if (entries.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.recycling_rounded,
                          size: 54,
                          color: c.textSecondary.withValues(alpha: 0.3),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'রিসাইকেল বিন খালি',
                          style: TextStyle(
                            fontSize: 14,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  physics: const BouncingScrollPhysics(),
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                      decoration: BoxDecoration(
                        color: c.cardColor.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: c.textSecondary.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            size: 20,
                            color: c.textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: c.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${entry.count}টি কাজ • '
                                  '${DateFormat('d MMM, h:mm a').format(entry.deletedAt)}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _restore(context, entry),
                            child: const Text(
                              'ফিরাও',
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                          IconButton(
                            tooltip: 'চিরতরে মুছে ফেলো',
                            onPressed: () => _purge(context, entry),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 17,
                              color: c.expense,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _restore(BuildContext context, TaskTrashEntry entry) async {
    final count = await TaskTrashRepository.restore(entry.id);
    if (!context.mounted) return;
    _snack(
      context,
      count == 0 ? 'এই কাজ আগে থেকেই ফিরে এসেছে' : '♻️ $countটি কাজ ফিরে এসেছে',
    );
  }

  Future<void> _purge(BuildContext context, TaskTrashEntry entry) async {
    final c = AppTheme.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'চিরতরে মুছে ফেলবে?',
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: Text(
          '“${entry.title}” ও এর ${entry.count - 1}টি সাব-কাজ চিরতরে মুছে যাবে। '
          'এটা ফেরানো যাবে না।',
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
            child: const Text('চিরতরে মুছো'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await TaskTrashRepository.purge(entry.id);
    if (!context.mounted) return;
    _snack(context, 'চিরতরে মুছে ফেলা হয়েছে');
  }

  Future<void> _clearAll(BuildContext context) async {
    if (TaskTrashRepository.entries().isEmpty) return;
    final c = AppTheme.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'সব খালি করবে?',
          style: TextStyle(fontSize: 15, color: c.textPrimary),
        ),
        content: Text(
          'রিসাইকেল বিনের সব কাজ চিরতরে মুছে যাবে।',
          style: TextStyle(fontSize: 12, color: c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('না', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: c.expense),
            child: const Text('সব মুছো'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await TaskTrashRepository.clear();
    if (!context.mounted) return;
    _snack(context, 'রিসাইকেল বিন খালি করা হয়েছে');
  }

  void _snack(BuildContext context, String message) {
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

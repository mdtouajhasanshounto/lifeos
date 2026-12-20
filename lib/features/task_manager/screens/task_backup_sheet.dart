import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../theme/app_theme.dart';
import '../services/task_backup_service.dart';

/// Scoped backup/restore for tasks + Task Manager extension data.
///
/// Export writes a portable JSON file inside app storage (no network). Import
/// uses merge semantics: existing tasks are never deleted and duplicate task
/// ids are skipped.
class TaskBackupSheet extends StatefulWidget {
  const TaskBackupSheet({super.key});

  @override
  State<TaskBackupSheet> createState() => _TaskBackupSheetState();
}

class _TaskBackupSheetState extends State<TaskBackupSheet> {
  final _importController = TextEditingController();
  final _pathController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _importController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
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
                const Text('💾', style: TextStyle(fontSize: 18)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Task ব্যাকআপ',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.close_rounded, color: c.textSecondary),
                ),
              ],
            ),
            Text(
              'শুধু task_manager scope — কাজ, প্রোফাইল, কভার ও টেমপ্লেট। '
              'LifeOS-এর অন্য কোনো ডেটা এই ফাইলে যায় না।',
              style: TextStyle(fontSize: 10.5, color: c.textSecondary),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _exportFile,
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: const Text('ফাইলে এক্সপোর্ট'),
                    style: FilledButton.styleFrom(backgroundColor: c.primary),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _copyJson,
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('JSON কপি'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _status(c),
            const SizedBox(height: 14),
            Divider(color: c.textSecondary.withValues(alpha: 0.15)),
            const SizedBox(height: 8),
            Text(
              'ইমপোর্ট (merge — কিছু মুছবে না)',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _pathController,
              style: TextStyle(fontSize: 12, color: c.textPrimary),
              decoration: _decoration(c, 'ফাইল পাথ (exports/…json)'),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _importFromPath,
                icon: const Icon(Icons.folder_open_rounded, size: 17),
                label: const Text('পাথ থেকে পড়ো'),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _importController,
              minLines: 3,
              maxLines: 6,
              style: TextStyle(fontSize: 11, color: c.textPrimary),
              decoration: _decoration(c, 'অথবা JSON এখানে পেস্ট করো'),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _importPasted,
                icon: const Icon(Icons.upload_rounded, size: 17),
                label: const Text('ইমপোর্ট করো'),
                style: FilledButton.styleFrom(backgroundColor: c.secondary),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'একই task id থাকলে সেটি বাদ যাবে (duplicate record তৈরি হবে না)। '
              'প্রোফাইল/কভার আগে থেকে থাকলে overwrite করা হবে না।',
              style: TextStyle(
                fontSize: 9.5,
                height: 1.4,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _decoration(AppColors c, String hint) => InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(fontSize: 11.5, color: c.textSecondary),
    filled: true,
    fillColor: c.background.withValues(alpha: 0.35),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
  );

  String _statusText = '';
  bool _statusOk = true;

  Widget _status(AppColors c) {
    if (_statusText.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: (_statusOk ? c.lowPriority : c.expense).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        _statusText,
        style: TextStyle(
          fontSize: 10.5,
          color: _statusOk ? c.lowPriority : c.expense,
        ),
      ),
    );
  }

  Future<void> _exportFile() async {
    setState(() => _busy = true);
    final file = await TaskBackupService.exportToFile();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _statusOk = file != null;
      _statusText = file == null
          ? 'এক্সপোর্ট ব্যর্থ হয়েছে'
          : 'সেভ হয়েছে: ${file.path}';
    });
    if (file != null) {
      _pathController.text = file.path;
      await Clipboard.setData(ClipboardData(text: file.path));
    }
  }

  Future<void> _copyJson() async {
    setState(() => _busy = true);
    final json = TaskBackupService.exportJson();
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _statusOk = true;
      _statusText =
          'JSON কপি হয়েছে (${(json.length / 1024).toStringAsFixed(1)} KB)';
    });
  }

  Future<void> _importFromPath() async {
    final path = _pathController.text.trim();
    if (path.isEmpty) {
      _setStatus('ফাইল পাথ দাও', ok: false);
      return;
    }
    try {
      final raw = await File(path).readAsString();
      await _import(raw);
    } catch (_) {
      _setStatus('ফাইলটি পড়া যায়নি', ok: false);
    }
  }

  Future<void> _importPasted() async {
    final raw = _importController.text.trim();
    if (raw.isEmpty) {
      _setStatus('JSON পেস্ট করো', ok: false);
      return;
    }
    await _import(raw);
  }

  Future<void> _import(String raw) async {
    setState(() => _busy = true);
    final result = await TaskBackupService.importJson(raw);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _statusOk = result.ok;
      _statusText = result.summary;
    });
  }

  void _setStatus(String text, {required bool ok}) {
    setState(() {
      _statusText = text;
      _statusOk = ok;
    });
  }
}

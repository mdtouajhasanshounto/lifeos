import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../providers/collection_store.dart';
import '../repositories/collection_migrations.dart';
import '../services/card_export_service.dart';
import '../services/collection_backup_service.dart';
import '../utils/collection_palette.dart';

/// Backup / restore actions for Collection Studio.
///
/// Export is a portable JSON document (categories, items, non-built-in
/// templates and card designs). Images stay in app storage and are referenced
/// by path — a restore on the same install keeps covers, elsewhere the UI shows
/// the graceful "missing image" placeholder instead of failing.
Future<void> showCollectionBackupSheet(
  BuildContext context, {
  required CollectionStore store,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: CollectionPalette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => _BackupSheet(store: store),
  );
}

class _BackupSheet extends StatefulWidget {
  const _BackupSheet({required this.store});

  final CollectionStore store;

  @override
  State<_BackupSheet> createState() => _BackupSheetState();
}

class _BackupSheetState extends State<_BackupSheet> {
  final TextEditingController _importController = TextEditingController();
  bool _overwrite = false;
  bool _busy = false;
  String? _status;
  bool _statusIsError = false;

  @override
  void dispose() {
    _importController.dispose();
    super.dispose();
  }

  void _setStatus(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _status = message;
      _statusIsError = error;
    });
  }

  Future<void> _shareText() async {
    setState(() => _busy = true);
    final json = CollectionBackupService.exportAsJson(widget.store);
    final shared = await CardExportService.shareText(json);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!shared) {
      await Clipboard.setData(ClipboardData(text: json));
      _setStatus('শেয়ার শিট খোলা যায়নি — ব্যাকআপ কপি করা হয়েছে ক্লিপবোর্ডে।');
    } else {
      _setStatus('ব্যাকআপ JSON শেয়ার করা হয়েছে।');
    }
  }

  Future<void> _saveFile() async {
    setState(() => _busy = true);
    final file = await CollectionBackupService.exportToFile(widget.store);
    if (!mounted) return;
    setState(() => _busy = false);
    if (file == null) {
      _setStatus('ফাইল সংরক্ষণ ব্যর্থ হয়েছে।', error: true);
    } else {
      _setStatus('ব্যাকআপ সংরক্ষিত: ${file.path}');
    }
  }

  Future<void> _copy() async {
    final json = CollectionBackupService.exportAsJson(widget.store);
    await Clipboard.setData(ClipboardData(text: json));
    _setStatus('ব্যাকআপ JSON ক্লিপবোর্ডে কপি হয়েছে।');
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.trim().isEmpty) {
      _setStatus('ক্লিপবোর্ডে কোনো লেখা নেই।', error: true);
      return;
    }
    _importController.text = text;
    _setStatus('ক্লিপবোর্ড থেকে JSON বসানো হয়েছে — এখন "রিস্টোর" চাপুন।');
  }

  Future<void> _restore() async {
    final raw = _importController.text.trim();
    if (raw.isEmpty) {
      _setStatus('আগে ব্যাকআপ JSON পেস্ট করুন।', error: true);
      return;
    }
    setState(() => _busy = true);
    final result = await CollectionBackupService.importJson(
      raw,
      widget.store,
      overwrite: _overwrite,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result.ok) {
      _setStatus(result.error ?? 'রিস্টোর ব্যর্থ হয়েছে।', error: true);
      return;
    }
    _setStatus(
      'রিস্টোর সম্পন্ন: ${result.items}টি আইটেম, ${result.categories}টি '
      'ক্যাটাগরি, ${result.templates}টি টেমপ্লেট'
      '${result.skipped > 0 ? ' • ${result.skipped}টি বাদ (আগেই ছিল)' : ''}।',
    );
  }

  Future<void> _repair() async {
    setState(() => _busy = true);
    final repaired = await CollectionSchema.repair();
    await widget.store.refresh();
    if (!mounted) return;
    setState(() => _busy = false);
    _setStatus('লাইব্রেরি মেরামত সম্পন্ন — $repairedটি রেকর্ড যাচাই হয়েছে।');
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final stats = widget.store.stats;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 14, 16, 16 + bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      gradient: CollectionPalette.premiumGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.cloud_sync_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ব্যাকআপ ও রিস্টোর',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'শুধু Collection Studio ডেটা — অন্য ফিচার স্পর্শ করা হয় না',
                          style: TextStyle(fontSize: 10, color: Colors.white54),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white54),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: CollectionPalette.border),
                ),
                child: Text(
                  '${stats.totalItems}টি আইটেম • ${widget.store.allCategories.length}টি '
                  'ক্যাটাগরি • ${widget.store.allTemplates.length}টি টেমপ্লেট। '
                  'ছবি শুধু পাথ হিসেবে যায়, তাই ব্যাকআপ ফাইল হালকা থাকে।',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 10.5,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const _Label('এক্সপোর্ট'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _action(
                    icon: Icons.ios_share_rounded,
                    label: 'JSON শেয়ার',
                    onTap: _busy ? null : _shareText,
                  ),
                  _action(
                    icon: Icons.save_alt_rounded,
                    label: 'ফাইলে সংরক্ষণ',
                    onTap: _busy ? null : _saveFile,
                  ),
                  _action(
                    icon: Icons.copy_rounded,
                    label: 'কপি',
                    onTap: _busy ? null : _copy,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const _Label('রিস্টোর (মার্জ — পুরোনো ডেটা মোছে না)'),
              TextField(
                controller: _importController,
                minLines: 4,
                maxLines: 7,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                ),
                decoration: InputDecoration(
                  hintText: '{ "format": "lifeos_collection_backup", ... }',
                  hintStyle: const TextStyle(
                    fontSize: 10.5,
                    color: Colors.white24,
                  ),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.03),
                  contentPadding: const EdgeInsets.all(10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: CollectionPalette.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: CollectionPalette.border),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'একই আইডি থাকলে নতুন রেকর্ড দিয়ে বদলান',
                  style: TextStyle(fontSize: 11.5, color: Colors.white70),
                ),
                value: _overwrite,
                activeThumbColor: CollectionPalette.accent,
                onChanged:
                    _busy ? null : (value) => setState(() => _overwrite = value),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _action(
                    icon: Icons.content_paste_go_rounded,
                    label: 'ক্লিপবোর্ড থেকে বসান',
                    onTap: _busy ? null : _pasteFromClipboard,
                  ),
                  _action(
                    icon: Icons.restore_rounded,
                    label: 'রিস্টোর',
                    accent: CollectionPalette.accent,
                    onTap: _busy ? null : _restore,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const _Label('রক্ষণাবেক্ষণ'),
              _action(
                icon: Icons.build_circle_outlined,
                label: 'লাইব্রেরি মেরামত',
                onTap: _busy ? null : _repair,
              ),
              const SizedBox(height: 12),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    color: CollectionPalette.primary,
                    backgroundColor: Colors.white12,
                  ),
                ),
              if (_status != null)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (_statusIsError
                            ? CollectionPalette.deepRed
                            : CollectionPalette.primary)
                        .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: (_statusIsError
                              ? CollectionPalette.deepRed
                              : CollectionPalette.primary)
                          .withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    _status!,
                    style: TextStyle(
                      color: _statusIsError
                          ? CollectionPalette.accent
                          : Colors.white70,
                      fontSize: 10.5,
                      height: 1.5,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                'এই ব্যাকআপে Collection Studio বাদে LifeOS-এর অন্য কোনো ডেটা '
                'যায় না। সম্পূর্ণ অ্যাপ ব্যাকআপের জন্য অ্যাপের নিজস্ব সিস্টেম ব্যবহার করুন।',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.3),
                  fontSize: 9.5,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _action({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    Color? accent,
  }) {
    final color = accent ?? Colors.white70;
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 15),
      label: Text(label, style: const TextStyle(fontSize: 11)),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(
          color: accent == null
              ? CollectionPalette.border
              : accent.withValues(alpha: 0.45),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.55),
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

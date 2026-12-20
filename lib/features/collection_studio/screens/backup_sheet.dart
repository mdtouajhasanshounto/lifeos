import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/friday_arch_card.dart';
import 'package:lifeos/widgets/glass_card.dart';

import '../providers/collection_store.dart';
import '../repositories/collection_migrations.dart';
import '../services/card_export_service.dart';
import '../services/collection_backup_service.dart';

/// Collection Studio-র ব্যাকআপ / রিস্টোর sheet — অ্যাপের theme অনুযায়ী
/// (Glass/খাতা pack-এ slim glass কার্ড, Friday/রমজানে খিলান কার্ড,
/// হালকা radius, বাংলা লেখা)।
///
/// Export একটি portable JSON document (categories, items, non-built-in
/// templates ও card designs)। ছবি app storage-এই থাকে, path দিয়ে উল্লেখ
/// থাকে — একই install-এ restore করলে cover থাকে, অন্য জায়গায় UI
/// "missing image" placeholder দেখায়, ব্যর্থ হয় না।
Future<void> showCollectionBackupSheet(
  BuildContext context, {
  required CollectionStore store,
}) {
  final c = AppTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.notebook
        ? (c.paperColor ?? c.background)
        : (c.friday || c.ramadan ? c.cardColor : c.surfaceColor),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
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
      _setStatus(
        'শেয়ার শিট খোলা যায়নি — ব্যাকআপ কপি করা হয়েছে ক্লিপবোর্ডে।',
      );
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
    final c = AppTheme.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final stats = widget.store.stats;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: c.textSecondary.withValues(alpha: 0.35)),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.textSecondary.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [c.primary, c.secondary],
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.cloud_sync_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ব্যাকআপ ও রিস্টোর',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'শুধু Collection Studio ডেটা — অন্য ফিচার '
                          'স্পর্শ করা হয় না',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'বন্ধ করুন',
                    icon: Icon(Icons.close_rounded, color: c.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SlimCard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.collections_bookmark_outlined,
                      size: 18,
                      color: c.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${stats.totalItems}টি আইটেম • '
                        '${widget.store.allCategories.length}টি ক্যাটাগরি • '
                        '${widget.store.allTemplates.length}টি টেমপ্লেট। '
                        'ছবি শুধু পাথ হিসেবে যায়, তাই ব্যাকআপ ফাইল '
                        'হালকা থাকে।',
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 12,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _SlimCard(
                title: 'এক্সপোর্ট',
                icon: Icons.ios_share_rounded,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _action(
                      context,
                      icon: Icons.ios_share_rounded,
                      label: 'JSON শেয়ার',
                      onTap: _busy ? null : _shareText,
                    ),
                    _action(
                      context,
                      icon: Icons.save_alt_rounded,
                      label: 'ফাইলে সংরক্ষণ',
                      onTap: _busy ? null : _saveFile,
                    ),
                    _action(
                      context,
                      icon: Icons.copy_rounded,
                      label: 'কপি',
                      onTap: _busy ? null : _copy,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _SlimCard(
                title: 'রিস্টোর (মার্জ — পুরোনো ডেটা মোছে না)',
                icon: Icons.restore_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _importController,
                      minLines: 4,
                      maxLines: 7,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                      ),
                      decoration: InputDecoration(
                        hintText:
                            '{ "format": "lifeos_collection_backup", ... }',
                        hintStyle: TextStyle(
                          fontSize: 11.5,
                          color: c.textSecondary.withValues(alpha: 0.65),
                        ),
                        filled: true,
                        fillColor: c.surfaceColor.withValues(
                          alpha: c.notebook ? 0.55 : 0.45,
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.all(10),
                        border: border,
                        enabledBorder: border,
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: c.primary, width: 1.4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          'একই আইডি থাকলে নতুন রেকর্ড দিয়ে বদলান',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: c.textPrimary,
                          ),
                        ),
                        value: _overwrite,
                        activeThumbColor: c.primary,
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => _overwrite = value),
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _action(
                          context,
                          icon: Icons.content_paste_go_rounded,
                          label: 'ক্লিপবোর্ড থেকে বসান',
                          onTap: _busy ? null : _pasteFromClipboard,
                        ),
                        _action(
                          context,
                          icon: Icons.restore_rounded,
                          label: 'রিস্টোর',
                          filled: true,
                          onTap: _busy ? null : _restore,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _SlimCard(
                title: 'রক্ষণাবেক্ষণ',
                icon: Icons.build_circle_outlined,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _action(
                    context,
                    icon: Icons.build_circle_outlined,
                    label: 'লাইব্রেরি মেরামত',
                    onTap: _busy ? null : _repair,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_busy)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      minHeight: 4,
                      color: c.primary,
                      backgroundColor: c.textSecondary.withValues(alpha: 0.22),
                    ),
                  ),
                ),
              if (_status != null)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (_statusIsError ? c.expense : c.income).withValues(
                      alpha: 0.1,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: (_statusIsError ? c.expense : c.income).withValues(
                        alpha: 0.35,
                      ),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _statusIsError
                            ? Icons.error_outline_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 17,
                        color: _statusIsError ? c.expense : c.income,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          _status!,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                'এই ব্যাকআপে Collection Studio বাদে LifeOS-এর অন্য কোনো '
                'ডেটা যায় না। সম্পূর্ণ অ্যাপ ব্যাকআপের জন্য অ্যাপের নিজস্ব '
                'Backup & Sync ব্যবহার করুন।',
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 11,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _action(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool filled = false,
  }) {
    final c = AppTheme.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 10);
    if (filled) {
      return FilledButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12.5)),
        style: FilledButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: Colors.white,
          shape: shape,
          padding: padding,
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 16),
      label: Text(label, style: const TextStyle(fontSize: 12.5)),
      style: OutlinedButton.styleFrom(
        foregroundColor: c.textPrimary,
        side: BorderSide(color: c.primary.withValues(alpha: 0.55)),
        shape: shape,
        padding: padding,
      ),
    );
  }
}

/// Slim কার্ড — Friday/রমজানে খিলান, বাকি pack-এ glass (SyncCard-এর ধাঁচ)।
class _SlimCard extends StatelessWidget {
  const _SlimCard({required this.child, this.title, this.icon});

  final Widget child;
  final String? title;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final inner = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null) ...[
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 19, color: c.primary),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        child,
      ],
    );
    if (c.friday || c.ramadan) {
      return FridayArchCard(
        padding: const EdgeInsets.fromLTRB(14, 20, 14, 12),
        child: inner,
      );
    }
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: const BorderRadius.all(Radius.circular(10)),
      child: inner,
    );
  }
}

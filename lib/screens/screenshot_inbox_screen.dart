import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/inbox_item.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/services/ai_enhancer.dart';
import 'package:lifeos/services/tree_text_parser.dart';
import 'package:lifeos/services/ocr_service.dart';
import 'package:lifeos/services/screenshot_parser.dart';
import 'package:lifeos/services/screenshot_qr_logic.dart';
import 'package:lifeos/services/detect_text.dart';
import 'package:lifeos/services/shared_inbox.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/beautified_tree_card.dart';
import 'package:lifeos/widgets/entrance_item.dart';
import 'package:lifeos/widgets/screenshot_review_sheet.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';

/// Screenshot Inbox — screenshot/share এলেই auto জমা, OCR লেখা থেকে
/// শিরোনাম ও ধরন (রসিদ/চ্যাট/লেখা/অন্য), grid কার্ড, খোঁজা, এক চাপে
/// খরচ/নোট/কাজ।
class ScreenshotInboxScreen extends StatefulWidget {
  const ScreenshotInboxScreen({super.key});

  @override
  State<ScreenshotInboxScreen> createState() => _ScreenshotInboxScreenState();
}

class _ScreenshotInboxScreenState extends State<ScreenshotInboxScreen> {
  Timer? _timer;
  bool _processing = false;
  final _picker = ImagePicker();
  bool _draining = false;
  String _query = '';
  ShotKind? _filter;

  @override
  void initState() {
    super.initState();
    _drainShared();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _drainShared());
  }

  @override
  void deactivate() {
    _timer?.cancel();
    super.deactivate();
  }

  Future<void> _drainShared() async {
    if (_draining) return;
    _draining = true;
    try {
      final inbox = Hive.box<InboxItem>('inbox');
      while (true) {
        final share = await SharedInbox.poll();
        if (share == null) break;
        if (share['type'] == 'text') {
          final now = DateTime.now();
          Hive.box('clipboard').add({
            'id': now.millisecondsSinceEpoch.toString(),
            'text': (share['text'] as String? ?? ''),
            'type': TextInsight.typeOf(share['text'] as String? ?? ''),
            'at': now.toIso8601String(),
            'sensitive': TextInsight.isSensitive(
              share['text'] as String? ?? '',
            ),
            'starred': false,
          });
        } else if (share['type'] == 'image' && share['path'] != null) {
          inbox.add(
            InboxItem(
              id: DateTime.now().millisecondsSinceEpoch.toString(),
              path: share['path'] as String?,
              receivedAt: DateTime.now(),
            ),
          );
        }
      }
      _maybeAutoProcess();
    } finally {
      _draining = false;
    }
  }

  void _maybeAutoProcess() {
    if (_processing) return;
    final pending = Hive.box<InboxItem>('inbox').values
        .where((e) => !e.processed)
        .toList();
    if (pending.isEmpty) return;
    _process(pending.first);
  }

  Future<void> _pickFromGallery() async {
    final file = await _picker.pickImage(source: ImageSource.gallery);
    if (file == null) return;
    await Hive.box<InboxItem>('inbox').add(
      InboxItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        path: file.path,
        receivedAt: DateTime.now(),
      ),
    );
    _maybeAutoProcess();
  }

  Future<void> _process(InboxItem item) async {
    _processing = true;
    try {
      _toast(item.path != null ? 'OCR পড়ছে...' : 'বিশ্লেষণ হচ্ছে...');
      final text = item.path != null
          ? await OcrService.extractText(item.path!)
          : (item.text ?? '');
      item.ocrText = text;
      item.kind = ScreenshotClassify.of(text).kind.name;
      await item.save();
      if (!mounted) return;
      final result = ScreenshotParser.parse(text);
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ScreenshotReviewSheet(item: item, result: result),
      );
    } catch (e) {
      _toast('OCR ব্যর্থ: $e', isError: true);
      item
        ..kind = ShotKind.other.name
        ..processed = true
        ..save();
    } finally {
      _processing = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeAutoProcess();
      });
    }
  }

  void _reprocess(InboxItem item) {
    item.processed = false;
    item.save();
    _maybeAutoProcess();
  }

  ShotInfo _info(InboxItem item) =>
      ScreenshotClassify.of(item.ocrText ?? item.text ?? '');

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(color: Colors.white)),
          backgroundColor: isError ? Colors.black87 : Colors.green,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  // ── এক চাপের কাজ ──────────────────────────────────────────────────────

  void _makeExpense(InboxItem item) {
    final info = _info(item);
    if (info.amount == null) {
      _toast('টাকার পরিমাণ পাওয়া যায়নি', isError: true);
      return;
    }
    Hive.box<Expense>('expenses').add(
      Expense(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        title: info.title,
        amount: info.amount!,
        category: info.category ?? 'other',
        date: info.date ?? DateTime.now(),
        isIncome: false,
        note: 'Screenshot থেকে',
      ),
    );
    item
      ..processed = true
      ..save();
    _toast('✅ খরচ যোগ হলো: ${info.amount!.toStringAsFixed(0)} টাকা');
  }

  void _addNote(InboxItem item) {
    final text = (item.ocrText ?? item.text ?? '').trim();
    if (text.isEmpty) {
      _toast('কোনো লেখা নেই — আগে আবার প্রসেস করো', isError: true);
      return;
    }
    final now = DateTime.now();
    Hive.box<Note>('notes').add(
      Note(
        id: now.millisecondsSinceEpoch.toString(),
        title: _info(item).title,
        content: text,
        category: 'Screenshot',
        createdAt: now,
        updatedAt: now,
      ),
    );
    item
      ..processed = true
      ..save();
    _toast('✅ নোটে যোগ হলো');
  }

  void _makeTask(InboxItem item) {
    Hive.box<Task>('tasks').add(
      Task(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        title: _info(item).title,
        createdAt: DateTime.now(),
        priority: 1,
      ),
    );
    item
      ..processed = true
      ..save();
    _toast('✅ কাজ তৈরি হলো');
  }

  Future<void> _share(InboxItem item) async {
    final text = (item.ocrText ?? item.text ?? '').trim();
    if (item.path != null && File(item.path!).existsSync()) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(item.path!)],
          text: text.isEmpty ? null : text,
        ),
      );
    } else if (text.isNotEmpty) {
      await SharePlus.instance.share(ShareParams(text: text));
    }
  }

  void _delete(InboxItem item) {
    final copy = InboxItem(
      id: item.id,
      path: item.path,
      text: item.text,
      receivedAt: item.receivedAt,
      ocrText: item.ocrText,
      kind: item.kind,
      processed: item.processed,
    );
    item.delete();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('মুছে ফেলা হলো'),
          action: SnackBarAction(
            label: 'ফেরত আনো',
            onPressed: () => Hive.box<InboxItem>('inbox').add(copy),
          ),
        ),
      );
  }

  Future<void> _cleanupOld(List<InboxItem> items) async {
    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    final old = items.where((e) => e.receivedAt.isBefore(cutoff)).toList();
    if (old.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('পুরনো screenshot মুছব?'),
        content: Text(
          '৩০ দিনের বেশি পুরনো ${old.length}টা screenshot মুছে যাবে।',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('না'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('হ্যাঁ'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    for (final e in old) {
      await e.delete();
    }
    _toast('✅ ${old.length}টা পুরনো screenshot মোছা হলো');
  }

  // ── Details পর্দা ─────────────────────────────────────────────────────

  void _showDetails(InboxItem item) {
    final info = _info(item);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ShotDetailsPage(
          item: item,
          info: info,
          onExpense: () => _makeExpense(item),
          onNote: () => _addNote(item),
          onTask: () => _makeTask(item),
          onShare: () => _share(item),
          onReprocess: () => _reprocess(item),
          onAiRewrite: () => _aiRewrite(item),
          onAiTree: () => _aiAnalyze(item),
          onDelete: () => _delete(item),
        ),
      ),
    );
  }

  Future<void> _aiRewrite(InboxItem item) async {
    final text = (item.ocrText ?? item.text ?? '').trim();
    if (text.isEmpty) {
      _toast('কোনো লেখা নেই', isError: true);
      return;
    }
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AiRewriteSheet(item: item, text: text),
    );
    if (saved == true && mounted) _toast('✅ AI লেখা সেভ হলো');
  }

  Future<void> _aiAnalyze(InboxItem item) async {
    final text = (item.ocrText ?? item.text ?? '').trim();
    if (text.isEmpty) {
      _toast('কোনো লেখা নেই', isError: true);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AiTreeSheet(text: text),
    );
  }

  // ── UI ────────────────────────────────────────────────────────────────

  Color _kindColor(AppColors c, ShotKind k) => switch (k) {
    ShotKind.receipt => c.expense,
    ShotKind.chat => c.primary,
    ShotKind.text => c.secondary,
    ShotKind.other => c.textSecondary,
  };

  Widget _chip(AppColors c, String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? c.primary.withValues(alpha: 0.22)
                : c.cardColor.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected
                  ? c.primary.withValues(alpha: 0.6)
                  : c.textSecondary.withValues(alpha: 0.2),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              color: selected ? c.primary : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _gridCard(AppColors c, InboxItem item, int index) {
    final info = _info(item);
    final accent = _kindColor(c, info.kind);
    final hasImage = item.path != null && File(item.path!).existsSync();
    return EntranceItem(
      order: index,
      child: GestureDetector(
        onTap: () => item.processed ? _showDetails(item) : _reprocess(item),
        onLongPress: () => _delete(item),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            decoration: BoxDecoration(
              color: c.notebook
                  ? c.cardColor
                  : c.cardColor.withValues(alpha: 0.75),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -6,
                  top: -10,
                  child: Text(
                    index.isEven ? '🌸' : '🦋',
                    style: TextStyle(
                      fontSize: 34,
                      color: accent.withValues(alpha: 0.10),
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasImage)
                      Image.file(
                        File(item.path!),
                        height: 84,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        cacheWidth: 480,
                      )
                    else
                      Container(
                        height: 84,
                        width: double.infinity,
                        color: accent.withValues(alpha: 0.12),
                        child: Icon(
                          Icons.notes_rounded,
                          size: 34,
                          color: accent,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                info.kind.emoji,
                                style: const TextStyle(fontSize: 13),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  info.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                              if (!item.processed)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.mediumPriority.withValues(
                                      alpha: 0.18,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'নতুন',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      color: c.mediumPriority,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            [
                              info.kind.label,
                              if (info.amount != null)
                                '${info.amount!.toStringAsFixed(0)} টাকা',
                              DateFormat('d MMM, h:mm a')
                                  .format(item.receivedAt),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.maybePop(context),
                    style: IconButton.styleFrom(
                      backgroundColor: c.cardColor.withValues(alpha: 0.6),
                    ),
                    icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Screenshot Inbox',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          'screenshot/share এলেই এখানে জমা হয়',
                          style: TextStyle(
                            fontSize: 11,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filled(
                    onPressed: _pickFromGallery,
                    style: IconButton.styleFrom(backgroundColor: c.primary),
                    icon: const Icon(
                      Icons.photo_library_rounded,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                onChanged: (v) =>
                    setState(() => _query = v.trim().toLowerCase()),
                style: TextStyle(color: c.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  hintText: '🔍 লেখা দিয়ে খুঁজুন…',
                  hintStyle: TextStyle(color: c.textSecondary, fontSize: 12.5),
                  filled: true,
                  fillColor: c.cardColor.withValues(alpha: 0.6),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 32,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _chip(
                    c,
                    'সব',
                    _filter == null,
                    () => setState(() => _filter = null),
                  ),
                  for (final k in ShotKind.values)
                    _chip(
                      c,
                      '${k.emoji} ${k.label}',
                      _filter == k,
                      () => setState(() => _filter = _filter == k ? null : k),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: Hive.box<InboxItem>('inbox').listenable(),
                builder: (context, Box<InboxItem> box, _) {
                  var items = box.values.toList()
                    ..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
                  final old = ScreenshotClassify.oldCount(
                    items.map((e) => e.receivedAt).toList(),
                  );
                  if (_filter != null) {
                    items = items
                        .where((e) => _info(e).kind == _filter)
                        .toList();
                  }
                  if (_query.isNotEmpty) {
                    items = items
                        .where(
                          (e) =>
                              (e.ocrText ?? e.text ?? '')
                                  .toLowerCase()
                                  .contains(_query) ||
                              _info(e).title.toLowerCase().contains(_query),
                        )
                        .toList();
                  }
                  if (items.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.image_search_rounded,
                            size: 56,
                            color: c.textSecondary.withValues(alpha: 0.3),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'এখনো কিছু নেই',
                            style: TextStyle(
                              fontSize: 15,
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'যেকোনো app থেকে screenshot Share → LifeOS করুন',
                            style: TextStyle(
                              fontSize: 12,
                              color: c.textSecondary.withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                  return Column(
                    children: [
                      if (old >= 5)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                          child: SlimGlassCard(
                            icon: Icons.cleaning_services_rounded,
                            title: 'পুরনো screenshot পরিষ্কার করুন',
                            subtitle: '৩০ দিনের বেশি পুরনো $oldটা আছে',
                            accent: c.mediumPriority,
                            decor: CardDecor.leaf,
                            onTap: () => _cleanupOld(box.values.toList()),
                          ),
                        ),
                      Expanded(
                        child: GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          physics: const BouncingScrollPhysics(),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                childAspectRatio: 0.92,
                              ),
                          itemCount: items.length,
                          itemBuilder: (context, i) =>
                              _gridCard(c, items[i], i),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// বড় ছবি + পুরো OCR লেখা (select করে copy) + এক চাপের কাজ।
class _ShotDetailsPage extends StatelessWidget {
  final InboxItem item;
  final ShotInfo info;
  final VoidCallback onExpense,
      onNote,
      onTask,
      onShare,
      onReprocess,
      onAiRewrite,
      onAiTree,
      onDelete;
  const _ShotDetailsPage({
    required this.item,
    required this.info,
    required this.onExpense,
    required this.onNote,
    required this.onTask,
    required this.onShare,
    required this.onReprocess,
    required this.onAiRewrite,
    required this.onAiTree,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final text = (item.ocrText ?? item.text ?? '').trim();
    Widget action(
      IconData icon,
      String label,
      VoidCallback onTap, {
      Color? color,
    }) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: (color ?? c.primary).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: (color ?? c.primary).withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color ?? c.primary),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color ?? c.primary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return AppBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    style: IconButton.styleFrom(
                      backgroundColor: c.cardColor.withValues(alpha: 0.6),
                    ),
                    icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${info.kind.emoji} ${info.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          [
                            info.kind.label,
                            if (info.amount != null)
                              '${info.amount!.toStringAsFixed(0)} টাকা',
                            DateFormat('d MMM yyyy, h:mm a')
                                .format(item.receivedAt),
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 11,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      Navigator.pop(context);
                      onDelete();
                    },
                    icon: Icon(Icons.delete_rounded, color: c.expense),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                physics: const BouncingScrollPhysics(),
                children: [
                  if (item.path != null && File(item.path!).existsSync())
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: InteractiveViewer(
                        child: Image.file(
                          File(item.path!),
                          width: double.infinity,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (info.amount != null)
                        action(
                          Icons.payments_rounded,
                          'খরচ বানান',
                          onExpense,
                          color: c.expense,
                        ),
                      action(Icons.note_add_rounded, 'নোটে রাখুন', onNote),
                      action(Icons.event_note_rounded, 'কাজ বানান', onTask),
                      action(Icons.share_rounded, 'Share', onShare),
                      action(Icons.copy_all_rounded, 'সব copy', () {
                        Clipboard.setData(ClipboardData(text: text));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('কপি হয়েছে'),
                            backgroundColor: Colors.green,
                          ),
                        );
                      }),
                      action(
                        Icons.edit_note_rounded,
                        'AI লেখা',
                        onAiRewrite,
                        color: c.glow,
                      ),
                      action(
                        Icons.auto_awesome_rounded,
                        'AI গাছ',
                        onAiTree,
                        color: c.glow,
                      ),
                      action(Icons.refresh_rounded, 'আবার প্রসেস', () {
                        Navigator.pop(context);
                        onReprocess();
                      }),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'OCR লেখা — ধরে রেখে select করে copy করুন',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.cardColor.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: c.textSecondary.withValues(alpha: 0.2),
                      ),
                    ),
                    child: SelectableText(
                      text.isEmpty ? '—' : text,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.55,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AiTreeSheet extends StatefulWidget {
  final String text;
  const _AiTreeSheet({required this.text});

  @override
  State<_AiTreeSheet> createState() => _AiTreeSheetState();
}

class _AiTreeSheetState extends State<_AiTreeSheet> {
  TreeBlueprint? _tree;
  String? _source;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _error = null);
    try {
      final r = await AiEnhancer.enhance(
        widget.text,
        allowOnline: true,
      ).timeout(const Duration(seconds: 25));
      if (!mounted) return;
      setState(() {
        _tree = r.tree;
        _source = r.source;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      height: MediaQuery.of(context).size.height * 0.62,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        color: c.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 18, color: c.glow),
              const SizedBox(width: 8),
              Text(
                'AI গাছ',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(child: _body(c)),
        ],
      ),
    );
  }

  Widget _body(AppColors c) {
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off_rounded, size: 34, color: c.textSecondary),
            const SizedBox(height: 10),
            Text(
              'AI গাছ বানানো গেল না',
              style: TextStyle(fontSize: 14, color: c.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: c.expense),
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: _run,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('আবার চেষ্টা'),
            ),
          ],
        ),
      );
    }
    if (_tree == null) {
      return const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );
    }
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: BeautifiedTreeCard(
        raw: widget.text,
        blueprint: _tree!,
        aiSource: _source,
        animate: true,
      ),
    );
  }
}

/// OCR লেখাকে AI দিয়ে সুন্দরভাবে গুছিয়ে (এমোজি সহ) নতুন লেখা — SelectableText,
/// তাই লং-প্রেস → select → copy করা যায়। "সেভ" চাপলে OCR-এর জায়গায় AI লেখা সেভ হয়।
class _AiRewriteSheet extends StatefulWidget {
  final InboxItem item;
  final String text;
  const _AiRewriteSheet({required this.item, required this.text});

  @override
  State<_AiRewriteSheet> createState() => _AiRewriteSheetState();
}

class _AiRewriteSheetState extends State<_AiRewriteSheet> {
  TreeBlueprint? _tree;
  String? _source;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _error = null);
    try {
      final r = await AiEnhancer.enhance(
        widget.text,
        allowOnline: true,
      ).timeout(const Duration(seconds: 25));
      if (!mounted) return;
      setState(() {
        _tree = r.tree;
        _source = r.source;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  String _flatten(TreeBlueprint t) {
    final b = StringBuffer()..writeln('${t.titleEmoji} ${t.title}');
    void walk(List<TreeNode> nodes, int depth) {
      for (final n in nodes) {
        b.writeln('${'   ' * depth}${n.emoji} ${n.text}');
        if (n.children.isNotEmpty) walk(n.children, depth + 1);
      }
    }

    walk(t.nodes, 0);
    return b.toString();
  }

  void _copyText() {
    if (_tree == null) return;
    Clipboard.setData(ClipboardData(text: _flatten(_tree!)));
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('কপি হয়েছে'),
            backgroundColor: Colors.green,
          ),
        );
    }
  }

  void _save() {
    final t = _tree;
    if (t == null) return;
    widget.item
      ..ocrText = _flatten(t)
      ..processed = true
      ..save();
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      height: MediaQuery.of(context).size.height * 0.64,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        color: c.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.edit_note_rounded, size: 18, color: c.glow),
              const SizedBox(width: 8),
              Text(
                '✨ AI লেখা',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const Spacer(),
              if (_tree != null)
                IconButton(
                  onPressed: _copyText,
                  tooltip: 'সব কপি',
                  icon: Icon(Icons.copy_all_rounded, color: c.glow),
                ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'লেখাটা ধরে-রেখে সিলেক্ট করে কপি করতে পারো',
            style: TextStyle(fontSize: 11, color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          Expanded(child: _body(c)),
        ],
      ),
    );
  }

  Widget _body(AppColors c) {
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off_rounded, size: 34, color: c.textSecondary),
            const SizedBox(height: 10),
            Text(
              'AI লেখা বানানো গেল না',
              style: TextStyle(fontSize: 14, color: c.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: c.expense),
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: _run,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('আবার চেষ্টা'),
            ),
          ],
        ),
      );
    }
    if (_tree == null) {
      return const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );
    }
    return ListView(
      physics: const BouncingScrollPhysics(),
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.cardColor.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.glow.withValues(alpha: 0.25)),
          ),
          child: SelectableText(
            _flatten(_tree!),
            style: TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: c.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 10),
        BeautifiedTreeCard(
          raw: widget.text,
          blueprint: _tree!,
          aiSource: _source,
          animate: false,
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: c.glow,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: _save,
            icon: const Icon(Icons.save_rounded, size: 18),
            label: Text(
              'AI লেখা দিয়ে সেভ করুন',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }
}

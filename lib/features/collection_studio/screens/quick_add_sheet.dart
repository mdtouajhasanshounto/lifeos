import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../models/metadata_keys.dart';
import '../providers/collection_store.dart';
import '../services/collection_image_store.dart';
import '../services/collection_quick_add.dart';
import '../utils/collection_icons.dart';
import 'item_editor_screen.dart';

/// সহজে যোগ করার পথ: লিংক, QR/barcode scan, ছবি, এলোমেলো লেখা (AI),
/// অথবা হাতে লিখে। Template-এর ঝামেলা পেছনে — category নিজে অনুমান হয়,
/// duplicate থাকলে আগেই সতর্ক করে।
Future<CollectionItem?> showCollectionQuickAdd(
  BuildContext context, {
  required CollectionStore store,
  String? initialCategoryId,
}) {
  return showModalBottomSheet<CollectionItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) =>
        _QuickAddSheet(store: store, initialCategoryId: initialCategoryId),
  );
}

class _QuickAddSheet extends StatefulWidget {
  const _QuickAddSheet({required this.store, this.initialCategoryId});

  final CollectionStore store;
  final String? initialCategoryId;

  @override
  State<_QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<_QuickAddSheet> {
  final _input = TextEditingController();
  bool _busy = false;
  String? _busyLabel;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  CollectionStore get _store => widget.store;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        decoration: BoxDecoration(
          color: c.notebook ? c.paperColor ?? c.background : c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
          border: Border.all(
            color: c.notebook
                ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.add_circle_outline_rounded,
                  size: 19,
                  color: c.primary,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'নতুন যোগ করুন',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: c.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'লিংক বসান, scan করুন, ছবি দিন — অথবা এলোমেলো লিখুন, '
              'AI সাজিয়ে দেবে।',
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _input,
              minLines: 1,
              maxLines: 4,
              style: TextStyle(fontSize: 13, color: c.textPrimary),
              decoration: InputDecoration(
                hintText: 'লিংক বা লেখা এখানে বসান…',
                hintStyle: TextStyle(fontSize: 12, color: c.textSecondary),
                prefixIcon: Icon(
                  Icons.link_rounded,
                  size: 18,
                  color: c.textSecondary,
                ),
                filled: true,
                fillColor: Colors.white.withValues(
                  alpha: c.isLight ? 0.5 : 0.05,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: c.textSecondary.withValues(alpha: 0.3),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: c.textSecondary.withValues(alpha: 0.3),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_busy)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      _busyLabel ?? 'একটু অপেক্ষা করুন…',
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                  ],
                ),
              )
            else ...[
              FilledButton.icon(
                onPressed: _fromInput,
                icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                label: const Text('সাজিয়ে যোগ করুন'),
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: _option(
                      c,
                      icon: Icons.qr_code_scanner_rounded,
                      label: 'QR / বারকোড',
                      onTap: _fromScan,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _option(
                      c,
                      icon: Icons.image_outlined,
                      label: 'ছবি থেকে',
                      onTap: _fromImage,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _option(
                      c,
                      icon: Icons.edit_outlined,
                      label: 'হাতে লিখে',
                      onTap: _manual,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _option(
    AppColors c, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: c.isLight ? 0.45 : 0.05),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: c.notebook
                  ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.3)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: c.primary),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _fromInput() async {
    final text = _input.text.trim();
    if (text.isEmpty) {
      _toast('আগে লিংক বা লেখা বসান');
      return;
    }
    final url = CollectionQuickAdd.extractUrl(text);
    setState(() {
      _busy = true;
      _busyLabel = url != null ? 'লিংক থেকে তথ্য আনা হচ্ছে…' : 'AI সাজাচ্ছে…';
    });
    try {
      final draft = url != null && url.length >= text.length - 2
          ? await CollectionQuickAdd.fetchLink(url)
          : await CollectionQuickAdd.organizeWithAi(text);
      if (!mounted) return;
      setState(() => _busy = false);
      await _confirm(draft);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fromScan() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _CollectionScanScreen()),
    );
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    var draft = CollectionQuickAdd.fromScan(raw);
    final url = draft.externalUrl;
    if (url != null) {
      setState(() {
        _busy = true;
        _busyLabel = 'লিংক থেকে তথ্য আনা হচ্ছে…';
      });
      draft = await CollectionQuickAdd.fetchLink(url);
      if (!mounted) return;
      setState(() => _busy = false);
    }
    await _confirm(draft);
  }

  Future<void> _fromImage() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    final path = await CollectionImageStore.importPickedFile(picked);
    if (!mounted) return;
    await _confirm(
      const QuickAddDraft(title: '', source: 'text'),
      coverImagePath: path,
    );
  }

  Future<void> _manual() async {
    final categoryId =
        widget.initialCategoryId ??
        (_store.visibleCategories.isEmpty
            ? null
            : _store.visibleCategories.first.id);
    if (categoryId == null) {
      _toast('আগে ক্যাটাগরি তৈরি করুন');
      return;
    }
    final created = await Navigator.of(context).push<CollectionItem>(
      MaterialPageRoute(
        builder: (_) =>
            ItemEditorScreen(store: _store, initialCategoryId: categoryId),
      ),
    );
    if (created != null && mounted) Navigator.pop(context, created);
  }

  /// খসড়া দেখিয়ে নিশ্চিত করা: নাম বদল, category বাছাই, duplicate সতর্কতা।
  Future<void> _confirm(QuickAddDraft draft, {String? coverImagePath}) async {
    final categories = _store.visibleCategories;
    if (categories.isEmpty) {
      _toast('আগে ক্যাটাগরি তৈরি করুন');
      return;
    }
    var categoryId =
        widget.initialCategoryId ??
        draft.suggestedCategoryId ??
        categories.first.id;
    if (_store.categoryById(categoryId) == null) {
      categoryId = categories.first.id;
    }
    final titleCtrl = TextEditingController(text: draft.title);
    final duplicates = _store.duplicatesFor(
      title: draft.title,
      externalUrl: draft.externalUrl,
      isbn: draft.metadata[MetadataKeys.isbn]?.toString(),
      barcode: draft.metadata['barcode']?.toString(),
    );

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final c = AppTheme.of(sheetContext);
        return StatefulBuilder(
          builder: (sheetContext, setSheet) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: c.notebook
                    ? c.paperColor ?? c.background
                    : c.surfaceColor,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(14),
                ),
                border: Border.all(
                  color: c.notebook
                      ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35)
                      : Colors.white.withValues(alpha: 0.12),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'ঠিক আছে তো?',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 64,
                          height: 80,
                          child: _draftCover(c, draft, coverImagePath),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: titleCtrl,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: c.textPrimary,
                              ),
                              decoration: InputDecoration(
                                labelText: 'নাম',
                                labelStyle: TextStyle(
                                  fontSize: 11,
                                  color: c.textSecondary,
                                ),
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                            if ((draft.subtitle ?? '').isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                draft.subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                            if (draft.tags.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 5,
                                runSpacing: 5,
                                children: [
                                  for (final tag in draft.tags)
                                    Chip(
                                      label: Text(
                                        tag,
                                        style: const TextStyle(fontSize: 10),
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  if ((draft.description ?? '').isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      draft.description!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final category in categories)
                        ChoiceChip(
                          avatar: Icon(
                            CollectionIcons.of(category.iconKey),
                            size: 14,
                            color: categoryId == category.id
                                ? Colors.white
                                : category.color,
                          ),
                          label: Text(
                            category.name,
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: categoryId == category.id,
                          onSelected: (_) =>
                              setSheet(() => categoryId = category.id),
                          selectedColor: category.color,
                          labelStyle: TextStyle(
                            color: categoryId == category.id
                                ? Colors.white
                                : c.textSecondary,
                          ),
                          side: BorderSide(
                            color: category.color.withValues(alpha: 0.5),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                    ],
                  ),
                  if (duplicates.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFC400).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFFFFC400)
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 17,
                            color: Color(0xFFFFC400),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'মনে হচ্ছে এটা আগেই আছে: '
                              '“${duplicates.first.item.title}”। '
                              'তবু যোগ করতে চাইলে নিচে চাপুন।',
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.45,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(sheetContext, false),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text('বাদ দিন'),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          onPressed: () {
                            if (titleCtrl.text.trim().isEmpty) return;
                            Navigator.pop(sheetContext, true);
                          },
                          icon: const Icon(Icons.check_rounded, size: 17),
                          label: Text(
                            duplicates.isEmpty ? 'যোগ করুন' : 'তবু যোগ করুন',
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    final title = titleCtrl.text.trim();
    titleCtrl.dispose();
    if (saved != true || title.isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _busyLabel = 'যোগ করা হচ্ছে…';
    });
    try {
      final item = await _store.createFromDraft(
        categoryId: categoryId,
        draft: draft.copyWith(title: title),
        coverImagePath: coverImagePath,
      );
      if (mounted) Navigator.pop(context, item);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _draftCover(AppColors c, QuickAddDraft draft, String? coverImagePath) {
    if (coverImagePath != null && File(coverImagePath).existsSync()) {
      return Image.file(
        File(coverImagePath),
        fit: BoxFit.cover,
        cacheWidth: 720,
      );
    }
    if ((draft.imageUrl ?? '').isNotEmpty) {
      return Image.network(
        draft.imageUrl!,
        fit: BoxFit.cover,
        cacheWidth: 720,
        errorBuilder: (_, _, _) => _coverFallback(c),
      );
    }
    return _coverFallback(c);
  }

  Widget _coverFallback(AppColors c) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          c.primary.withValues(alpha: 0.45),
          c.primary.withValues(alpha: 0.15),
        ],
      ),
    ),
    child: Icon(
      Icons.collections_bookmark_rounded,
      color: Colors.white.withValues(alpha: 0.9),
    ),
  );

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message, style: const TextStyle(fontSize: 12))),
    );
  }
}

/// QR ও barcode (ISBNসহ) scan — বিদ্যমান mobile_scanner দিয়েই।
class _CollectionScanScreen extends StatefulWidget {
  const _CollectionScanScreen();

  @override
  State<_CollectionScanScreen> createState() => _CollectionScanScreenState();
}

class _CollectionScanScreenState extends State<_CollectionScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [
      BarcodeFormat.qrCode,
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
    ],
    detectionSpeed: DetectionSpeed.normal,
  );
  bool _done = false;
  bool _torch = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value != null && value.trim().isNotEmpty) {
        _done = true;
        Navigator.of(context).pop(value.trim());
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text(
          'QR / বারকোড scan করুন',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'আলো',
            onPressed: () async {
              try {
                await _controller.toggleTorch();
                setState(() => _torch = !_torch);
              } catch (_) {}
            },
            icon: Icon(
              _torch
                  ? Icons.flashlight_on_rounded
                  : Icons.flashlight_off_rounded,
            ),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 2),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const Positioned(
            left: 24,
            right: 24,
            bottom: 36,
            child: Text(
              'বইয়ের বারকোড বা QR কোডের দিকে ক্যামেরা ধরুন',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

/// Category সহজে বানানো/বদলানো — নাম, icon, রং এক sheet-এ।
Future<CollectionCategory?> showCollectionCategorySheet(
  BuildContext context, {
  required CollectionStore store,
  CollectionCategory? existing,
}) {
  return showModalBottomSheet<CollectionCategory>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CategorySheet(store: store, existing: existing),
  );
}

class _CategorySheet extends StatefulWidget {
  const _CategorySheet({required this.store, this.existing});

  final CollectionStore store;
  final CollectionCategory? existing;

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late String _iconKey = widget.existing?.iconKey ?? 'folder';
  late int _colorValue = widget.existing?.colorValue ?? 0xFFFF3B5C;
  bool _saving = false;

  static const _colors = <int>[
    0xFFFF3B5C,
    0xFFFFC400,
    0xFF4FC3F7,
    0xFF81C784,
    0xFFB388FF,
    0xFFFF8A65,
    0xFF4DB6AC,
    0xFFFF80AB,
    0xFF64B5F6,
    0xFFA1887F,
  ];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: c.notebook ? c.paperColor ?? c.background : c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.existing == null ? 'নতুন ক্যাটাগরি' : 'ক্যাটাগরি বদলান',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              autofocus: widget.existing == null,
              style: TextStyle(fontSize: 13.5, color: c.textPrimary),
              decoration: InputDecoration(
                labelText: 'নাম (যেমন: প্রিয় উক্তি)',
                labelStyle: TextStyle(fontSize: 11.5, color: c.textSecondary),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final key in CollectionIcons.keys)
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () => setState(() => _iconKey = key),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: _iconKey == key
                              ? Color(_colorValue).withValues(alpha: 0.2)
                              : Colors.white.withValues(
                                  alpha: c.isLight ? 0.45 : 0.05,
                                ),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: _iconKey == key
                                ? Color(_colorValue)
                                : c.textSecondary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Icon(
                          CollectionIcons.of(key),
                          size: 19,
                          color: _iconKey == key
                              ? Color(_colorValue)
                              : c.textSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 9,
              runSpacing: 9,
              children: [
                for (final value in _colors)
                  GestureDetector(
                    onTap: () => setState(() => _colorValue = value),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Color(value),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: _colorValue == value
                              ? c.textPrimary
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: _colorValue == value
                          ? const Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check_rounded, size: 17),
              label: const Text('সংরক্ষণ করুন'),
              style: FilledButton.styleFrom(
                backgroundColor: c.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() => _saving = true);
    try {
      final existing = widget.existing;
      final CollectionCategory saved;
      if (existing == null) {
        saved = await widget.store.createCategory(
          name: name,
          iconKey: _iconKey,
          colorValue: _colorValue,
        );
      } else {
        existing.name = name;
        existing.iconKey = _iconKey;
        existing.colorValue = _colorValue;
        await widget.store.updateCategory(existing);
        saved = existing;
      }
      if (mounted) Navigator.pop(context, saved);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

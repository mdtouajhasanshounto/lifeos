import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../ai/ai_metadata_sheet.dart';
import '../editor/card_editor_screen.dart';
import '../models/card_design.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../models/metadata_keys.dart';
import '../providers/collection_store.dart';

import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';

import '../services/card_export_service.dart';
import '../services/collection_quick_add.dart';
import '../utils/collection_palette.dart';
import '../widgets/card_renderer.dart';
import '../widgets/status_chip.dart';
import 'item_editor_screen.dart';
import 'template_picker_screen.dart';

/// Full detail view with tracking actions, card preview, export and history.
class ItemDetailScreen extends StatefulWidget {
  const ItemDetailScreen({
    super.key,
    required this.store,
    required this.itemId,
  });

  final CollectionStore store;
  final String itemId;

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  final GlobalKey _cardKey = GlobalKey();
  bool _exporting = false;

  CollectionStore get _store => widget.store;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) {
        final item = _store.itemById(widget.itemId);
        if (item == null) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
            body: Center(
              child: Text(
                'আইটেমটি পাওয়া যায়নি (সম্ভবত মুছে ফেলা হয়েছে)।',
                style: TextStyle(
                  color: AppTheme.of(context).textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
          );
        }
        final category = _store.categoryById(item.categoryId);
        final accent = category?.color ?? CollectionPalette.primary;
        final c = AppTheme.of(context);
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            foregroundColor: c.textPrimary,
            title: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            actions: [
              IconButton(
                onPressed: () => _store.toggleFavorite(item.id),
                icon: Icon(
                  item.favorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: item.favorite ? CollectionPalette.accent : null,
                ),
              ),
              IconButton(
                onPressed: () => _openEditor(item),
                icon: const Icon(Icons.edit_outlined),
              ),
              PopupMenuButton<String>(
                color: CollectionPalette.surfaceHigh,
                onSelected: (value) => _onMenu(value, item),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'duplicate', child: Text('কপি করুন')),
                  PopupMenuItem(
                    value: 'template',
                    child: Text('টেমপ্লেট হিসেবে রাখুন'),
                  ),
                  PopupMenuItem(value: 'delete', child: Text('মুছে ফেলুন')),
                ],
              ),
            ],
          ),
          body: AppBackground(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
              children: [
                _preview(item, category, accent),
                const SizedBox(height: 14),
                _statusRow(item, accent),
                const SizedBox(height: 14),
                _ratingProgress(item, accent),
                const SizedBox(height: 14),
                _actionRow(item, category),
                const SizedBox(height: 18),
                _progressSection(item, category, accent),
                const SizedBox(height: 18),
                _metadataSection(item, category),
                const SizedBox(height: 18),
                _textSection(
                  item,
                  title: 'বিবরণ',
                  value: item.description,
                  icon: Icons.notes_rounded,
                  onEdit: (value) async {
                    item.description = value.isEmpty ? null : value;
                    await _store.saveItem(item);
                  },
                ),
                _textSection(
                  item,
                  title: 'রিভিউ',
                  value: item.review,
                  icon: Icons.rate_review_outlined,
                  onEdit: (value) async {
                    item.review = value.isEmpty ? null : value;
                    await _store.saveItem(item);
                  },
                ),
                _textSection(
                  item,
                  title: 'নোট',
                  value: item.notes,
                  icon: Icons.sticky_note_2_outlined,
                  onEdit: (value) async {
                    item.notes = value.isEmpty ? null : value;
                    await _store.saveItem(item);
                  },
                ),
                const SizedBox(height: 6),
                _quotesSection(item),
                const SizedBox(height: 14),
                _tagsSection(item),
                const SizedBox(height: 20),
                _historySection(item),
                SizedBox(height: 16),
                Text(
                  'তৈরি ${DateFormat('d MMM yyyy').format(item.createdAt)} • '
                  'সর্বশেষ পরিবর্তন ${DateFormat('d MMM yyyy').format(item.updatedAt)}',
                  style: TextStyle(
                    color: AppTheme.of(context).textPrimary
                        .withValues(alpha: 0.3),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Preview + export
  // ---------------------------------------------------------------------------

  Widget _preview(
    CollectionItem item,
    CollectionCategory? category,
    Color accent,
  ) {
    final design = _designFor(item, category);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: AspectRatio(
            aspectRatio: design.aspectRatio,
            child: RepaintBoundary(
              key: _cardKey,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: CardRenderer(
                  design: design,
                  item: item,
                  category: category,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ((item.subtitle ?? '').isNotEmpty)
                Text(
                  item.subtitle!,
                  style: TextStyle(
                    color: AppTheme.of(context).textPrimary
                        .withValues(alpha: 0.7),
                    fontSize: 12,
                  ),
                ),
              const SizedBox(height: 4),
              Row(
                children: [
                  CollectionStatusChip(status: item.status),
                  const SizedBox(width: 6),
                  if (item.rating != null) ...[
                    const Icon(
                      Icons.star_rounded,
                      size: 14,
                      color: CollectionPalette.gold,
                    ),
                    Text(
                      item.rating!.toStringAsFixed(1),
                      style: const TextStyle(
                        color: CollectionPalette.gold,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _exporting ? null : _shareCard,
                icon: _exporting
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.ios_share_rounded, size: 15),
                label: const Text(
                  'কার্ড শেয়ার',
                  style: TextStyle(fontSize: 11),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent,
                  side: BorderSide(color: accent.withValues(alpha: 0.4)),
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
              ),
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () => _openEditor(item),
                icon: const Icon(Icons.layers_rounded, size: 15),
                label: Text(
                  'কার্ড ডিজাইন সম্পাদনা',
                  style: TextStyle(fontSize: 11),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.of(context).textSecondary,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  CardDesign _designFor(CollectionItem item, CollectionCategory? category) {
    if (item.cardDesign != null) return item.cardDesign!;
    final template = _store.templateById(
      item.cardTemplateId ?? category?.defaultTemplateId,
    );
    if (template != null) {
      final design = template.instantiateDesign();
      design.name = item.title;
      return design;
    }
    return CardDesign(
      id: 'preview_${item.id}',
      name: item.title,
      layers: [
        CardLayer.image(
          id: 'preview_cover',
          name: 'কভার',
          bind: 'cover',
          width: 360,
          height: 540,
        ),
        CardLayer.shape(
          id: 'preview_scrim',
          name: 'ওভারলে',
          y: 300,
          height: 240,
          color: 0xDD000000,
        ),
        CardLayer.text(
          id: 'preview_title',
          name: 'শিরোনাম',
          text: item.title,
          bind: 'title',
          y: 440,
          width: 312,
          fontSize: 24,
          fontWeight: 800,
        ),
        CardLayer.text(
          id: 'preview_subtitle',
          name: 'সাবটাইটেল',
          text: '',
          bind: 'subtitle',
          y: 470,
          width: 312,
          fontSize: 13,
          fontWeight: 500,
          color: 0xCCFFFFFF,
        ),
      ],
    );
  }

  Future<void> _shareCard() async {
    setState(() => _exporting = true);
    try {
      final png = await CardExportService.capturePng(_cardKey);
      if (png == null) {
        _toast('কার্ড রেন্ডার করা যায়নি');
        return;
      }
      final file = await CardExportService.savePng(png, fileName: _safeName());
      if (file == null) {
        _toast('ফাইল সংরক্ষণ ব্যর্থ');
        return;
      }
      final shared = await CardExportService.shareImage(file);
      if (!shared) _toast('ফাইল সংরক্ষিত: ${file.path}');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _safeName() {
    final item = _store.itemById(widget.itemId);
    return 'collection_${item?.title ?? 'card'}';
  }

  // ---------------------------------------------------------------------------
  // Status / actions
  // ---------------------------------------------------------------------------

  Widget _statusRow(CollectionItem item, Color accent) {
    return Wrap(
      spacing: 7,
      runSpacing: 6,
      children: [
        for (final status in CollectionStatus.all)
          GestureDetector(
            onTap: () => _store.setStatus(item, status),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: item.status == status
                    ? accent.withValues(alpha: 0.2)
                    : AppTheme.of(context).textPrimary.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: item.status == status
                      ? accent.withValues(alpha: 0.6)
                      : CollectionPalette.border,
                ),
              ),
              child: Text(
                CollectionStatus.label(status),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: item.status == status ? Colors.white : Colors.white54,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// রেটিং (তারায় চাপ), অগ্রগতি % (slider) আর শেষ তারিখ — সব category-তে।
  Widget _ratingProgress(CollectionItem item, Color accent) {
    final c = AppTheme.of(context);
    final percent = CollectionQuickAdd.progressPercentOf(item);
    final rating = item.rating ?? 0;
    return Container(
      padding: EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: c.notebook
            ? c.cardColor
            : AppTheme.of(context).textPrimary
                  .withValues(alpha: c.isLight ? 0.45 : 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: c.notebook
              ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35)
              : AppTheme.of(context).textPrimary.withValues(alpha: 0.12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'আমার রেটিং',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              for (var star = 1; star <= 5; star++)
                GestureDetector(
                  onTap: () => _store.setRating(
                    item,
                    rating == star ? null : star.toDouble(),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                    child: Icon(
                      rating >= star
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      size: 23,
                      color: const Color(0xFFFFC400),
                    ),
                  ),
                ),
              if (rating > 0)
                Text(
                  ' ${rating.toStringAsFixed(1)}/৫',
                  style: TextStyle(fontSize: 11, color: c.textSecondary),
                ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: item.favorite ? 'প্রিয় থেকে সরান' : 'প্রিয় করুন',
                onPressed: () => _store.toggleFavorite(item.id),
                icon: Icon(
                  item.favorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 20,
                  color: item.favorite
                      ? const Color(0xFFFF5470)
                      : c.textSecondary,
                ),
              ),
            ],
          ),
          Row(
            children: [
              Text(
                'অগ্রগতি $percent%',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
              Expanded(
                child: Slider(
                  value: percent.toDouble(),
                  max: 100,
                  divisions: 20,
                  activeColor: percent >= 100
                      ? const Color(0xFF4CAF50)
                      : accent,
                  label: '$percent%',
                  onChanged: (value) => _store.setProgressPercent(item, value),
                ),
              ),
            ],
          ),
          if (item.completionDate != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'শেষ হয়েছে: ${DateFormat('d MMM yyyy').format(item.completionDate!)}',
                style: TextStyle(fontSize: 11, color: c.textSecondary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _actionRow(CollectionItem item, CollectionCategory? category) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _actionChip(
          icon: Icons.playlist_add_rounded,
          label: 'সেশন যোগ',
          color: CollectionPalette.primary,
          onTap: () => _logSession(item, category),
        ),
        _actionChip(
          icon: Icons.auto_fix_high_rounded,
          label: 'AI মেটাডেটা',
          color: CollectionPalette.purple,
          onTap: () => _aiMetadata(item, category),
        ),
        _actionChip(
          icon: Icons.dashboard_customize_rounded,
          label: 'টেমপ্লেট পাল্টান',
          color: CollectionPalette.gold,
          onTap: () => _pickTemplate(item),
        ),
        _actionChip(
          icon: Icons.add_task_rounded,
          label: 'রিভিউ লিখুন',
          color: CollectionPalette.accent,
          onTap: () async {
            final value = await _editText(
              title: 'রিভিউ',
              initial: item.review ?? '',
              maxLines: 6,
            );
            if (value == null) return;
            item.review = value.isEmpty ? null : value;
            await _store.saveItem(item);
          },
        ),
      ],
    );
  }

  Widget _actionChip({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: AppTheme.of(context).textPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onMenu(String value, CollectionItem item) async {
    switch (value) {
      case 'duplicate':
        final clone = await _store.duplicateItem(item.id);
        if (clone != null && mounted) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => ItemDetailScreen(store: _store, itemId: clone.id),
            ),
          );
        }
      case 'template':
        final name = await _editText(
          title: 'টেমপ্লেটের নাম',
          initial: '${item.title} কার্ড',
          maxLines: 1,
        );
        if (name == null || name.trim().isEmpty) return;
        await _store.saveAsTemplate(item: item, name: name);
        _toast('টেমপ্লেট সংরক্ষিত হয়েছে');
      case 'delete':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            backgroundColor: CollectionPalette.surfaceHigh,
            title: const Text('মুছে ফেলবেন?', style: TextStyle(fontSize: 15)),
            content: Text(
              '“${item.title}” মুছে যাবে। পরে ফেরত আনার সুযোগ থাকবে।',
              style: const TextStyle(fontSize: 12),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('না'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text(
                  'মুছুন',
                  style: TextStyle(color: CollectionPalette.accent),
                ),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          await _store.deleteItem(item.id);
          if (mounted) Navigator.of(context).pop(item);
        }
    }
  }

  // ---------------------------------------------------------------------------
  // Progress
  // ---------------------------------------------------------------------------

  Widget _progressSection(
    CollectionItem item,
    CollectionCategory? category,
    Color accent,
  ) {
    final key = category?.id ?? item.categoryId;
    final label = item.progressLabel(key);
    final hasProgress =
        label != null ||
        item.metadataNumber(MetadataKeys.totalPages) != null ||
        item.metadataNumber(MetadataKeys.totalEpisodes) != null ||
        item.metadataNumber(MetadataKeys.progressPercent) != null;
    if (!hasProgress) {
      return _CardShell(
        child: Row(
          children: [
            Expanded(
              child: Text(
                'অগ্রগতি ট্র্যাক করতে মোট পৃষ্ঠা/পর্ব/পার্সেন্ট যোগ করুন।',
                style: TextStyle(
                  color: AppTheme.of(context).textPrimary
                      .withValues(alpha: 0.5),
                  fontSize: 11.5,
                ),
              ),
            ),
            TextButton(
              onPressed: () => _openEditor(item),
              child: const Text('যোগ করুন', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
      );
    }

    final ratio = item.progressRatio;
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'অগ্রগতি',
                style: TextStyle(
                  color: AppTheme.of(context).textPrimary
                      .withValues(alpha: 0.7),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '${(ratio * 100).round()}%',
                style: TextStyle(
                  color: accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: AppTheme.of(context).textPrimary
                  .withValues(alpha: 0.07),
              color: accent,
            ),
          ),
          if (label != null) ...[
            SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: AppTheme.of(context).textPrimary.withValues(alpha: 0.5),
                fontSize: 10.5,
              ),
            ),
          ],
          const SizedBox(height: 10),
          _progressControls(item, key),
        ],
      ),
    );
  }

  Widget _progressControls(CollectionItem item, String key) {
    if (key == BuiltinKeys.book || key == BuiltinKeys.document) {
      return _stepper(
        label: 'বর্তমান পৃষ্ঠা',
        value: item.metadataNumber(MetadataKeys.currentPage)?.toInt() ?? 0,
        onChanged: (value) => _store.updateProgress(item, currentPage: value),
      );
    }
    if (key == BuiltinKeys.series || key == BuiltinKeys.anime) {
      return Column(
        children: [
          _stepper(
            label: 'দেখা পর্ব',
            value:
                item.metadataNumber(MetadataKeys.watchedEpisodes)?.toInt() ?? 0,
            onChanged: (value) =>
                _store.updateProgress(item, watchedEpisodes: value),
          ),
          _stepper(
            label: 'চলমান সিজন',
            value:
                item.metadataNumber(MetadataKeys.currentSeason)?.toInt() ?? 1,
            onChanged: (value) =>
                _store.updateProgress(item, currentSeason: value),
          ),
        ],
      );
    }
    if (key == BuiltinKeys.course) {
      return _stepper(
        label: 'সম্পন্ন পাঠ',
        value: item.metadataNumber(MetadataKeys.completedLessons)?.toInt() ?? 0,
        onChanged: (value) => _store.updateProgress(item, currentPage: value),
      );
    }
    return _stepper(
      label: 'অগ্রগতি (%)',
      value: item.metadataNumber(MetadataKeys.progressPercent)?.toInt() ?? 0,
      onChanged: (value) => _store.updateProgress(item, progressPercent: value),
      max: 100,
    );
  }

  Widget _stepper({
    required String label,
    required int value,
    required ValueChanged<double> onChanged,
    int max = 100000,
  }) {
    return Padding(
      padding: EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: AppTheme.of(context).textSecondary,
                fontSize: 11,
              ),
            ),
          ),
          _roundButton(
            icon: Icons.remove_rounded,
            onTap: value <= 0 ? null : () => onChanged((value - 1).toDouble()),
          ),
          SizedBox(
            width: 54,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.of(context).textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          _roundButton(
            icon: Icons.add_rounded,
            onTap: value >= max
                ? null
                : () => onChanged((value + 1).toDouble()),
          ),
        ],
      ),
    );
  }

  Widget _roundButton({required IconData icon, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: AppTheme.of(context).textPrimary.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          size: 16,
          color: onTap == null ? Colors.white24 : Colors.white70,
        ),
      ),
    );
  }

  Future<void> _logSession(
    CollectionItem item,
    CollectionCategory? category,
  ) async {
    final kind = _sessionKindFor(category?.id ?? item.categoryId);
    final amount = TextEditingController();
    final position = TextEditingController();
    final note = TextEditingController();
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: CollectionPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'সেশন যোগ করুন',
              style: TextStyle(
                color: AppTheme.of(context).textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(height: 12),
            TextField(
              controller: position,
              keyboardType: TextInputType.number,
              style: TextStyle(
                color: AppTheme.of(context).textPrimary,
                fontSize: 12,
              ),
              decoration: _decoration(
                kind == 'read'
                    ? 'পৃষ্ঠা নম্বর (পরে)'
                    : kind == 'play'
                    ? 'অগ্রগতি % (পরে)'
                    : 'পর্ব নম্বর (পরে)',
              ),
            ),
            SizedBox(height: 10),
            TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              style: TextStyle(
                color: AppTheme.of(context).textPrimary,
                fontSize: 12,
              ),
              decoration: _decoration(
                kind == 'read' ? 'পৃষ্ঠা পড়া হয়েছে' : 'মিনিট',
              ),
            ),
            SizedBox(height: 10),
            TextField(
              controller: note,
              style: TextStyle(
                color: AppTheme.of(context).textPrimary,
                fontSize: 12,
              ),
              decoration: _decoration('নোট (ঐচ্ছিক)'),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: CollectionPalette.primary,
              ),
              child: const Text('সেশন সংরক্ষণ'),
            ),
          ],
        ),
      ),
    );
    if (result != true) return;
    await _store.logSession(
      item,
      session: CollectionSession(
        id: const Uuid().v4(),
        kind: kind,
        at: DateTime.now(),
        amount: double.tryParse(amount.text.trim()),
        position: double.tryParse(position.text.trim()),
        note: note.text.trim().isEmpty ? null : note.text.trim(),
      ),
    );
    amount.dispose();
    position.dispose();
    note.dispose();
    _toast('সেশন যোগ হয়েছে');
  }

  static String _sessionKindFor(String key) {
    switch (key) {
      case BuiltinKeys.book:
      case BuiltinKeys.document:
      case BuiltinKeys.course:
        return 'read';
      case BuiltinKeys.game:
        return 'play';
      case BuiltinKeys.music:
        return 'listen';
      default:
        return 'watch';
    }
  }

  // ---------------------------------------------------------------------------
  // Metadata / text / quotes / tags / history
  // ---------------------------------------------------------------------------

  Widget _metadataSection(CollectionItem item, CollectionCategory? category) {
    if (category == null || category.fields.isEmpty) {
      return const SizedBox.shrink();
    }
    final rows = <Widget>[];
    for (final field in category.fields) {
      final value = item.metadata[field.key];
      if (value == null || '$value'.trim().isEmpty) continue;
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 100,
                child: Text(
                  field.label,
                  style: TextStyle(
                    color: AppTheme.of(context).textSecondary,
                    fontSize: 11,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  value is List ? value.join(', ') : '$value',
                  style: TextStyle(
                    color: AppTheme.of(context).textPrimary,
                    fontSize: 11.5,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 15,
                color: CollectionPalette.accent,
              ),
              const SizedBox(width: 6),
              Text(
                'তথ্য',
                style: TextStyle(
                  color: AppTheme.of(context).textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => _openEditor(item),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: const Text('সম্পাদনা', style: TextStyle(fontSize: 10.5)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ...rows,
        ],
      ),
    );
  }

  Widget _textSection(
    CollectionItem item, {
    required String title,
    required String? value,
    required IconData icon,
    required Future<void> Function(String) onEdit,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _CardShell(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: CollectionPalette.accent),
                SizedBox(width: 6),
                Text(
                  title,
                  style: TextStyle(
                    color: AppTheme.of(context).textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: () async {
                    final result = await _editText(
                      title: title,
                      initial: value ?? '',
                      maxLines: title == 'বিবরণ' ? 5 : 4,
                    );
                    if (result != null) await onEdit(result.trim());
                  },
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.edit_rounded,
                      size: 14,
                      color: AppTheme.of(context).textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 4),
            Text(
              (value ?? '').trim().isEmpty ? 'এখনো কিছু লেখা হয়নি' : value!,
              style: TextStyle(
                color: (value ?? '').trim().isEmpty
                    ? Colors.white30
                    : AppTheme.of(context).textPrimary.withValues(alpha: 0.8),
                fontSize: 11.5,
                height: 1.55,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quotesSection(CollectionItem item) {
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.format_quote_rounded,
                size: 16,
                color: CollectionPalette.gold,
              ),
              const SizedBox(width: 6),
              Text(
                'উদ্ধৃতি',
                style: TextStyle(
                  color: AppTheme.of(context).textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () async {
                  final text = await _editText(
                    title: 'নতুন উদ্ধৃতি',
                    initial: '',
                    maxLines: 3,
                  );
                  if (text == null || text.trim().isEmpty) return;
                  await _store.addQuote(item, text: text.trim());
                },
                icon: const Icon(Icons.add_rounded, size: 15),
                label: const Text('যোগ', style: TextStyle(fontSize: 10.5)),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  foregroundColor: CollectionPalette.gold,
                ),
              ),
            ],
          ),
          if (item.quotes.isEmpty)
            Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'বই/কোর্সের প্রিয় লাইন এখানে রাখুন।',
                style: TextStyle(
                  color: AppTheme.of(context).textSecondary,
                  fontSize: 10.5,
                ),
              ),
            )
          else
            for (final quote in item.quotes)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '“',
                      style: TextStyle(
                        color: CollectionPalette.gold,
                        fontSize: 18,
                        height: 1,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        quote.text,
                        style: TextStyle(
                          color: AppTheme.of(context).textSecondary,
                          fontSize: 11.5,
                          height: 1.5,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => _store.removeQuote(item, quote.id),
                      child: Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 13,
                          color: AppTheme.of(context).textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _tagsSection(CollectionItem item) {
    final controller = TextEditingController();
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ট্যাগ',
            style: TextStyle(
              color: AppTheme.of(context).textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in item.tags)
                Chip(
                  label: Text(tag, style: const TextStyle(fontSize: 10)),
                  backgroundColor: CollectionPalette.primary.withValues(
                    alpha: 0.12,
                  ),
                  side: const BorderSide(color: CollectionPalette.border),
                  deleteIcon: const Icon(Icons.close_rounded, size: 13),
                  onDeleted: () => _store.removeTag(item, tag),
                  visualDensity: VisualDensity.compact,
                ),
              SizedBox(
                width: 110,
                height: 30,
                child: TextField(
                  controller: controller,
                  style: TextStyle(
                    color: AppTheme.of(context).textPrimary,
                    fontSize: 11,
                  ),
                  decoration: InputDecoration(
                    hintText: '+ ট্যাগ',
                    hintStyle: TextStyle(
                      color: AppTheme.of(context).textSecondary,
                      fontSize: 10.5,
                    ),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 6),
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (value) {
                    _store.addTag(item, value);
                    controller.clear();
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _historySection(CollectionItem item) {
    if (item.sessions.isEmpty) return const SizedBox.shrink();
    final sessions = item.sessions.reversed.take(8).toList(growable: false);
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'সেশন হিস্ট্রি',
            style: TextStyle(
              color: AppTheme.of(context).textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (final session in sessions)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Icon(
                    Icons.history_rounded,
                    size: 13,
                    color: CollectionPalette.accent,
                  ),
                  SizedBox(width: 6),
                  Text(
                    DateFormat('d MMM, HH:mm').format(session.at),
                    style: TextStyle(
                      color: AppTheme.of(context).textSecondary,
                      fontSize: 10,
                    ),
                  ),
                  Spacer(),
                  Text(
                    _sessionLabel(session),
                    style: TextStyle(
                      color: AppTheme.of(context).textSecondary,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _sessionLabel(CollectionSession session) {
    final parts = <String>[];
    if (session.position != null) {
      parts.add('অবস্থান ${session.position!.toInt()}');
    }
    if (session.amount != null) {
      parts.add(
        session.kind == 'read'
            ? '${session.amount!.toInt()} পৃষ্ঠা'
            : '${session.amount!.toInt()} মিনিট',
      );
    }
    if (parts.isEmpty) parts.add(session.kind);
    return parts.join(' • ');
  }

  // ---------------------------------------------------------------------------
  // Actions that push other screens
  // ---------------------------------------------------------------------------

  Future<void> _openEditor(CollectionItem item) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CardEditorScreen(store: _store, item: item),
      ),
    );
    if (saved == true) {
      if (!mounted) return;
      final details = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => ItemEditorScreen(store: _store, item: item),
        ),
      );
      if (details == true) setState(() {});
    }
  }

  Future<void> _pickTemplate(CollectionItem item) async {
    final template = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            TemplatePickerScreen(store: _store, categoryId: item.categoryId),
      ),
    );
    if (template == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: CollectionPalette.surfaceHigh,
        title: const Text('টেমপ্লেট প্রয়োগ?', style: TextStyle(fontSize: 14)),
        content: const Text(
          'বর্তমান কার্ড ডিজাইনের বদলে নির্বাচিত টেমপ্লেট বসবে। '
          'আইটেমের তথ্য অপরিবর্তিত থাকবে।',
          style: TextStyle(fontSize: 12),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('না'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('হ্যাঁ'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _store.applyTemplateToItem(item, template);
    _toast('টেমপ্লেট প্রয়োগ হয়েছে');
  }

  Future<void> _aiMetadata(
    CollectionItem item,
    CollectionCategory? category,
  ) async {
    if (category == null) return;
    final draft = await showAiMetadataSheet(
      context,
      category: category,
      item: item,
    );
    if (draft == null || !mounted) return;
    for (final entry in draft.values.entries) {
      item.setMetadata(entry.key, entry.value);
    }
    if ((draft.description ?? '').isNotEmpty &&
        (item.description ?? '').isEmpty) {
      item.description = draft.description;
    }
    if ((draft.review ?? '').isNotEmpty) {
      item.review = draft.review;
    }
    item.verification = MetadataVerification(
      source: 'ai',
      fetchedAt: DateTime.now(),
      verified: true,
      confidence: draft.confidence,
      note: 'ব্যবহারকারী নিশ্চিত করেছেন',
    );
    await _store.saveItem(item);
    _toast('AI তথ্য প্রয়োগ হয়েছে');
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  InputDecoration _decoration(String label) => InputDecoration(
    labelText: label,
    labelStyle: TextStyle(
      fontSize: 11,
      color: AppTheme.of(context).textSecondary,
    ),
    filled: true,
    fillColor: AppTheme.of(context).textPrimary.withValues(alpha: 0.04),
    isDense: true,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: CollectionPalette.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: CollectionPalette.border),
    ),
  );

  Future<String?> _editText({
    required String title,
    required String initial,
    int maxLines = 3,
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: CollectionPalette.surfaceHigh,
        title: Text(title, style: TextStyle(fontSize: 14)),
        content: TextField(
          controller: controller,
          maxLines: maxLines,
          autofocus: true,
          style: TextStyle(
            color: AppTheme.of(context).textPrimary,
            fontSize: 12.5,
          ),
          decoration: _decoration('লিখুন'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('বাতিল'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('ঠিক আছে'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        backgroundColor: CollectionPalette.surfaceHigh,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

class _CardShell extends StatelessWidget {
  const _CardShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CollectionPalette.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: CollectionPalette.border),
      ),
      child: child,
    );
  }
}

/// Local alias so the detail screen can switch on stable built-in ids without
/// importing the seeding class everywhere.
class BuiltinKeys {
  BuiltinKeys._();

  static const book = 'book';
  static const document = 'document';
  static const course = 'course';
  static const series = 'series';
  static const anime = 'anime';
  static const game = 'game';
  static const music = 'music';
}

// Suppress unused import warning for File if the cover path helper is removed.
// ignore: unused_element
File? _unusedFile(String? path) => path == null ? null : File(path);

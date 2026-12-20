import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:image_picker/image_picker.dart';

import '../ai/ai_metadata_sheet.dart';
import '../models/category_field.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../providers/collection_store.dart';
import '../services/collection_image_store.dart';
import '../utils/collection_palette.dart';

/// Create / edit form for a universal collection item.
///
/// The field list comes entirely from the selected [CollectionCategory], so a
/// user-made category with custom fields works without new code.
class ItemEditorScreen extends StatefulWidget {
  const ItemEditorScreen({
    super.key,
    required this.store,
    this.item,
    this.initialCategoryId,
  });

  final CollectionStore store;
  final CollectionItem? item;
  final String? initialCategoryId;

  @override
  State<ItemEditorScreen> createState() => _ItemEditorScreenState();
}

class _ItemEditorScreenState extends State<ItemEditorScreen> {
  late final String _categoryId =
      widget.item?.categoryId ?? widget.initialCategoryId ?? '';
  late final CollectionCategory? _category = widget.store.categoryById(
    _categoryId,
  );

  late final TextEditingController _title = TextEditingController(
    text: widget.item?.title ?? '',
  );
  late final TextEditingController _subtitle = TextEditingController(
    text: widget.item?.subtitle ?? '',
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.item?.description ?? '',
  );
  final Map<String, TextEditingController> _textControllers = {};
  final Map<String, dynamic> _values = {};

  late String _status = widget.item?.status ?? CollectionStatus.planned;
  late double _rating = widget.item?.rating ?? 0;
  late List<String> _tags = List<String>.from(widget.item?.tags ?? const []);
  String? _coverPath;
  late String? _templateId =
      widget.item?.cardTemplateId ?? _category?.defaultTemplateId;
  final TextEditingController _tagInput = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _coverPath = widget.item?.coverImagePath;
    for (final field in _category?.fields ?? const <CategoryField>[]) {
      final value = widget.item?.metadata[field.key];
      if (value == null) continue;
      if (field.type.isTextual ||
          field.type == CategoryFieldType.number ||
          field.type == CategoryFieldType.integer) {
        _textControllers[field.key] = TextEditingController(text: '$value');
      } else {
        _values[field.key] = value;
      }
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _description.dispose();
    _tagInput.dispose();
    for (final controller in _textControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickCover() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    final path = await CollectionImageStore.importPickedFile(picked);
    if (path != null) setState(() => _coverPath = path);
  }

  Map<String, dynamic> _collectMetadata() {
    // category field-এর বাইরের তথ্য (লিংক, ISBN, বারকোড, অগ্রগতি) হারাবে না।
    final out = Map<String, dynamic>.from(
      widget.item?.metadata ?? const <String, dynamic>{},
    );
    for (final field in _category?.fields ?? const <CategoryField>[]) {
      dynamic raw;
      switch (field.type) {
        case CategoryFieldType.text:
        case CategoryFieldType.longText:
        case CategoryFieldType.number:
        case CategoryFieldType.integer:
        case CategoryFieldType.tags:
          raw = _textControllers[field.key]?.text;
        case CategoryFieldType.choice:
        case CategoryFieldType.date:
        case CategoryFieldType.boolean:
        case CategoryFieldType.rating:
          raw = _values[field.key];
      }
      final coerced = field.coerce(raw);
      if (coerced != null) out[field.key] = coerced;
    }
    return out;
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      _toast('শিরোনাম লিখুন');
      return;
    }
    // নতুন আইটেমে duplicate সতর্কতা — একই নাম/লিংক আগেই থাকলে জানায়।
    if (widget.item == null) {
      final duplicates = widget.store.duplicatesFor(title: title);
      if (duplicates.isNotEmpty && mounted) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text(
              'আগেই আছে মনে হচ্ছে',
              style: TextStyle(fontSize: 14),
            ),
            content: Text(
              '“${duplicates.first.item.title}” নামে আইটেম আগেই আছে। '
              'তবু যোগ করবেন?',
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('না'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('তবু যোগ করুন'),
              ),
            ],
          ),
        );
        if (proceed != true) return;
      }
    }
    setState(() => _saving = true);
    final metadata = _collectMetadata();
    try {
      final existing = widget.item;
      if (existing == null) {
        final created = await widget.store.createItem(
          categoryId: _categoryId,
          title: title,
          subtitle: _subtitle.text.trim().isEmpty
              ? null
              : _subtitle.text.trim(),
          coverImagePath: _coverPath,
          status: _status,
          metadata: metadata,
          tags: _tags,
          cardTemplateId: _templateId,
        );
        created.description = _description.text.trim().isEmpty
            ? null
            : _description.text.trim();
        created.rating = _rating <= 0 ? null : _rating;
        created.verification = MetadataVerification.manual;
        if (_status == CollectionStatus.completed) {
          created.completionDate ??= DateTime.now();
          created.startDate ??= DateTime.now();
        } else if (_status == CollectionStatus.inProgress) {
          created.startDate ??= DateTime.now();
        }
        await widget.store.saveItem(created);
        if (!mounted) return;
        Navigator.of(context).pop(created);
        return;
      }

      existing.title = title;
      existing.subtitle = _subtitle.text.trim().isEmpty
          ? null
          : _subtitle.text.trim();
      existing.description = _description.text.trim().isEmpty
          ? null
          : _description.text.trim();
      existing.coverImagePath = _coverPath;
      existing.metadata = metadata;
      existing.tags = List<String>.from(_tags);
      existing.rating = _rating <= 0 ? null : _rating;
      existing.status = _status;
      existing.cardTemplateId = _templateId;
      if (_status == CollectionStatus.completed) {
        existing.completionDate ??= DateTime.now();
        existing.startDate ??= DateTime.now();
      }
      await widget.store.saveItem(existing);
      if (!mounted) return;
      Navigator.of(context).pop(existing);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _aiDraft() async {
    final category = _category;
    if (category == null) return;
    final transient = CollectionItem(
      id: widget.item?.id ?? '__new__',
      categoryId: category.id,
      title: _title.text.trim().isEmpty ? 'শিরোনামহীন' : _title.text.trim(),
      subtitle: _subtitle.text.trim().isEmpty ? null : _subtitle.text.trim(),
      description: _description.text.trim().isEmpty
          ? null
          : _description.text.trim(),
    );
    final draft = await showAiMetadataSheet(
      context,
      category: category,
      item: transient,
    );
    if (draft == null || !mounted) return;
    setState(() {
      for (final entry in draft.values.entries) {
        final field = category.field(entry.key);
        if (field == null) continue;
        if (field.type.isTextual ||
            field.type == CategoryFieldType.number ||
            field.type == CategoryFieldType.integer) {
          _textControllers
                  .putIfAbsent(entry.key, () => TextEditingController())
                  .text =
              '${entry.value}';
        } else {
          _values[entry.key] = entry.value;
        }
      }
      if ((draft.description ?? '').isNotEmpty) {
        _description.text = draft.description!;
      }
    });
    _toast('AI ড্রাফট ফর্মে বসানো হয়েছে — যাচাই করে সংরক্ষণ করুন');
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        backgroundColor: CollectionPalette.surfaceHigh,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final category = _category;
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: c.textPrimary,
        title: Text(
          widget.item == null ? 'নতুন আইটেম' : 'আইটেম সম্পাদনা',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_rounded, size: 18),
            label: const Text('সংরক্ষণ'),
            style: TextButton.styleFrom(
              foregroundColor: CollectionPalette.accent,
            ),
          ),
        ],
      ),
      body: AppBackground(
        child: category == null
            ? Center(
                child: Text(
                  'ক্যাটাগরি পাওয়া যায়নি',
                  style: TextStyle(color: AppTheme.of(context).textSecondary),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                children: [
                  _coverPicker(category),
                  const SizedBox(height: 14),
                  _textField(_title, 'শিরোনাম *', maxLines: 1),
                  const SizedBox(height: 10),
                  _textField(_subtitle, 'সাবটাইটেল', maxLines: 1),
                  const SizedBox(height: 10),
                  _textField(_description, 'বিবরণ', maxLines: 3),
                  const SizedBox(height: 16),
                  const _SectionLabel('অবস্থা'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final status in CollectionStatus.all)
                        ChoiceChip(
                          label: Text(
                            CollectionStatus.label(status),
                            style: TextStyle(fontSize: 11),
                          ),
                          selected: _status == status,
                          onSelected: (_) => setState(() => _status = status),
                          selectedColor: CollectionPalette.primary.withValues(
                            alpha: 0.25,
                          ),
                          backgroundColor: AppTheme.of(context).textPrimary
                              .withValues(alpha: 0.04),
                          labelStyle: TextStyle(
                            color: _status == status
                                ? Colors.white
                                : Colors.white54,
                          ),
                          side: BorderSide(
                            color: _status == status
                                ? CollectionPalette.borderStrong
                                : CollectionPalette.border,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _SectionLabel(
                    'রেটিং  ${_rating <= 0 ? '—' : _rating.toStringAsFixed(1)}/৫',
                  ),
                  Slider(
                    value: _rating,
                    max: 5,
                    divisions: 10,
                    activeColor: CollectionPalette.gold,
                    inactiveColor: Colors.white12,
                    label: _rating.toStringAsFixed(1),
                    onChanged: (value) => setState(() => _rating = value),
                  ),
                  const SizedBox(height: 8),
                  const _SectionLabel('ট্যাগ'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tag in _tags)
                        Chip(
                          label: Text(
                            tag,
                            style: const TextStyle(fontSize: 10),
                          ),
                          backgroundColor: CollectionPalette.primary.withValues(
                            alpha: 0.12,
                          ),
                          side: const BorderSide(
                            color: CollectionPalette.border,
                          ),
                          deleteIcon: const Icon(Icons.close_rounded, size: 14),
                          onDeleted: () => setState(() => _tags.remove(tag)),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                  SizedBox(height: 6),
                  TextField(
                    controller: _tagInput,
                    style: TextStyle(
                      color: AppTheme.of(context).textPrimary,
                      fontSize: 12,
                    ),
                    decoration: _decoration('নতুন ট্যাগ লিখে Enter চাপুন'),
                    onSubmitted: (value) {
                      final clean = value.trim();
                      if (clean.isNotEmpty && !_tags.contains(clean)) {
                        setState(() => _tags = [..._tags, clean]);
                      }
                      _tagInput.clear();
                    },
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: _SectionLabel(
                          '${category.name} ফিল্ড',
                          icon: Icons.tune_rounded,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _aiDraft,
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                        label: const Text(
                          'AI ড্রাফট',
                          style: TextStyle(fontSize: 11),
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: CollectionPalette.purple,
                        ),
                      ),
                    ],
                  ),
                  if (category.fields.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        'এই ক্যাটাগরিতে কোনো ফিল্ড নেই — ক্যাটাগরি এডিটরে যোগ করুন।',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.of(context).textSecondary,
                        ),
                      ),
                    )
                  else
                    for (final field in category.fields) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _field(field),
                      ),
                    ],
                  const SizedBox(height: 10),
                  const _SectionLabel(
                    'টেমপ্লেট',
                    icon: Icons.dashboard_customize_rounded,
                  ),
                  _templateSelector(category),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('সংরক্ষণ করুন'),
                    style: FilledButton.styleFrom(
                      backgroundColor: CollectionPalette.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _coverPicker(CollectionCategory category) {
    return Row(
      children: [
        GestureDetector(
          onTap: _pickCover,
          child: Container(
            width: 92,
            height: 120,
            decoration: BoxDecoration(
              color: AppTheme.of(context).textPrimary.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: CollectionPalette.border),
            ),
            child: _coverPath == null
                ? Icon(
                    Icons.add_photo_alternate_outlined,
                    color: category.color,
                  )
                : ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(_coverPath!),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.broken_image_outlined,
                        color: AppTheme.of(context).textSecondary,
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'কভার / পোস্টার',
                style: TextStyle(
                  color: AppTheme.of(context).textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'ছবি শুধু ফাইলে রাখা হয়, Hive-এ নয়। মুছে গেলেও আইটেম নষ্ট হয় না।',
                style: TextStyle(
                  color: AppTheme.of(context).textPrimary
                      .withValues(alpha: 0.45),
                  fontSize: 10.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: _pickCover,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: const BorderSide(color: CollectionPalette.border),
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: const Text(
                      'ছবি বাছুন',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                  if (_coverPath != null) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => setState(() => _coverPath = null),
                      style: TextButton.styleFrom(
                        foregroundColor: CollectionPalette.accent,
                        minimumSize: const Size(0, 32),
                      ),
                      child: const Text('সরান', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _templateSelector(CollectionCategory category) {
    final templates = widget.store.templatesFor(category.id);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.of(context).textPrimary.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: CollectionPalette.border),
      ),
      child: DropdownButton<String>(
        value: templates.any((t) => t.id == _templateId) ? _templateId : null,
        isExpanded: true,
        hint: Text(
          'ডিফল্ট টেমপ্লেট',
          style: TextStyle(
            fontSize: 12,
            color: AppTheme.of(context).textSecondary,
          ),
        ),
        dropdownColor: CollectionPalette.surfaceHigh,
        style: TextStyle(color: AppTheme.of(context).textPrimary, fontSize: 12),
        underline: const SizedBox.shrink(),
        items: [
          for (final template in templates)
            DropdownMenuItem(
              value: template.id,
              child: Text(
                template.name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ),
        ],
        onChanged: (value) => setState(() => _templateId = value),
      ),
    );
  }

  Widget _field(CategoryField field) {
    switch (field.type) {
      case CategoryFieldType.choice:
        final selected = _values[field.key];
        final validChoices = field.options.contains(selected) ? selected : null;
        return DropdownButtonFormField<String>(
          initialValue: validChoices,
          items: [
            for (final option in field.options)
              DropdownMenuItem(
                value: option,
                child: Text(option, style: const TextStyle(fontSize: 12)),
              ),
          ],
          onChanged: (value) => setState(() => _values[field.key] = value),
          decoration: _decoration(field.label),
          dropdownColor: CollectionPalette.surfaceHigh,
          style: TextStyle(
            color: AppTheme.of(context).textPrimary,
            fontSize: 12,
          ),
        );
      case CategoryFieldType.boolean:
        final value = _values[field.key] == true;
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(
            field.label,
            style: TextStyle(
              color: AppTheme.of(context).textSecondary,
              fontSize: 12,
            ),
          ),
          value: value,
          activeThumbColor: CollectionPalette.accent,
          onChanged: (v) => setState(() => _values[field.key] = v),
        );
      case CategoryFieldType.date:
        final value = _values[field.key];
        DateTime? parsed = value is String ? DateTime.tryParse(value) : null;
        return InkWell(
          onTap: () async {
            final now = DateTime.now();
            final picked = await showDatePicker(
              context: context,
              initialDate: parsed ?? now,
              firstDate: DateTime(1900),
              lastDate: DateTime(now.year + 5),
            );
            if (picked != null) {
              setState(() => _values[field.key] = picked.toIso8601String());
            }
          },
          child: InputDecorator(
            decoration: _decoration(field.label),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    parsed == null
                        ? 'তারিখ বাছুন'
                        : parsed.toIso8601String().substring(0, 10),
                    style: TextStyle(
                      color: parsed == null ? Colors.white38 : Colors.white,
                      fontSize: 12,
                    ),
                  ),
                ),
                Icon(
                  Icons.calendar_month_rounded,
                  size: 16,
                  color: AppTheme.of(context).textSecondary,
                ),
              ],
            ),
          ),
        );
      case CategoryFieldType.rating:
        final value = (_values[field.key] as num?)?.toDouble() ?? 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${field.label}  ${value.toStringAsFixed(1)}',
              style: TextStyle(
                color: AppTheme.of(context).textSecondary,
                fontSize: 11,
              ),
            ),
            Slider(
              value: value,
              max: 5,
              divisions: 10,
              activeColor: CollectionPalette.gold,
              inactiveColor: Colors.white12,
              onChanged: (v) => setState(() => _values[field.key] = v),
            ),
          ],
        );
      case CategoryFieldType.tags:
        final controller = _textControllers.putIfAbsent(
          field.key,
          () => TextEditingController(),
        );
        return TextField(
          controller: controller,
          style: TextStyle(
            color: AppTheme.of(context).textPrimary,
            fontSize: 12,
          ),
          decoration: _decoration('${field.label} (কমা দিয়ে আলাদা করুন)'),
        );
      case CategoryFieldType.text:
      case CategoryFieldType.longText:
      case CategoryFieldType.number:
      case CategoryFieldType.integer:
        final controller = _textControllers.putIfAbsent(
          field.key,
          () => TextEditingController(),
        );
        return TextField(
          controller: controller,
          style: TextStyle(
            color: AppTheme.of(context).textPrimary,
            fontSize: 12,
          ),
          keyboardType:
              field.type == CategoryFieldType.number ||
                  field.type == CategoryFieldType.integer
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          maxLines: field.type == CategoryFieldType.longText ? 3 : 1,
          decoration: _decoration(
            field.hint == null ? field.label : '${field.label} — ${field.hint}',
          ),
        );
    }
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    int maxLines = 1,
  }) {
    return TextField(
      controller: controller,
      style: TextStyle(color: AppTheme.of(context).textPrimary, fontSize: 13),
      maxLines: maxLines,
      decoration: _decoration(label),
    );
  }

  InputDecoration _decoration(String label) => InputDecoration(
    labelText: label,
    labelStyle: TextStyle(
      fontSize: 11.5,
      color: AppTheme.of(context).textSecondary,
    ),
    filled: true,
    fillColor: AppTheme.of(context).textPrimary.withValues(alpha: 0.035),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: CollectionPalette.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: CollectionPalette.border),
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: CollectionPalette.accent),
            SizedBox(width: 5),
          ],
          Text(
            text,
            style: TextStyle(
              color: AppTheme.of(context).textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

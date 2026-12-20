import 'package:flutter/material.dart';

import '../models/category_field.dart';
import '../models/collection_category.dart';
import '../providers/collection_store.dart';
import '../utils/collection_icons.dart';
import '../utils/collection_palette.dart';

/// Create / edit a collection category.
///
/// Everything the universal item screen needs is configured here: name, icon,
/// accent colour, custom fields and the default card template. No code is
/// generated — fields are data.
class CategoryEditorScreen extends StatefulWidget {
  const CategoryEditorScreen({
    super.key,
    required this.store,
    this.category,
  });

  final CollectionStore store;

  /// `null` → create a new custom category.
  final CollectionCategory? category;

  @override
  State<CategoryEditorScreen> createState() => _CategoryEditorScreenState();
}

class _CategoryEditorScreenState extends State<CategoryEditorScreen> {
  late final TextEditingController _name =
      TextEditingController(text: widget.category?.name ?? '');
  late String _iconKey = widget.category?.iconKey ?? 'folder';
  late int _colorValue =
      widget.category?.colorValue ?? _colors.first.toARGB32();
  late final List<CategoryField> _fields =
      List<CategoryField>.from(widget.category?.fields ?? const []);
  late String? _defaultTemplateId = widget.category?.defaultTemplateId;
  bool _saving = false;

  static const _colors = <Color>[
    CollectionPalette.primary,
    CollectionPalette.deepRed,
    CollectionPalette.accent,
    CollectionPalette.gold,
    CollectionPalette.purple,
    Color(0xFF4FC3F7),
    Color(0xFF81C784),
    Color(0xFFFF8A65),
    Color(0xFFFF80AB),
    Color(0xFF9E9E9E),
    Color(0xFF4DB6AC),
    Color(0xFFA1887F),
  ];

  bool get _isNew => widget.category == null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      _toast('ক্যাটাগরির নাম লিখুন');
      return;
    }
    setState(() => _saving = true);
    try {
      final existing = widget.category;
      if (existing == null) {
        final created = await widget.store.createCategory(
          name: name,
          iconKey: _iconKey,
          colorValue: _colorValue,
          fields: _fields,
        );
        created.defaultTemplateId = _defaultTemplateId;
        await widget.store.updateCategory(created);
        if (!mounted) return;
        Navigator.of(context).pop(created);
      } else {
        existing.name = name;
        existing.iconKey = _iconKey;
        existing.colorValue = _colorValue;
        existing.fields = List<CategoryField>.from(_fields);
        existing.defaultTemplateId = _defaultTemplateId;
        await widget.store.updateCategory(existing);
        if (!mounted) return;
        Navigator.of(context).pop(existing);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final templates = widget.store.allTemplates;
    final selectedTemplate = widget.store.templateById(_defaultTemplateId);

    return Scaffold(
      backgroundColor: CollectionPalette.background,
      appBar: AppBar(
        backgroundColor: CollectionPalette.surface,
        title: Text(
          _isNew ? 'নতুন ক্যাটাগরি' : 'ক্যাটাগরি সম্পাদনা',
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
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
        children: [
          _preview(),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: _decoration('ক্যাটাগরির নাম *'),
          ),
          const SizedBox(height: 20),
          const _SectionLabel('আইকন'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final key in CollectionIcons.keys)
                GestureDetector(
                  onTap: () => setState(() => _iconKey = key),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: _iconKey == key
                          ? CollectionPalette.primary.withValues(alpha: 0.2)
                          : Colors.white.withValues(alpha: 0.035),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: _iconKey == key
                            ? CollectionPalette.borderStrong
                            : CollectionPalette.border,
                      ),
                    ),
                    child: Icon(
                      CollectionIcons.of(key),
                      size: 20,
                      color: _iconKey == key
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.55),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const _SectionLabel('রঙ'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final color in _colors)
                GestureDetector(
                  onTap: () => setState(() => _colorValue = color.toARGB32()),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _colorValue == color.toARGB32()
                            ? Colors.white
                            : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              const Expanded(
                child: _SectionLabel('কাস্টম ফিল্ড', icon: Icons.tune_rounded),
              ),
              TextButton.icon(
                onPressed: _addField,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text(
                  'ফিল্ড যোগ',
                  style: TextStyle(fontSize: 11),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: CollectionPalette.accent,
                  minimumSize: const Size(0, 32),
                ),
              ),
            ],
          ),
          if (_fields.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'কোনো ফিল্ড নেই। আইটেম ফর্মে শুধু শিরোনাম, বিবরণ, রেটিং ও ট্যাগ থাকবে।',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.4),
                  fontSize: 11,
                  height: 1.5,
                ),
              ),
            )
          else
            for (var i = 0; i < _fields.length; i++)
              _fieldTile(i, _fields[i]),
          const SizedBox(height: 22),
          const _SectionLabel(
            'ডিফল্ট কার্ড টেমপ্লেট',
            icon: Icons.dashboard_customize_rounded,
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: CollectionPalette.border),
            ),
            child: DropdownButton<String?>(
              value: templates.any((t) => t.id == _defaultTemplateId)
                  ? _defaultTemplateId
                  : null,
              isExpanded: true,
              hint: const Text(
                'কোনো নির্দিষ্ট টেমপ্লেট নেই',
                style: TextStyle(fontSize: 12, color: Colors.white38),
              ),
              dropdownColor: CollectionPalette.surfaceHigh,
              style: const TextStyle(color: Colors.white, fontSize: 12),
              underline: const SizedBox.shrink(),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('নির্বাচন করা নেই'),
                ),
                for (final template in templates)
                  DropdownMenuItem<String?>(
                    value: template.id,
                    child: Text(
                      template.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => _defaultTemplateId = value),
            ),
          ),
          if (selectedTemplate != null) ...[
            const SizedBox(height: 6),
            Text(
              selectedTemplate.description.isEmpty
                  ? 'নতুন আইটেম এই টেমপ্লেট দিয়ে শুরু হবে।'
                  : selectedTemplate.description,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.4),
                fontSize: 10.5,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 26),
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
    );
  }

  Widget _preview() {
    final color = Color(_colorValue);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: CollectionPalette.surfaceGradient(tint: color),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withValues(alpha: 0.35)),
            ),
            child: Icon(CollectionIcons.of(_iconKey), color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _name.text.trim().isEmpty ? 'ক্যাটাগরির নাম' : _name.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_fields.length}টি ফিল্ড • প্রিভিউ',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.45),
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

  Widget _fieldTile(int index, CategoryField field) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: CollectionPalette.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: CollectionPalette.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        field.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (field.required)
                      const Padding(
                        padding: EdgeInsets.only(left: 4),
                        child: Text(
                          '*',
                          style: TextStyle(
                            color: CollectionPalette.accent,
                            fontSize: 12,
                          ),
                        ),
                      ),
                  ],
                ),
                Text(
                  '${_typeLabel(field.type)} • ${field.key}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 9.5,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: index == 0 ? null : () => _moveField(index, -1),
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
            color: Colors.white54,
            disabledColor: Colors.white12,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed:
                index == _fields.length - 1 ? null : () => _moveField(index, 1),
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            color: Colors.white54,
            disabledColor: Colors.white12,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () => _editField(index),
            icon: const Icon(Icons.edit_rounded),
            color: CollectionPalette.accent,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () => setState(() => _fields.removeAt(index)),
            icon: const Icon(Icons.delete_outline_rounded),
            color: Colors.white38,
          ),
        ],
      ),
    );
  }

  void _moveField(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _fields.length) return;
    setState(() {
      final field = _fields.removeAt(index);
      _fields.insert(target, field);
    });
  }

  Future<void> _addField() async {
    final field = await showDialog<CategoryField>(
      context: context,
      builder: (_) => _FieldEditorSheet(
        field: null,
        usedKeys: _fields.map((f) => f.key).toSet(),
      ),
    );
    if (field == null) return;
    setState(() => _fields.add(field));
  }

  Future<void> _editField(int index) async {
    final field = await showDialog<CategoryField>(
      context: context,
      builder: (_) => _FieldEditorSheet(
        field: _fields[index],
        usedKeys: _fields
            .where((f) => f.key != _fields[index].key)
            .map((f) => f.key)
            .toSet(),
      ),
    );
    if (field == null) return;
    setState(() => _fields[index] = field);
  }

  static String _typeLabel(CategoryFieldType type) {
    switch (type) {
      case CategoryFieldType.text:
        return 'লেখা';
      case CategoryFieldType.longText:
        return 'বড় লেখা';
      case CategoryFieldType.number:
        return 'সংখ্যা';
      case CategoryFieldType.integer:
        return 'পূর্ণসংখ্যা';
      case CategoryFieldType.date:
        return 'তারিখ';
      case CategoryFieldType.boolean:
        return 'হ্যাঁ/না';
      case CategoryFieldType.rating:
        return 'রেটিং';
      case CategoryFieldType.choice:
        return 'তালিকা থেকে বাছাই';
      case CategoryFieldType.tags:
        return 'ট্যাগ';
    }
  }

  InputDecoration _decoration(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 11.5, color: Colors.white54),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.035),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: CollectionPalette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: CollectionPalette.border),
        ),
      );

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

// -----------------------------------------------------------------------------
// Field editor
// -----------------------------------------------------------------------------

class _FieldEditorSheet extends StatefulWidget {
  const _FieldEditorSheet({required this.field, required this.usedKeys});

  final CategoryField? field;
  final Set<String> usedKeys;

  @override
  State<_FieldEditorSheet> createState() => _FieldEditorSheetState();
}

class _FieldEditorSheetState extends State<_FieldEditorSheet> {
  late final TextEditingController _label =
      TextEditingController(text: widget.field?.label ?? '');
  late final TextEditingController _hint =
      TextEditingController(text: widget.field?.hint ?? '');
  late final TextEditingController _options =
      TextEditingController(text: (widget.field?.options ?? const []).join(', '));
  late CategoryFieldType _type =
      widget.field?.type ?? CategoryFieldType.text;
  late bool _required = widget.field?.required ?? false;
  late bool _showOnCard = widget.field?.showOnCard ?? true;

  @override
  void dispose() {
    _label.dispose();
    _hint.dispose();
    _options.dispose();
    super.dispose();
  }

  void _submit() {
    final label = _label.text.trim();
    if (label.isEmpty) return;
    final key = widget.field?.key ?? _generateKey(label);
    final options = _options.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    Navigator.of(context).pop(
      CategoryField(
        key: key,
        label: label,
        type: _type,
        options: _type == CategoryFieldType.choice ? options : const [],
        required: _required,
        hint: _hint.text.trim().isEmpty ? null : _hint.text.trim(),
        showOnCard: _showOnCard,
      ),
    );
  }

  String _generateKey(String label) {
    var base = 'field_${DateTime.now().millisecondsSinceEpoch % 100000}';
    if (widget.usedKeys.contains(base)) {
      base = '${base}_${widget.usedKeys.length}';
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: CollectionPalette.surfaceHigh,
      title: Text(
        widget.field == null ? 'নতুন ফিল্ড' : 'ফিল্ড সম্পাদনা',
        style: const TextStyle(fontSize: 14),
      ),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _label,
                autofocus: true,
                style: const TextStyle(color: Colors.white, fontSize: 12.5),
                decoration: _decoration('ফিল্ডের নাম (বাংলা)'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<CategoryFieldType>(
                initialValue: _type,
                dropdownColor: CollectionPalette.surfaceHigh,
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: _decoration('টাইপ'),
                items: [
                  for (final type in CategoryFieldType.values)
                    DropdownMenuItem(
                      value: type,
                      child: Text(_typeLabel(type)),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _type = value);
                },
              ),
              if (_type == CategoryFieldType.choice) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _options,
                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  decoration: _decoration('অপশন (কমা দিয়ে আলাদা করুন)'),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _hint,
                style: const TextStyle(color: Colors.white, fontSize: 12.5),
                decoration: _decoration('হিন্ট (ঐচ্ছিক)'),
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'আবশ্যক ফিল্ড',
                  style: TextStyle(fontSize: 12, color: Colors.white70),
                ),
                value: _required,
                activeThumbColor: CollectionPalette.accent,
                onChanged: (value) => setState(() => _required = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'কার্ডে ব্যবহারযোগ্য',
                  style: TextStyle(fontSize: 12, color: Colors.white70),
                ),
                value: _showOnCard,
                activeThumbColor: CollectionPalette.accent,
                onChanged: (value) => setState(() => _showOnCard = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('বাতিল'),
        ),
        TextButton(
          onPressed: _submit,
          child: const Text(
            'ঠিক আছে',
            style: TextStyle(color: CollectionPalette.accent),
          ),
        ),
      ],
    );
  }

  static String _typeLabel(CategoryFieldType type) {
    switch (type) {
      case CategoryFieldType.text:
        return 'লেখা';
      case CategoryFieldType.longText:
        return 'বড় লেখা';
      case CategoryFieldType.number:
        return 'সংখ্যা';
      case CategoryFieldType.integer:
        return 'পূর্ণসংখ্যা';
      case CategoryFieldType.date:
        return 'তারিখ';
      case CategoryFieldType.boolean:
        return 'হ্যাঁ/না';
      case CategoryFieldType.rating:
        return 'রেটিং';
      case CategoryFieldType.choice:
        return 'তালিকা থেকে বাছাই';
      case CategoryFieldType.tags:
        return 'ট্যাগ';
    }
  }

  InputDecoration _decoration(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 11, color: Colors.white54),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: CollectionPalette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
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
    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: CollectionPalette.accent),
          const SizedBox(width: 5),
        ],
        Text(
          text,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

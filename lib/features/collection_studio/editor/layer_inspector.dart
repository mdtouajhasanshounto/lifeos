import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/card_design.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../services/collection_image_store.dart';
import '../utils/collection_icons.dart';
import '../utils/collection_palette.dart';
import 'card_editor_controller.dart';

/// Property sheet for the selected layer (or the canvas background when no
/// layer is selected).
class LayerInspector extends StatelessWidget {
  const LayerInspector({
    super.key,
    required this.controller,
    this.category,
    this.item,
  });

  final CardEditorController controller;
  final CollectionCategory? category;
  final CollectionItem? item;

  static const _colors = <int>[
    0xFFFFFFFF,
    0xFF0A0E14,
    0xFF1B222C,
    0xFFFF3B5C,
    0xFFFF5470,
    0xFFD90429,
    0xFFFFC400,
    0xFFB388FF,
    0xFF4FC3F7,
    0xFF81C784,
    0xFFFF8A65,
    0xFFFF80AB,
    0xFF9E9E9E,
  ];

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final layer = controller.selectedLayer;
        return Container(
          color: CollectionPalette.surface,
          child: layer == null
              ? _backgroundPanel(context)
              : _layerPanel(context, layer),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Background
  // ---------------------------------------------------------------------------

  Widget _backgroundPanel(BuildContext context) {
    final design = controller.design;
    final hasGradient =
        design.gradientStart != null && design.gradientEnd != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        const _PanelTitle(
          icon: Icons.wallpaper_rounded,
          title: 'কার্ড ব্যাকগ্রাউন্ড',
          subtitle: 'কোনো লেয়ার নির্বাচন করা নেই',
        ),
        const SizedBox(height: 14),
        const _Label('সলিড রঙ'),
        _ColorRow(
          selected: hasGradient ? null : design.background,
          onPick: (color) => controller.setBackgroundColor(color),
        ),
        const SizedBox(height: 16),
        const _Label('গ্রেডিয়েন্ট প্রিসেট'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in _gradients)
              GestureDetector(
                onTap: () => controller.setGradient(
                  preset.$1,
                  preset.$2,
                  angle: design.gradientAngle,
                ),
                child: Container(
                  width: 54,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      Color(preset.$1),
                      Color(preset.$2),
                    ]),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: hasGradient &&
                              design.gradientStart == preset.$1 &&
                              design.gradientEnd == preset.$2
                          ? Colors.white
                          : Colors.transparent,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (hasGradient)
          _Slider(
            label: 'গ্রেডিয়েন্ট অ্যাঙ্গেল',
            value: design.gradientAngle,
            min: 0,
            max: 360,
            suffix: '°',
            onChanged: controller.setGradientAngle,
          ),
        const SizedBox(height: 12),
        const _Label('ব্যাকগ্রাউন্ড ছবি'),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _pickBackgroundImage(context),
                icon: const Icon(Icons.image_rounded, size: 16),
                label: const Text('ছবি বাছুন'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: CollectionPalette.border),
                ),
              ),
            ),
            if (design.backgroundImagePath != null) ...[
              const SizedBox(width: 8),
              IconButton(
                onPressed: () => controller.setBackgroundImage(null),
                icon: const Icon(Icons.delete_outline_rounded),
                color: CollectionPalette.accent,
              ),
            ],
          ],
        ),
        if (design.backgroundImagePath != null) ...[
          _Slider(
            label: 'ছবির অস্পষ্টতা',
            value: design.backgroundImageOpacity,
            onChanged: controller.setBackgroundImageOpacity,
          ),
          _Slider(
            label: 'কালো ওভারলে',
            value: design.backgroundOverlay,
            onChanged: controller.setBackgroundOverlay,
          ),
        ],
        const SizedBox(height: 12),
        Text(
          'ক্যানভাস ${design.width.toInt()} × ${design.height.toInt()} '
          '(স্ক্রিন অনুযায়ী স্কেল হয়)',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.35),
            fontSize: 10.5,
          ),
        ),
      ],
    );
  }

  Future<void> _pickBackgroundImage(BuildContext context) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    final path = await CollectionImageStore.importPickedFile(picked);
    if (path != null) controller.setBackgroundImage(path);
  }

  static const _gradients = <(int, int)>[
    (0xFF1B222C, 0xFF0A0E14),
    (0xFFD90429, 0xFF0A0E14),
    (0xFFFF3B5C, 0xFF5E0B1B),
    (0xFFB388FF, 0xFF140C24),
    (0xFFFFC400, 0xFF3A2400),
    (0xFF4FC3F7, 0xFF06212C),
    (0xFF0A0E14, 0xFF1B222C),
  ];

  // ---------------------------------------------------------------------------
  // Layer
  // ---------------------------------------------------------------------------

  Widget _layerPanel(BuildContext context, CardLayer layer) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        _PanelTitle(
          icon: _iconFor(layer.type),
          title: layer.name,
          subtitle: _typeLabel(layer.type),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _toggleButton(
                icon: layer.visible
                    ? Icons.visibility_rounded
                    : Icons.visibility_off_rounded,
                active: layer.visible,
                onTap: () =>
                    controller.updateLayer(layer.copyWith(visible: !layer.visible)),
              ),
              _toggleButton(
                icon: layer.locked
                    ? Icons.lock_rounded
                    : Icons.lock_open_rounded,
                active: layer.locked,
                onTap: () =>
                    controller.updateLayer(layer.copyWith(locked: !layer.locked)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _TextBox(
          label: 'লেয়ারের নাম',
          value: layer.name,
          onSubmitted: (value) {
            if (value.trim().isEmpty) return;
            controller.updateLayer(layer.copyWith(name: value.trim()));
          },
        ),
        if (layer.type == CardLayerType.text ||
            layer.type == CardLayerType.badge)
          ..._textControls(layer),
        if (layer.type == CardLayerType.image) ..._imageControls(context, layer),
        if (layer.type == CardLayerType.shape) ..._shapeControls(layer),
        if (layer.type == CardLayerType.icon) ..._iconControls(context, layer),
        if (layer.type == CardLayerType.rating) ..._ratingControls(layer),
        const SizedBox(height: 8),
        const Divider(color: CollectionPalette.border, height: 24),
        const _Label('অবস্থান ও আকার'),
        Row(
          children: [
            Expanded(
              child: _NumberField(
                label: 'X',
                value: layer.x,
                onChanged: (v) => controller.updateLayer(layer.copyWith(x: v)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _NumberField(
                label: 'Y',
                value: layer.y,
                onChanged: (v) => controller.updateLayer(layer.copyWith(y: v)),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: _NumberField(
                label: 'প্রস্থ',
                value: layer.width,
                onChanged: (v) => controller.updateLayer(
                  layer.copyWith(width: v.clamp(16, 2000)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _NumberField(
                label: 'উচ্চতা',
                value: layer.height,
                onChanged: (v) => controller.updateLayer(
                  layer.copyWith(height: v.clamp(16, 2000)),
                ),
              ),
            ),
          ],
        ),
        _Slider(
          label: 'ঘোরানো',
          value: layer.rotation,
          min: -45,
          max: 45,
          suffix: '°',
          onChanged: (v) => controller.updateLayer(layer.copyWith(rotation: v)),
        ),
        _Slider(
          label: 'অস্বচ্ছতা',
          value: layer.opacity,
          onChanged: (v) => controller.updateLayer(layer.copyWith(opacity: v)),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _ActionButton(
                icon: Icons.flip_to_front_rounded,
                label: 'উপরে',
                onTap: () => controller.bringToFront(layer.id),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ActionButton(
                icon: Icons.flip_to_back_rounded,
                label: 'নিচে',
                onTap: () => controller.sendToBack(layer.id),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _ActionButton(
                icon: Icons.copy_rounded,
                label: 'কপি',
                onTap: () => controller.duplicateLayer(layer.id),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ActionButton(
                icon: Icons.delete_outline_rounded,
                label: 'মুছুন',
                danger: true,
                onTap: () => controller.removeLayer(layer.id),
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _textControls(CardLayer layer) {
    final binds = <String, String>{
      '': 'কোনো ডেটা নয় (স্থির লেখা)',
      'title': 'শিরোনাম',
      'subtitle': 'সাবটাইটেল',
      'description': 'বর্ণনা',
      'review': 'রিভিউ',
      'notes': 'নোট',
      'status': 'স্ট্যাটাস',
      'rating': 'রেটিং',
      'progress': 'অগ্রগতি',
      'year': 'বছর',
      'quote': 'উদ্ধৃতি',
      'tags': 'ট্যাগ',
      'category': 'ক্যাটাগরি',
      'playtime': 'প্লেটাইম',
      'season': 'সিজন',
      'episode': 'পর্ব',
    };
    for (final field in category?.cardFields ?? const []) {
      binds['meta.${field.key}'] = field.label;
    }
    if (layer.bind != null &&
        layer.bind!.isNotEmpty &&
        !binds.containsKey(layer.bind)) {
      binds[layer.bind!] = layer.bind!;
    }

    return [
      _Dropdown<String>(
        label: 'ডেটা বাইন্ডিং',
        value: layer.bind ?? '',
        items: [
          for (final entry in binds.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: (value) => controller.updateLayer(
          value == null || value.isEmpty
              ? layer.copyWith(clearBind: true)
              : layer.copyWith(bind: value),
        ),
      ),
      _TextBox(
        label: 'ফলব্যাক লেখা (ডেটা না থাকলে)',
        value: layer.text ?? '',
        onSubmitted: (value) =>
            controller.updateLayer(layer.copyWith(text: value)),
      ),
      _Slider(
        label: 'ফন্ট সাইজ',
        value: layer.fontSize ?? 16,
        min: 8,
        max: 72,
        divisions: 64,
        onChanged: (v) => controller.updateLayer(layer.copyWith(fontSize: v)),
      ),
      _Dropdown<int>(
        label: 'ফন্ট ওয়েট',
        value: (layer.fontWeight ?? 400).clamp(100, 900),
        items: const [
          DropdownMenuItem(value: 300, child: Text('হালকা')),
          DropdownMenuItem(value: 400, child: Text('সাধারণ')),
          DropdownMenuItem(value: 500, child: Text('মাঝারি')),
          DropdownMenuItem(value: 600, child: Text('সেমিবোল্ড')),
          DropdownMenuItem(value: 700, child: Text('বোল্ড')),
          DropdownMenuItem(value: 800, child: Text('এক্সট্রা বোল্ড')),
          DropdownMenuItem(value: 900, child: Text('ব্ল্যাক')),
        ],
        onChanged: (v) {
          if (v == null) return;
          controller.updateLayer(layer.copyWith(fontWeight: v));
        },
      ),
      _Dropdown<String>(
        label: 'অ্যালাইনমেন্ট',
        value: layer.align ?? 'left',
        items: const [
          DropdownMenuItem(value: 'left', child: Text('বাম')),
          DropdownMenuItem(value: 'center', child: Text('মধ্য')),
          DropdownMenuItem(value: 'right', child: Text('ডান')),
        ],
        onChanged: (v) {
          if (v == null) return;
          controller.updateLayer(layer.copyWith(align: v));
        },
      ),
      const _Label('লেখার রঙ'),
      _ColorRow(
        selected: layer.color,
        onPick: (color) => controller.updateLayer(layer.copyWith(color: color)),
      ),
      _Slider(
        label: 'সর্বোচ্চ লাইন',
        value: (layer.maxLines ?? 2).toDouble(),
        min: 1,
        max: 6,
        divisions: 5,
        onChanged: (v) =>
            controller.updateLayer(layer.copyWith(maxLines: v.round())),
      ),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: const Text(
          'সব বড় হাতের অক্ষরে',
          style: TextStyle(fontSize: 12, color: Colors.white70),
        ),
        value: layer.upperCase,
        activeThumbColor: CollectionPalette.accent,
        onChanged: (v) =>
            controller.updateLayer(layer.copyWith(upperCase: v)),
      ),
    ];
  }

  List<Widget> _imageControls(BuildContext context, CardLayer layer) {
    return [
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _pickLayerImage(layer),
              icon: const Icon(Icons.image_rounded, size: 16),
              label: const Text('ছবি বাছুন'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: CollectionPalette.border),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => controller.updateLayer(
                layer.copyWith(
                  bind: 'cover',
                  clearImage: true,
                ),
              ),
              icon: const Icon(Icons.bookmark_border_rounded, size: 16),
              label: const Text('আইটেম কভার'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: CollectionPalette.border),
              ),
            ),
          ),
        ],
      ),
      if (layer.imagePath != null)
        TextButton.icon(
          onPressed: () =>
              controller.updateLayer(layer.copyWith(clearImage: true)),
          icon: const Icon(Icons.delete_outline_rounded, size: 16),
          label: const Text('নির্দিষ্ট ছবি সরান'),
          style: TextButton.styleFrom(foregroundColor: CollectionPalette.accent),
        ),
      _Dropdown<String>(
        label: 'ছবি ফিট',
        value: layer.fit ?? 'cover',
        items: const [
          DropdownMenuItem(value: 'cover', child: Text('ভরে দিন')),
          DropdownMenuItem(value: 'contain', child: Text('পুরোটা দেখান')),
          DropdownMenuItem(value: 'fill', child: Text('টেনে ভরান')),
        ],
        onChanged: (v) {
          if (v == null) return;
          controller.updateLayer(layer.copyWith(fit: v));
        },
      ),
      _Slider(
        label: 'কোণা গোলাকার',
        value: layer.radius,
        min: 0,
        max: 60,
        onChanged: (v) => controller.updateLayer(layer.copyWith(radius: v)),
      ),
    ];
  }

  Future<void> _pickLayerImage(CardLayer layer) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    final path = await CollectionImageStore.importPickedFile(picked);
    if (path != null) {
      controller.updateLayer(layer.copyWith(imagePath: path, clearBind: true));
    }
  }

  List<Widget> _shapeControls(CardLayer layer) {
    return [
      _Dropdown<String>(
        label: 'আকৃতি',
        value: layer.shape ?? 'rect',
        items: const [
          DropdownMenuItem(value: 'rect', child: Text('আয়তক্ষেত্র')),
          DropdownMenuItem(value: 'rounded', child: Text('গোলাকার কোণা')),
          DropdownMenuItem(value: 'circle', child: Text('বৃত্ত')),
        ],
        onChanged: (v) {
          if (v == null) return;
          controller.updateLayer(layer.copyWith(shape: v));
        },
      ),
      const _Label('রঙ'),
      _ColorRow(
        selected: layer.color,
        onPick: (color) => controller.updateLayer(layer.copyWith(color: color)),
      ),
      _Slider(
        label: 'কোণা গোলাকার',
        value: layer.radius,
        min: 0,
        max: 60,
        onChanged: (v) => controller.updateLayer(layer.copyWith(radius: v)),
      ),
      _Slider(
        label: 'বর্ডার',
        value: layer.borderWidth,
        min: 0,
        max: 8,
        onChanged: (v) => controller.updateLayer(
          layer.copyWith(
            borderWidth: v,
            borderColor: layer.borderColor ?? 0xFFFFFFFF,
          ),
        ),
      ),
      _Slider(
        label: 'শ্যাডো ব্লার',
        value: layer.shadowBlur,
        min: 0,
        max: 40,
        onChanged: (v) => controller.updateLayer(
          layer.copyWith(
            shadowBlur: v,
            shadowColor: layer.shadowColor ?? 0x66000000,
            shadowY: layer.shadowY == 0 ? 4 : layer.shadowY,
          ),
        ),
      ),
    ];
  }

  List<Widget> _iconControls(BuildContext context, CardLayer layer) {
    return [
      const _Label('আইকন'),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final key in CollectionIcons.keys.take(14))
            GestureDetector(
              onTap: () => controller.updateLayer(layer.copyWith(iconKey: key)),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: layer.iconKey == key
                      ? CollectionPalette.primary.withValues(alpha: 0.25)
                      : Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  CollectionIcons.of(key),
                  size: 18,
                  color: layer.iconKey == key
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.6),
                ),
              ),
            ),
        ],
      ),
      _Slider(
        label: 'আইকন সাইজ',
        value: layer.iconSize ?? layer.height,
        min: 8,
        max: 120,
        onChanged: (v) => controller.updateLayer(layer.copyWith(iconSize: v)),
      ),
      const _Label('রঙ'),
      _ColorRow(
        selected: layer.color,
        onPick: (color) => controller.updateLayer(layer.copyWith(color: color)),
      ),
    ];
  }

  List<Widget> _ratingControls(CardLayer layer) {
    return [
      _Dropdown<String>(
        label: 'রেটিং স্টাইল',
        value: layer.ratingStyle ?? 'stars',
        items: const [
          DropdownMenuItem(value: 'stars', child: Text('তারা')),
          DropdownMenuItem(value: 'score', child: Text('স্কোর')),
          DropdownMenuItem(value: 'bar', child: Text('বার')),
        ],
        onChanged: (v) {
          if (v == null) return;
          controller.updateLayer(layer.copyWith(ratingStyle: v));
        },
      ),
      _Slider(
        label: 'সর্বোচ্চ রেটিং',
        value: layer.ratingMax,
        min: 1,
        max: 10,
        divisions: 9,
        onChanged: (v) => controller.updateLayer(layer.copyWith(ratingMax: v)),
      ),
      const _Label('রঙ'),
      _ColorRow(
        selected: layer.color,
        onPick: (color) => controller.updateLayer(layer.copyWith(color: color)),
      ),
    ];
  }

  static IconData _iconFor(CardLayerType type) {
    switch (type) {
      case CardLayerType.text:
        return Icons.text_fields_rounded;
      case CardLayerType.image:
        return Icons.image_rounded;
      case CardLayerType.shape:
        return Icons.crop_square_rounded;
      case CardLayerType.icon:
        return Icons.emoji_emotions_outlined;
      case CardLayerType.rating:
        return Icons.star_rounded;
      case CardLayerType.badge:
        return Icons.label_rounded;
    }
  }

  static String _typeLabel(CardLayerType type) {
    switch (type) {
      case CardLayerType.text:
        return 'লেখা';
      case CardLayerType.image:
        return 'ছবি';
      case CardLayerType.shape:
        return 'আকৃতি';
      case CardLayerType.icon:
        return 'আইকন';
      case CardLayerType.rating:
        return 'রেটিং';
      case CardLayerType.badge:
        return 'ব্যাজ';
    }
  }

  static Widget _toggleButton({
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return IconButton(
      onPressed: onTap,
      iconSize: 18,
      visualDensity: VisualDensity.compact,
      icon: Icon(
        icon,
        color: active ? CollectionPalette.accent : Colors.white38,
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Small building blocks
// -----------------------------------------------------------------------------

class _PanelTitle extends StatelessWidget {
  const _PanelTitle({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: CollectionPalette.accent),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.4),
                    fontSize: 10.5,
                  ),
                ),
            ],
          ),
        ),
        if (trailing != null) ?trailing,
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.55),
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ColorRow extends StatelessWidget {
  const _ColorRow({required this.selected, required this.onPick});

  final int? selected;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: LayerInspector._colors.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final value = LayerInspector._colors[index];
          final active = selected != null &&
              (selected! & 0xFFFFFF) == (value & 0xFFFFFF);
          return GestureDetector(
            onTap: () => onPick(value),
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: Color(value),
                shape: BoxShape.circle,
                border: Border.all(
                  color: active ? Colors.white : Colors.white24,
                  width: active ? 2.5 : 1,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Slider extends StatelessWidget {
  const _Slider({
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.suffix = '',
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;
  final int? divisions;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(min, max).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: 11,
                ),
              ),
            ),
            Text(
              '${clamped.toStringAsFixed(clamped == clamped.roundToDouble() ? 0 : 1)}$suffix',
              style: const TextStyle(
                color: CollectionPalette.accent,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            activeTrackColor: CollectionPalette.primary,
            inactiveTrackColor: Colors.white12,
            thumbColor: Colors.white,
          ),
          child: Slider(
            value: clamped,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: DropdownButtonFormField<T>(
        initialValue: items.any((i) => i.value == value) ? value : null,
        items: items,
        onChanged: onChanged,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(
            fontSize: 11,
            color: CollectionPalette.accent,
          ),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: CollectionPalette.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: CollectionPalette.border),
          ),
        ),
        dropdownColor: CollectionPalette.surfaceHigh,
        style: const TextStyle(color: Colors.white, fontSize: 12.5),
      ),
    );
  }
}

class _TextBox extends StatefulWidget {
  const _TextBox({
    required this.label,
    required this.value,
    required this.onSubmitted,
  });

  final String label;
  final String value;
  final ValueChanged<String> onSubmitted;

  @override
  State<_TextBox> createState() => _TextBoxState();
}

class _TextBoxState extends State<_TextBox> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant _TextBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && widget.value != _controller.text) {
      _controller.text = widget.value;
    }
  }

  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        style: const TextStyle(color: Colors.white, fontSize: 12.5),
        decoration: InputDecoration(
          labelText: widget.label,
          labelStyle: const TextStyle(
            fontSize: 11,
            color: CollectionPalette.accent,
          ),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: CollectionPalette.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: CollectionPalette.border),
          ),
        ),
        onSubmitted: widget.onSubmitted,
        onEditingComplete: () {
          widget.onSubmitted(_controller.text);
          _focus.unfocus();
        },
      ),
    );
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return _TextBox(
      label: label,
      value: value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1),
      onSubmitted: (raw) {
        final parsed = double.tryParse(raw.replaceAll(',', '.'));
        if (parsed != null) onChanged(parsed);
      },
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? CollectionPalette.accent : Colors.white70;
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 15),
      label: Text(label, style: const TextStyle(fontSize: 11.5)),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(
          color: danger
              ? CollectionPalette.accent.withValues(alpha: 0.4)
              : CollectionPalette.border,
        ),
        padding: const EdgeInsets.symmetric(vertical: 8),
      ),
    );
  }
}

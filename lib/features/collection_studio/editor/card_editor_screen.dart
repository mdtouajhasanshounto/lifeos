import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../ai/ai_design_sheet.dart';
import '../models/card_design.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../providers/collection_store.dart';
import '../services/collection_image_store.dart';
import '../utils/collection_icons.dart';
import '../utils/collection_palette.dart';
import '../widgets/card_renderer.dart';
import 'card_editor_controller.dart';
import 'layer_canvas.dart';
import 'layer_inspector.dart';

/// Layer-based visual card editor with undo/redo, drag/resize and AI assist.
class CardEditorScreen extends StatefulWidget {
  const CardEditorScreen({
    super.key,
    required this.store,
    required this.item,
  });

  final CollectionStore store;
  final CollectionItem item;

  @override
  State<CardEditorScreen> createState() => _CardEditorScreenState();
}

class _CardEditorScreenState extends State<CardEditorScreen> {
  late final CollectionCategory? _category =
      widget.store.categoryById(widget.item.categoryId);
  late final CardEditorController _controller =
      CardEditorController(_initialDesign());
  bool _saving = false;

  CardDesign _initialDesign() {
    final existing = widget.item.cardDesign;
    if (existing != null) return existing.detached();
    final template = widget.store.templateById(
      widget.item.cardTemplateId ?? _category?.defaultTemplateId,
    );
    if (template != null) {
      final design = template.instantiateDesign();
      design.name = '${widget.item.title} কার্ড';
      return design;
    }
    return CardDesign(
      id: 'design_${DateTime.now().microsecondsSinceEpoch}',
      name: '${widget.item.title} কার্ড',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.store.saveItemDesign(widget.item, _controller.design);
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.of(context).pop(true);
  }

  Future<void> _addImage() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    final path = await CollectionImageStore.importPickedFile(picked);
    if (!mounted) return;
    final layer = _controller.newImageLayer();
    _controller.addLayer(
      path == null ? layer : layer.copyWith(imagePath: path, clearBind: true),
    );
  }

  Future<void> _openAi() async {
    final design = await showAiDesignSheet(
      context,
      category: _category ??
          CollectionCategory(
            id: widget.item.categoryId,
            name: 'কালেকশন',
            iconKey: 'folder',
            colorValue: 0xFFFF3B5C,
          ),
      item: widget.item,
      base: _controller.design,
    );
    if (design == null || !mounted) return;
    _controller.replaceDesign(design);
    _toast('AI ডিজাইন প্রয়োগ হয়েছে — চাইলে সম্পাদনা করুন');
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
    return Scaffold(
      backgroundColor: CollectionPalette.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 760;
            return Column(
              children: [
                _header(),
                Expanded(
                  child: wide
                      ? Row(
                          children: [
                            Expanded(child: _canvasArea()),
                            SizedBox(
                              width: 330,
                              child: LayerInspector(
                                controller: _controller,
                                category: _category,
                                item: widget.item,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          children: [
                            Expanded(child: _canvasArea()),
                            SizedBox(
                              height: constraints.maxHeight * 0.42,
                              child: LayerInspector(
                                controller: _controller,
                                category: _category,
                                item: widget.item,
                              ),
                            ),
                          ],
                        ),
                ),
                _toolbar(),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: CollectionPalette.border)),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _controller.design.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '${_controller.design.layers.length}টি লেয়ার • '
                  '${widget.item.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5, color: Colors.white54),
                ),
              ],
            ),
          ),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => Row(
              children: [
                IconButton(
                  onPressed: _controller.canUndo ? _controller.undo : null,
                  icon: const Icon(Icons.undo_rounded, size: 20),
                  color: Colors.white,
                  disabledColor: Colors.white24,
                  tooltip: 'আনডু',
                ),
                IconButton(
                  onPressed: _controller.canRedo ? _controller.redo : null,
                  icon: const Icon(Icons.redo_rounded, size: 20),
                  color: Colors.white,
                  disabledColor: Colors.white24,
                  tooltip: 'রিডু',
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _openAi,
            icon: const Icon(Icons.auto_awesome_rounded, size: 20),
            color: CollectionPalette.gold,
            tooltip: 'AI ডিজাইন',
          ),
          const SizedBox(width: 4),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: CollectionPalette.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              minimumSize: const Size(0, 36),
            ),
            child: _saving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text(
                    'সংরক্ষণ',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _canvasArea() {
    return Container(
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CollectionPalette.border),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: LayerCanvas(
                controller: _controller,
                item: widget.item,
                category: _category,
              ),
            ),
          ),
          Positioned(
            left: 10,
            bottom: 8,
            child: Text(
              'টেনে সরান • কোণা থেকে রিসাইজ • ট্যাপে সিলেক্ট',
              style: TextStyle(
                fontSize: 9.5,
                color: Colors.white.withValues(alpha: 0.3),
              ),
            ),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: Row(
              children: [
                _MiniIconButton(
                  icon: Icons.layers_rounded,
                  tooltip: 'লেয়ার তালিকা',
                  onTap: _showLayerList,
                ),
                const SizedBox(width: 6),
                _MiniIconButton(
                  icon: Icons.dashboard_customize_rounded,
                  tooltip: 'টেমপ্লেট পরিবর্তন',
                  onTap: _chooseTemplate,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolbar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: const BoxDecoration(
        color: CollectionPalette.surface,
        border: Border(top: BorderSide(color: CollectionPalette.border)),
      ),
      child: SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            _tool(Icons.title_rounded, 'লেখা', () {
              _controller.addLayer(_controller.newTextLayer());
            }),
            _tool(Icons.notes_rounded, 'সাবটাইটেল', () {
              _controller.addLayer(_controller.newSubtitleLayer());
            }),
            _tool(Icons.image_rounded, 'ছবি', _addImage),
            _tool(Icons.crop_square_rounded, 'আকৃতি', () {
              _controller.addLayer(_controller.newShapeLayer());
            }),
            _tool(Icons.emoji_emotions_outlined, 'আইকন', () {
              _controller.addLayer(_controller.newIconLayer());
            }),
            _tool(Icons.star_rounded, 'রেটিং', () {
              _controller.addLayer(_controller.newRatingLayer());
            }),
            _tool(Icons.label_rounded, 'ব্যাজ', () {
              _controller.addLayer(_controller.newBadgeLayer());
            }),
            _tool(Icons.layers_rounded, 'তালিকা', _showLayerList),
          ],
        ),
      ),
    );
  }

  Widget _tool(IconData icon, String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: CollectionPalette.border),
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: CollectionPalette.accent),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(color: Colors.white70, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Layer list
  // ---------------------------------------------------------------------------

  void _showLayerList() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: CollectionPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final layers = _controller.design.layers;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.layers_rounded,
                        size: 18,
                        color: CollectionPalette.accent,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'লেয়ার তালিকা (নিচ → উপরে)',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${layers.length}',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: SizedBox(
                      height: 340,
                      child: layers.isEmpty
                          ? const Center(
                              child: Text(
                                'এখনো কোনো লেয়ার নেই',
                                style: TextStyle(
                                  color: Colors.white38,
                                  fontSize: 12,
                                ),
                              ),
                            )
                          : ReorderableListView.builder(
                              buildDefaultDragHandles: false,
                              itemCount: layers.length,
                              onReorderItem: (oldIndex, newIndex) {
                                _controller.moveLayer(oldIndex, newIndex);
                              },
                              itemBuilder: (context, index) {
                                final layer = layers[index];
                                final selected =
                                    _controller.selectedLayerId == layer.id;
                                return Container(
                                  key: ValueKey(layer.id),
                                  margin: const EdgeInsets.only(bottom: 6),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? CollectionPalette.primary
                                            .withValues(alpha: 0.12)
                                        : Colors.white.withValues(alpha: 0.03),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: selected
                                          ? CollectionPalette.borderStrong
                                          : CollectionPalette.border,
                                    ),
                                  ),
                                  child: ListTile(
                                    dense: true,
                                    onTap: () => _controller.select(layer.id),
                                    leading: Icon(
                                      _layerIcon(layer.type),
                                      size: 17,
                                      color: selected
                                          ? CollectionPalette.accent
                                          : Colors.white54,
                                    ),
                                    title: Text(
                                      layer.name,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                      ),
                                    ),
                                    subtitle: Text(
                                      layer.bind == null
                                          ? layer.type.name
                                          : '${layer.type.name} • ${layer.bind}',
                                      style: const TextStyle(
                                        fontSize: 9.5,
                                        color: Colors.white38,
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          iconSize: 16,
                                          onPressed: () =>
                                              _controller.updateLayer(
                                            layer.copyWith(
                                              visible: !layer.visible,
                                            ),
                                          ),
                                          icon: Icon(
                                            layer.visible
                                                ? Icons.visibility_rounded
                                                : Icons.visibility_off_rounded,
                                            color: layer.visible
                                                ? Colors.white54
                                                : Colors.white24,
                                          ),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          iconSize: 16,
                                          onPressed: () =>
                                              _controller.updateLayer(
                                            layer.copyWith(
                                              locked: !layer.locked,
                                            ),
                                          ),
                                          icon: Icon(
                                            layer.locked
                                                ? Icons.lock_rounded
                                                : Icons.lock_open_rounded,
                                            color: layer.locked
                                                ? CollectionPalette.gold
                                                : Colors.white24,
                                          ),
                                        ),
                                        ReorderableDragStartListener(
                                          index: index,
                                          child: const Padding(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            child: Icon(
                                              Icons.drag_handle_rounded,
                                              size: 18,
                                              color: Colors.white38,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _chooseTemplate() async {
    final templates = widget.store.templatesFor(widget.item.categoryId);
    if (templates.isEmpty) {
      _toast('এই ক্যাটাগরির জন্য কোনো টেমপ্লেট নেই');
      return;
    }
    final picked = await showModalBottomSheet<CardDesign>(
      context: context,
      backgroundColor: CollectionPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'টেমপ্লেট থেকে শুরু করুন',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 320,
                child: GridView.builder(
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    childAspectRatio: 0.62,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: templates.length,
                  itemBuilder: (context, index) {
                    final template = templates[index];
                    return GestureDetector(
                      onTap: () {
                        final design = template.instantiateDesign();
                        design.name = '${widget.item.title} কার্ড';
                        Navigator.of(context).pop(design);
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CardRenderer(
                              design: template.design,
                              item: widget.item,
                              category: _category,
                            ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: Container(
                                padding: const EdgeInsets.all(5),
                                color: Colors.black.withValues(alpha: 0.6),
                                child: Text(
                                  template.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 8.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) {
      _controller.replaceDesign(picked);
      _toast('টেমপ্লেট লোড হয়েছে');
    }
  }

  static IconData _layerIcon(CardLayerType type) {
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

  // ignore: unused_element
  static String _iconLabel(String key) => CollectionIcons.label(key);
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: CollectionPalette.border),
          ),
          child: Icon(icon, size: 16, color: Colors.white70),
        ),
      ),
    );
  }
}

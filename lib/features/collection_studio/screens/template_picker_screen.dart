import 'package:flutter/material.dart';

import '../models/card_template.dart';
import '../providers/collection_store.dart';
import '../utils/collection_palette.dart';
import '../widgets/card_renderer.dart';
import '../widgets/empty_state.dart';

/// Template chooser used by the item detail screen and the category editor.
///
/// Returns the picked [CardTemplate] through `Navigator.pop`. Built-in and
/// user-saved templates are shown in separate sections so the shipped families
/// stay easy to find.
class TemplatePickerScreen extends StatefulWidget {
  const TemplatePickerScreen({
    super.key,
    required this.store,
    required this.categoryId,
  });

  final CollectionStore store;
  final String categoryId;

  @override
  State<TemplatePickerScreen> createState() => _TemplatePickerScreenState();
}

class _TemplatePickerScreenState extends State<TemplatePickerScreen> {
  @override
  Widget build(BuildContext context) {
    final category = widget.store.categoryById(widget.categoryId);
    final templates = widget.store.templatesFor(widget.categoryId);
    final builtins =
        templates.where((t) => t.isBuiltin).toList(growable: false);
    final custom =
        templates.where((t) => !t.isBuiltin).toList(growable: false);
    final defaultId = category?.defaultTemplateId;

    return Scaffold(
      backgroundColor: CollectionPalette.background,
      appBar: AppBar(
        backgroundColor: CollectionPalette.surface,
        title: const Text(
          'কার্ড টেমপ্লেট',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      body: templates.isEmpty
          ? CollectionEmptyState(
              icon: Icons.dashboard_customize_outlined,
              title: 'এই ক্যাটাগরির জন্য টেমপ্লেট নেই',
              message: 'একটি আইটেমের কার্ড ডিজাইন তৈরি করে "টেমপ্লেট হিসেবে '
                  'রাখুন" দিয়ে নিজের টেমপ্লেট যোগ করতে পারেন।',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
              children: [
                if (category != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: category.color.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.dashboard_customize_rounded,
                            size: 17,
                            color: category.color,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${category.name} — টেমপ্লেট বাছুন। প্রয়োগের পর '
                            'আইটেমের তথ্য অপরিবর্তিত থাকবে।',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.55),
                              fontSize: 11,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (builtins.isNotEmpty) ..._section(
                  title: 'বিল্ট-ইন টেমপ্লেট',
                  templates: builtins,
                  defaultId: defaultId,
                ),
                if (custom.isNotEmpty) ..._section(
                  title: 'আমার টেমপ্লেট',
                  templates: custom,
                  defaultId: defaultId,
                ),
              ],
            ),
    );
  }

  List<Widget> _section({
    required String title,
    required List<CardTemplate> templates,
    required String? defaultId,
  }) {
    return [
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 10),
        child: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: 0.57,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: templates.length,
        itemBuilder: (context, index) {
          final template = templates[index];
          return _TemplateTile(
            template: template,
            isDefault: template.id == defaultId,
            onTap: () => Navigator.of(context).pop(template),
            onDelete: template.isBuiltin
                ? null
                : () => _confirmDelete(template),
          );
        },
      ),
      const SizedBox(height: 14),
    ];
  }

  Future<void> _confirmDelete(CardTemplate template) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: CollectionPalette.surfaceHigh,
        title: const Text('টেমপ্লেট মুছবেন?', style: TextStyle(fontSize: 14)),
        content: Text(
          '“${template.name}” মুছে যাবে। এটি ব্যবহার করা কার্ডগুলো '
          'অপরিবর্তিত থাকবে।',
          style: const TextStyle(fontSize: 12, height: 1.5),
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
    if (confirmed != true) return;
    await widget.store.deleteTemplate(template);
    if (mounted) setState(() {});
  }
}

class _TemplateTile extends StatelessWidget {
  const _TemplateTile({
    required this.template,
    required this.isDefault,
    required this.onTap,
    this.onDelete,
  });

  final CardTemplate template;
  final bool isDefault;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: CollectionPalette.surface,
                border: Border.all(
                  color: isDefault
                      ? CollectionPalette.borderStrong
                      : CollectionPalette.border,
                  width: isDefault ? 1.5 : 1,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CardRenderer(design: template.design),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xD9000000)],
                  ),
                ),
                child: Text(
                  template.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
              ),
            ),
            if (isDefault)
              Positioned(
                top: 6,
                left: 6,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: CollectionPalette.gold.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: CollectionPalette.gold.withValues(alpha: 0.5),
                    ),
                  ),
                  child: const Text(
                    'ডিফল্ট',
                    style: TextStyle(
                      color: CollectionPalette.gold,
                      fontSize: 7.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            if (onDelete != null)
              Positioned(
                top: 4,
                right: 4,
                child: GestureDetector(
                  onTap: onDelete,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.delete_outline_rounded,
                      size: 13,
                      color: CollectionPalette.accent,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

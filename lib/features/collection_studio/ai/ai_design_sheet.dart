import 'package:flutter/material.dart';

import '../models/card_design.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../utils/collection_palette.dart';
import '../widgets/card_renderer.dart';
import 'collection_ai_designer.dart';

/// AI card designer sheet.
///
/// Flow: describe → generate → preview → user confirms. Nothing is saved until
/// the user taps "প্রয়োগ করুন"; the returned design is applied by the caller.
Future<CardDesign?> showAiDesignSheet(
  BuildContext context, {
  required CollectionCategory category,
  required CollectionItem item,
  required CardDesign base,
}) {
  return showModalBottomSheet<CardDesign>(
    context: context,
    isScrollControlled: true,
    backgroundColor: CollectionPalette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => _AiDesignSheet(
      category: category,
      item: item,
      base: base,
    ),
  );
}

class _AiDesignSheet extends StatefulWidget {
  const _AiDesignSheet({
    required this.category,
    required this.item,
    required this.base,
  });

  final CollectionCategory category;
  final CollectionItem item;
  final CardDesign base;

  @override
  State<_AiDesignSheet> createState() => _AiDesignSheetState();
}

class _AiDesignSheetState extends State<_AiDesignSheet> {
  final TextEditingController _prompt = TextEditingController();
  bool _loading = false;
  String? _error;
  CardDesign? _result;

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });
    final result = await CollectionAiCardDesigner.design(
      category: widget.category,
      item: widget.item,
      base: widget.base,
      prompt: _prompt.text,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = result.error;
      _result = result.design;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 16, 18, 18 + bottom),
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
                    Icons.auto_awesome_rounded,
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
                        'AI কার্ড ডিজাইনার',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'বর্ণনা দিন → ডিজাইন দেখুন → নিশ্চিত করে সংরক্ষণ করুন',
                        style: TextStyle(fontSize: 10.5, color: Colors.white54),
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
            TextField(
              controller: _prompt,
              maxLines: 3,
              minLines: 2,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText:
                    'যেমন: সিনেমার পোস্টারের মতো গাঢ় লাল গ্রেডিয়েন্ট, বড় টাইটেল, '
                    'নিচে বছর ও রেটিং',
                hintStyle: const TextStyle(fontSize: 12, color: Colors.white38),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.04),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: CollectionPalette.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: CollectionPalette.border),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _loading ? null : _generate,
                    icon: _loading
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: Text(_loading ? 'তৈরি হচ্ছে…' : 'AI দিয়ে ডিজাইন'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: CollectionPalette.accent,
                      side: const BorderSide(color: CollectionPalette.borderStrong),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: CollectionPalette.deepRed.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: CollectionPalette.deepRed.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: CollectionPalette.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 118,
                    child: AspectRatio(
                      aspectRatio: _result!.aspectRatio,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: CardRenderer(
                          design: _result!,
                          item: widget.item,
                          category: widget.category,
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
                          _result!.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_result!.layers.length}টি লেয়ার তৈরি হয়েছে। '
                          'প্রয়োগের পর আপনি নিজে সাইজ/রঙ বদলাতে পারবেন।',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: () =>
                              Navigator.of(context).pop(_result),
                          icon: const Icon(Icons.check_rounded, size: 16),
                          label: const Text('প্রয়োগ করুন'),
                          style: FilledButton.styleFrom(
                            backgroundColor: CollectionPalette.primary,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'AI শুধু JSON ডিজাইন দেয় — কোনো কোড চলে না, ছবি/URL ডাউনলোড হয় না। '
              'AI বন্ধ থাকলে নিজে লেয়ার যোগ করে ডিজাইন করুন।',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.35),
                fontSize: 10,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

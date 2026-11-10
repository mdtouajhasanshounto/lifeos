import 'package:flutter/material.dart';

import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../utils/collection_palette.dart';
import 'collection_ai_metadata.dart';

/// AI metadata draft sheet with an explicit confirmation step.
Future<AiMetadataDraft?> showAiMetadataSheet(
  BuildContext context, {
  required CollectionCategory category,
  required CollectionItem item,
}) {
  return showModalBottomSheet<AiMetadataDraft>(
    context: context,
    isScrollControlled: true,
    backgroundColor: CollectionPalette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => _AiMetadataSheet(category: category, item: item),
  );
}

class _AiMetadataSheet extends StatefulWidget {
  const _AiMetadataSheet({required this.category, required this.item});

  final CollectionCategory category;
  final CollectionItem item;

  @override
  State<_AiMetadataSheet> createState() => _AiMetadataSheetState();
}

class _AiMetadataSheetState extends State<_AiMetadataSheet> {
  bool _loading = false;
  String? _error;
  AiMetadataDraft? _draft;

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
      _draft = null;
    });
    final draft = await CollectionAiMetadataService.draft(
      category: widget.category,
      item: widget.item,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _draft = draft;
      if (draft == null) {
        _error = 'AI থেকে বৈধ কোনো তথ্য পাওয়া যায়নি। অনলাইন AI/কী '
            'কনফিগার করা আছে কি না দেখুন, অথবা নিজে লিখুন।';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_fix_high_rounded,
                    color: CollectionPalette.purple,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'AI মেটাডেটা ড্রাফট',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white54),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'AI যা দেবে তা শুধু ড্রাফট। আপনি নিশ্চিত না করলে কিছুই সংরক্ষণ হবে না।',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: 11,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _loading ? null : _generate,
                icon: _loading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_fix_high_rounded, size: 16),
                label: Text(_loading ? 'খোঁজা হচ্ছে…' : 'AI দিয়ে খুঁজে নিন'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: CollectionPalette.purple,
                  side: const BorderSide(color: CollectionPalette.borderStrong),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: CollectionPalette.accent,
                    fontSize: 11.5,
                    height: 1.5,
                  ),
                ),
              ],
              if (draft != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: CollectionPalette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final entry in draft.values.entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 96,
                                child: Text(
                                  widget.category
                                          .field(entry.key)
                                          ?.label ??
                                      entry.key,
                                  style: const TextStyle(
                                    color: Colors.white54,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  '${entry.value}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if ((draft.review ?? '').isNotEmpty) ...[
                        const Divider(color: CollectionPalette.border),
                        const Text(
                          'রিভিউ',
                          style: TextStyle(
                            color: CollectionPalette.accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          draft.review!,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).pop(draft),
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: const Text('নিশ্চিত করে প্রয়োগ করুন'),
                  style: FilledButton.styleFrom(
                    backgroundColor: CollectionPalette.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

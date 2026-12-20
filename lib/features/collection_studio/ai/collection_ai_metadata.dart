import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../services/ai_enhancer.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';

/// AI-drafted metadata. Never written to storage without user confirmation.
class AiMetadataDraft {
  const AiMetadataDraft({
    required this.values,
    this.description,
    this.review,
    this.confidence = 0.7,
  });

  /// Already coerced through each [CategoryField]'s type rules.
  final Map<String, dynamic> values;
  final String? description;
  final String? review;
  final double confidence;

  bool get isEmpty =>
      values.isEmpty &&
      (description == null || description!.isEmpty) &&
      (review == null || review!.isEmpty);
}

/// Drafts metadata / description / review from the item title and category.
class CollectionAiMetadataService {
  CollectionAiMetadataService._();

  static const _system = '''
You are a careful metadata assistant for a Bengali personal collection app.
Return ONLY one JSON object, no markdown, no comments:

{
  "fields": { "<fieldKey>": <value> },
  "description": "২-৩ বাক্যের বাংলা বর্ণনা",
  "review": "২-৪ বাক্যের বাংলা রিভিউ/মতামত"
}

Rules:
- Use ONLY the field keys listed by the user; omit anything you are unsure of.
- Never invent numeric facts (pages, episodes, years) — omit them instead.
- Numbers must be numbers; dates must be ISO-8601 strings (YYYY-MM-DD).
- Choices must be one of the listed options.
- The review is the user's personal opinion; keep it neutral and clearly
  phrased as a suggestion. No URLs, no code, no markup.
''';

  /// Returns `null` when online AI is off/unavailable or the answer is invalid.
  static Future<AiMetadataDraft?> draft({
    required CollectionCategory category,
    required CollectionItem item,
  }) async {
    final fieldLines = category.fields.map((f) {
      final options = f.options.isEmpty ? '' : ' options: ${f.options.join('|')}';
      return '- ${f.key}: ${f.label} (${f.type.name})$options';
    }).join('\n');

    final prompt = [
      'Category: ${category.name}',
      'Title: ${item.title}',
      if ((item.subtitle ?? '').isNotEmpty) 'Subtitle: ${item.subtitle}',
      if ((item.description ?? '').isNotEmpty) 'Notes: ${item.description}',
      'Fields:',
      fieldLines.isEmpty ? '(no custom fields)' : fieldLines,
    ].join('\n');

    final raw = await AiEnhancer.completeJson(_system, prompt, task: 'Collection তথ্য');
    if (raw == null) return null;
    return _parse(raw, category);
  }

  static AiMetadataDraft? _parse(String raw, CollectionCategory category) {
    final map = _extract(raw);
    if (map == null) return null;

    final values = <String, dynamic>{};
    final rawFields = map['fields'];
    if (rawFields is Map) {
      for (final field in category.fields) {
        final rawValue = rawFields[field.key];
        if (rawValue == null) continue;
        final coerced = field.coerce(rawValue);
        if (coerced != null) values[field.key] = coerced;
      }
    }

    final description = _clean(map['description'], 1200);
    final review = _clean(map['review'], 2400);
    final draft = AiMetadataDraft(
      values: values,
      description: description,
      review: review,
    );
    return draft.isEmpty ? null : draft;
  }

  static Map<String, dynamic>? _extract(String raw) {
    final text = raw.trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final decoded = jsonDecode(text.substring(start, end + 1));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static String? _clean(dynamic raw, int max) {
    if (raw is! String) return null;
    final clean = raw
        .replaceAll(RegExp(r'[\u0000-\u001F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return null;
    return clean.length <= max ? clean : clean.substring(0, max);
  }

  /// Validates a raw payload without network access (used by tests).
  @visibleForTesting
  static AiMetadataDraft? validateForTest(
    String raw,
    CollectionCategory category,
  ) =>
      _parse(raw, category);
}

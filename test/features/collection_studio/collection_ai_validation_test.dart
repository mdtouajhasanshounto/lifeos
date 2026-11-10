import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/collection_studio/ai/collection_ai_designer.dart';
import 'package:lifeos/features/collection_studio/ai/collection_ai_metadata.dart';
import 'package:lifeos/features/collection_studio/models/card_design.dart';
import 'package:lifeos/features/collection_studio/models/category_field.dart';
import 'package:lifeos/features/collection_studio/models/collection_category.dart';

void main() {
  final base = CardDesign(id: 'base', name: 'বেস');
  final category = CollectionCategory(
    id: 'movie',
    name: 'সিনেমা',
    iconKey: 'movie',
    colorValue: 0xFFFF3B5C,
    fields: <CategoryField>[
      CategoryField(key: 'director', label: 'পরিচালক'),
      CategoryField.integer(key: 'runtimeMinutes', label: 'দৈর্ঘ্য'),
    ],
  );

  group('AI card design validation', () {
    test('accepts a valid, bounded design', () {
      final result = CollectionAiCardDesigner.validateForTest(
        jsonEncode(<String, dynamic>{
          'name': 'সিনেমাটিক',
          'background': <String, dynamic>{
            'gradientStart': '#D90429',
            'gradientEnd': '#0A0E14',
            'angle': 120,
          },
          'layers': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'image',
              'name': 'কভার',
              'x': 0,
              'y': 0,
              'width': 360,
              'height': 540,
            },
            <String, dynamic>{
              'type': 'text',
              'name': 'শিরোনাম',
              'x': 24,
              'y': 420,
              'width': 300,
              'height': 48,
              'bind': 'title',
              'fontSize': 24,
            },
            <String, dynamic>{
              'type': 'text',
              'name': 'পরিচালক',
              'x': 24,
              'y': 470,
              'width': 240,
              'height': 30,
              'bind': 'meta.director',
            },
          ],
        }),
        base: base,
        category: category,
      );

      expect(result.ok, isTrue);
      expect(result.design!.layers, hasLength(3));
      expect(result.design!.gradientStart, 0xFFD90429);
      expect(result.design!.layers.first.bind, 'cover');
      expect(result.design!.layers[1].bind, 'title');
      expect(result.design!.layers[2].bind, 'meta.director');
    });

    test('rejects malformed or empty answers', () {
      expect(
        CollectionAiCardDesigner.validateForTest(
          'not json at all',
          base: base,
          category: category,
        ).ok,
        isFalse,
      );
      expect(
        CollectionAiCardDesigner.validateForTest(
          jsonEncode(<String, dynamic>{'layers': <dynamic>[]}),
          base: base,
          category: category,
        ).ok,
        isFalse,
      );
      expect(
        CollectionAiCardDesigner.validateForTest(
          jsonEncode(<String, dynamic>{
            'layers': <Map<String, dynamic>>[
              <String, dynamic>{'type': 'script', 'name': 'evil'},
            ],
          }),
          base: base,
          category: category,
        ).ok,
        isFalse,
      );
    });

    test('caps the layer count at the documented maximum', () {
      final result = CollectionAiCardDesigner.validateForTest(
        jsonEncode(<String, dynamic>{
          'layers': List<Map<String, dynamic>>.generate(
            60,
            (i) => <String, dynamic>{
              'type': 'text',
              'name': 'লেয়ার $i',
              'bind': 'title',
              'x': i,
              'y': i,
            },
          ),
        }),
        base: base,
        category: category,
      );

      expect(result.ok, isTrue);
      expect(result.design!.layers, hasLength(CollectionAiCardDesigner.maxLayers));
    });

    test('unknown bindings are dropped instead of executed', () {
      final result = CollectionAiCardDesigner.validateForTest(
        jsonEncode(<String, dynamic>{
          'layers': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'text',
              'name': 'বাংলা',
              'bind': 'javascript:alert(1)',
              'text': 'নিরাপদ',
            },
          ],
        }),
        base: base,
        category: category,
      );

      expect(result.ok, isTrue);
      expect(result.design!.layers.single.bind, isNull);
      expect(result.design!.layers.single.text, 'নিরাপদ');
    });

    test('coordinates, opacity and sizes are clamped to the canvas', () {
      final result = CollectionAiCardDesigner.validateForTest(
        jsonEncode(<String, dynamic>{
          'layers': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'text',
              'name': 'বাইরে',
              'x': 99999,
              'y': -99999,
              'width': 99999,
              'height': 1,
              'opacity': 9,
              'rotation': 999,
              'bind': 'title',
            },
          ],
        }),
        base: base,
        category: category,
      );

      final layer = result.design!.layers.single;
      expect(layer.x, lessThanOrEqualTo(base.width));
      expect(layer.y, greaterThanOrEqualTo(-base.height * 0.2));
      expect(layer.width, lessThanOrEqualTo(base.width * 1.5));
      expect(layer.height, greaterThanOrEqualTo(8));
      expect(layer.opacity, 1);
      expect(layer.rotation, 45);
    });
  });

  group('AI metadata validation', () {
    test('coerces values through the category field types', () {
      final draft = CollectionAiMetadataService.validateForTest(
        jsonEncode(<String, dynamic>{
          'fields': <String, dynamic>{
            'director': ' ক্রিস্টোফার নোলান ',
            'runtimeMinutes': '169',
            'unknown': 'dropped',
          },
          'description': 'একটি বাংলা বর্ণনা।',
          'review': 'ভালো লেগেছে।',
        }),
        category,
      );

      expect(draft, isNotNull);
      expect(draft!.values['director'], 'ক্রিস্টোফার নোলান');
      expect(draft.values['runtimeMinutes'], 169);
      expect(draft.values.containsKey('unknown'), isFalse);
      expect(draft.description, 'একটি বাংলা বর্ণনা।');
      expect(draft.review, 'ভালো লেগেছে।');
    });

    test('returns null for invalid or empty payloads', () {
      expect(
        CollectionAiMetadataService.validateForTest('not json', category),
        isNull,
      );
      expect(
        CollectionAiMetadataService.validateForTest(
          jsonEncode(<String, dynamic>{'fields': <String, dynamic>{}}),
          category,
        ),
        isNull,
      );
    });

    test('ignores keys that are not part of the category', () {
      final draft = CollectionAiMetadataService.validateForTest(
        jsonEncode(<String, dynamic>{
          'fields': <String, dynamic>{'totallyUnknown': 'x'},
          'description': 'বর্ণনা',
        }),
        category,
      );

      expect(draft, isNotNull);
      expect(draft!.values, isEmpty);
      expect(draft.description, 'বর্ণনা');
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/collection_studio/models/category_field.dart';
import 'package:lifeos/features/collection_studio/models/collection_item.dart';
import 'package:lifeos/features/collection_studio/models/metadata_keys.dart';
import 'package:lifeos/features/collection_studio/repositories/item_repository.dart';
import 'package:lifeos/features/collection_studio/utils/builtin_categories.dart';

import 'collection_test_harness.dart';

void main() {
  final harness = CollectionTestHarness();

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  group('Store bootstrap', () {
    test('seeds eleven built-in categories and their templates', () {
      expect(harness.store.allCategories, hasLength(11));
      expect(harness.store.visibleCategories, hasLength(11));
      expect(harness.store.allTemplates, isNotEmpty);
      expect(
        harness.store.allTemplates.where((t) => t.isBuiltin),
        isNotEmpty,
      );
    });
  });

  group('Item CRUD', () {
    test('creates an item and applies the category default template', () async {
      final item = await harness.store.createItem(
        categoryId: BuiltinCategories.movie,
        title: 'ইন্টারস্টেলার',
        subtitle: 'Interstellar',
        tags: const <String>['SCI-FI'],
      );

      expect(harness.store.allItems, hasLength(1));
      expect(item.cardTemplateId, 'tpl_movie_cinematic');
      expect(item.cardDesign, isNotNull);
      expect(harness.store.itemById(item.id)?.title, 'ইন্টারস্টেলার');
    });

    test('updates, favorites, searches and deletes', () async {
      final item = await harness.store.createItem(
        categoryId: BuiltinCategories.book,
        title: 'দেবদাস',
        tags: const <String>['ক্লাসিক'],
      );

      item.rating = 5;
      item.metadata[MetadataKeys.author] = 'শরৎচন্দ্র';
      await harness.store.saveItem(item);
      expect(harness.store.itemById(item.id)?.rating, 5);

      await harness.store.toggleFavorite(item.id);
      expect(
        harness.store.query(const CollectionQuery(favoritesOnly: true)),
        hasLength(1),
      );

      expect(
        harness.store.query(const CollectionQuery(search: 'শরৎচন্দ্র')),
        hasLength(1),
        reason: 'metadata values are searchable',
      );
      expect(
        harness.store.query(const CollectionQuery(search: 'নেই')),
        isEmpty,
      );

      await harness.store.deleteItem(item.id);
      expect(harness.store.allItems, isEmpty);
    });

    test('duplicates an item with a fresh identity', () async {
      final item = await harness.store.createItem(
        categoryId: BuiltinCategories.game,
        title: 'এল্ডেন রিং',
        metadata: const <String, dynamic>{MetadataKeys.platform: 'PC'},
      );

      final clone = await harness.store.duplicateItem(item.id);

      expect(clone, isNotNull);
      expect(clone!.id, isNot(item.id));
      expect(clone.title, contains('(কপি)'));
      expect(clone.favorite, isFalse);
      expect(harness.store.allItems, hasLength(2));
    });
  });

  group('Tracking', () {
    test('logging a reading session advances progress and status', () async {
      final item = await harness.store.createItem(
        categoryId: BuiltinCategories.book,
        title: 'পথের পাঁচালী',
        metadata: const <String, dynamic>{MetadataKeys.totalPages: 320},
      );

      await harness.store.logSession(
        item,
        session: CollectionSession(
          id: 's1',
          kind: 'read',
          at: DateTime.now(),
          amount: 45,
          position: 80,
        ),
      );

      final updated = harness.store.itemById(item.id)!;
      expect(updated.sessions, hasLength(1));
      expect(updated.metadata[MetadataKeys.currentPage], 80);
      expect(updated.status, CollectionStatus.inProgress);
      expect(updated.startDate, isNotNull);
    });

    test('reaching the end auto-completes the item', () async {
      final item = await harness.store.createItem(
        categoryId: BuiltinCategories.book,
        title: 'শেষ পাতা',
        metadata: const <String, dynamic>{MetadataKeys.totalPages: 100},
      );

      await harness.store.updateProgress(item, currentPage: 100);

      final updated = harness.store.itemById(item.id)!;
      expect(updated.status, CollectionStatus.completed);
      expect(updated.completionDate, isNotNull);
      expect(updated.progressRatio, 1);
    });

    test('game play time accumulates from sessions', () async {
      final item = await harness.store.createItem(
        categoryId: BuiltinCategories.game,
        title: 'গেম',
      );

      for (var i = 0; i < 2; i++) {
        await harness.store.logSession(
          item,
          session: CollectionSession(
            id: 'play-$i',
            kind: 'play',
            at: DateTime.now(),
            amount: 30,
          ),
        );
      }

      expect(
        harness.store.itemById(item.id)?.metadata[
            MetadataKeys.playtimeMinutes],
        60,
      );
    });

    test('tags and quotes persist', () async {
      final item = await harness.store.createItem(
        categoryId: BuiltinCategories.book,
        title: 'উক্তি',
      );

      await harness.store.addTag(item, 'প্রিয়');
      await harness.store.addQuote(item, text: 'একটি উক্তি', page: '১০');

      final withQuote = harness.store.itemById(item.id)!;
      expect(withQuote.tags, contains('প্রিয়'));
      expect(withQuote.quotes.single.text, 'একটি উক্তি');

      await harness.store.removeTag(
        harness.store.itemById(item.id)!,
        'প্রিয়',
      );
      await harness.store.removeQuote(
        harness.store.itemById(item.id)!,
        withQuote.quotes.single.id,
      );

      final cleaned = harness.store.itemById(item.id)!;
      expect(cleaned.tags, isEmpty);
      expect(cleaned.quotes, isEmpty);
    });
  });

  group('Categories', () {
    test('creates a custom category with typed fields', () async {
      final category = await harness.store.createCategory(
        name: 'আমার সংগ্রহ',
        iconKey: 'star',
        fields: <CategoryField>[
          CategoryField(key: 'condition', label: 'অবস্থা'),
          CategoryField.integer(key: 'count', label: 'সংখ্যা'),
        ],
      );

      expect(category.isBuiltin, isFalse);
      expect(harness.store.visibleCategories, hasLength(12));
      expect(harness.store.categoryById(category.id)?.fields, hasLength(2));
    });

    test('built-in categories archive instead of disappearing', () async {
      await harness.store.archiveCategory(BuiltinCategories.movie);

      expect(harness.store.visibleCategories, hasLength(10));
      expect(harness.store.archivedCategories, hasLength(1));
      expect(
        harness.store.categoryById(BuiltinCategories.movie),
        isNotNull,
      );

      await harness.store.archiveCategory(
        BuiltinCategories.movie,
        archived: false,
      );
      expect(harness.store.visibleCategories, hasLength(11));
    });

    test('deleting a custom category can remove its items', () async {
      final category = await harness.store.createCategory(name: 'কাস্টম');
      await harness.store.createItem(categoryId: category.id, title: 'আইটেম');

      await harness.store.deleteCategory(category.id, deleteItems: true);

      expect(harness.store.categoryById(category.id), isNull);
      expect(harness.store.allItems, isEmpty);
    });

    test('reorder updates the visible order', () async {
      final before = harness.store.visibleCategories;
      final ordered = before.reversed.map((c) => c.id).toList();

      await harness.store.reorderCategories(ordered);

      expect(
        harness.store.visibleCategories.map((c) => c.id).toList(),
        ordered,
      );
    });
  });

  group('Templates', () {
    test('applies a template without rewriting item metadata', () async {
      final item = await harness.store.createItem(
        categoryId: BuiltinCategories.book,
        title: 'বই',
        metadata: const <String, dynamic>{MetadataKeys.author: 'লেখক'},
      );
      final template = harness.store
          .templatesFor(BuiltinCategories.book)
          .firstWhere((t) => t.id != item.cardTemplateId);

      await harness.store.applyTemplateToItem(item, template);

      final updated = harness.store.itemById(item.id)!;
      expect(updated.cardTemplateId, template.id);
      expect(updated.cardDesign, isNotNull);
      expect(updated.metadata[MetadataKeys.author], 'লেখক');
    });

    test('saves the current design as a reusable custom template', () async {
      final item = await harness.store.createItem(
        categoryId: BuiltinCategories.movie,
        title: 'সিনেমা',
      );

      final template = await harness.store.saveAsTemplate(
        item: item,
        name: 'আমার কার্ড',
      );

      expect(template.isBuiltin, isFalse);
      expect(template.categoryKey, BuiltinCategories.movie);
      expect(harness.store.templateById(template.id), isNotNull);
      expect(
        harness.store
            .templatesFor(BuiltinCategories.movie)
            .any((t) => t.id == template.id),
        isTrue,
      );

      await harness.store.deleteTemplate(template);
      expect(harness.store.templateById(template.id), isNull);
    });
  });
}

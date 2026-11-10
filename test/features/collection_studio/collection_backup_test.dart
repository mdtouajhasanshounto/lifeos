import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/collection_studio/models/metadata_keys.dart';
import 'package:lifeos/features/collection_studio/services/collection_backup_service.dart';
import 'package:lifeos/features/collection_studio/utils/builtin_categories.dart';

import 'collection_test_harness.dart';

void main() {
  final harness = CollectionTestHarness();

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  Future<void> seed() async {
    final category = await harness.store.createCategory(name: 'আমার ক্যাটাগরি');
    await harness.store.createItem(
      categoryId: category.id,
      title: 'ব্যাকআপ আইটেম',
      metadata: const <String, dynamic>{MetadataKeys.genre: 'নোট'},
    );
    final item = harness.store.allItems.first;
    await harness.store.saveAsTemplate(item: item, name: 'ব্যাকআপ টেমপ্লেট');
  }

  test('export carries only portable Collection Studio data', () async {
    await seed();

    final json = CollectionBackupService.exportAsJson(harness.store);
    final payload = jsonDecode(json) as Map<String, dynamic>;

    expect(payload['format'], CollectionBackupService.formatTag);
    expect(payload['formatVersion'], CollectionBackupService.formatVersion);
    expect(payload['categories'], hasLength(12));
    expect(payload['items'], hasLength(1));
    expect(payload['templates'], hasLength(1));
    expect(json, contains('ব্যাকআপ আইটেম'));
    expect(json, isNot(contains('base64')));
  });

  test('merge import skips existing ids and never deletes local data', () async {
    await seed();
    final snapshot = CollectionBackupService.exportAsJson(harness.store);

    // Local data added after the snapshot must survive a merge import.
    final extra = await harness.store.createItem(
      categoryId: BuiltinCategories.movie,
      title: 'স্ন্যাপশটের পরে',
    );

    final result = await CollectionBackupService.importJson(
      snapshot,
      harness.store,
    );

    expect(result.ok, isTrue);
    expect(result.items, 0);
    expect(result.categories, 0);
    expect(result.skipped, greaterThan(0));
    expect(harness.store.itemById(extra.id), isNotNull);
    expect(harness.store.allItems, hasLength(2));
  });

  test('overwrite import replaces records with the same id', () async {
    await seed();
    final payload =
        jsonDecode(CollectionBackupService.exportAsJson(harness.store))
            as Map<String, dynamic>;
    final items = payload['items'] as List<dynamic>;
    final itemMap = items.single as Map<String, dynamic>;
    itemMap['title'] = 'নতুন শিরোনাম';
    itemMap['rating'] = 4.5;

    final result = await CollectionBackupService.importJson(
      jsonEncode(payload),
      harness.store,
      overwrite: true,
    );

    expect(result.ok, isTrue);
    expect(result.items, 1);
    final restored = harness.store.allItems.first;
    expect(restored.title, 'নতুন শিরোনাম');
    expect(restored.rating, 4.5);
  });

  test('invalid payloads return a message instead of throwing', () async {
    final broken = await CollectionBackupService.importJson(
      '{oops',
      harness.store,
    );
    expect(broken.ok, isFalse);
    expect(broken.error, isNotNull);

    final wrongFormat = await CollectionBackupService.importJson(
      jsonEncode(<String, dynamic>{'format': 'something_else'}),
      harness.store,
    );
    expect(wrongFormat.ok, isFalse);

    // A valid export is still readable afterwards.
    expect(
      CollectionBackupService.buildPayload(harness.store)['format'],
      CollectionBackupService.formatTag,
    );
  });

  test('invalid rows inside a valid file are skipped, not fatal', () async {
    final result = await CollectionBackupService.importJson(
      jsonEncode(<String, dynamic>{
        'format': CollectionBackupService.formatTag,
        'formatVersion': 1,
        'categories': <dynamic>[
          <String, dynamic>{'name': 'আইডি ছাড়া'},
          <String, dynamic>{
            'id': 'custom_ok',
            'name': 'ঠিক আছে',
            'iconKey': 'star',
          },
        ],
        'items': <dynamic>[
          <String, dynamic>{'title': 'ক্যাটাগরি ছাড়া'},
        ],
        'templates': <dynamic>['not a map'],
      }),
      harness.store,
    );

    expect(result.ok, isTrue);
    expect(result.categories, 1);
    expect(result.items, 0);
    expect(result.skipped, greaterThan(0));
    expect(harness.store.categoryById('custom_ok'), isNotNull);
  });
}

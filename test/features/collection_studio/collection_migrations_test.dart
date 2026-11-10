import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/features/collection_studio/models/collection_item.dart';
import 'package:lifeos/features/collection_studio/repositories/collection_boxes.dart';
import 'package:lifeos/features/collection_studio/repositories/collection_migrations.dart';

import 'collection_test_harness.dart';

void main() {
  final harness = CollectionTestHarness();

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  test('migration records the current schema version', () async {
    expect(CollectionSchema.storedVersion, CollectionSchema.currentVersion);
    expect(await CollectionSchema.migrate(), CollectionSchema.currentVersion);
    expect(CollectionSchema.storedVersion, CollectionSchema.currentVersion);
  });

  test('repair drops unusable rows and keeps valid records', () async {
    final items = Hive.box<dynamic>(CollectionBoxes.items);
    final categories = Hive.box<dynamic>(CollectionBoxes.categories);

    final validItem = CollectionItem(
      id: 'valid',
      categoryId: 'movie',
      title: 'বৈধ',
    );
    await items.put('valid', validItem.toMap());
    await items.put('not_a_map', 'oops');
    await items.put('missing_category', <String, dynamic>{'id': 'orphan'});
    await categories.put('broken_category', 42);

    final repaired = await CollectionSchema.repair();

    expect(repaired, greaterThanOrEqualTo(4));
    expect(items.containsKey('valid'), isTrue);
    expect(items.containsKey('not_a_map'), isFalse);
    expect(items.containsKey('missing_category'), isFalse);
    expect(categories.containsKey('broken_category'), isFalse);

    final reread = CollectionItem.fromMap(items.get('valid') as Map);
    expect(reread.title, 'বৈধ');
    expect(
      (items.get('valid') as Map)['schemaVersion'],
      CollectionItem.schemaVersion,
    );
  });

  test('reset clears only Collection Studio boxes', () async {
    await harness.store.createItem(
      categoryId: 'movie',
      title: 'মুছবে',
    );
    expect(harness.store.allItems, isNotEmpty);

    await CollectionSchema.reset();

    expect(Hive.box<dynamic>(CollectionBoxes.items).isEmpty, isTrue);
    expect(Hive.box<dynamic>(CollectionBoxes.categories).isEmpty, isTrue);
    expect(Hive.box<dynamic>(CollectionBoxes.templates).isEmpty, isTrue);
  });
}

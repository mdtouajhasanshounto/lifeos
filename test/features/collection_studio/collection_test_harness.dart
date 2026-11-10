import 'dart:io';

import 'package:hive/hive.dart';
import 'package:lifeos/features/collection_studio/providers/collection_store.dart';
import 'package:lifeos/features/collection_studio/repositories/collection_boxes.dart';
import 'package:lifeos/features/collection_studio/repositories/collection_migrations.dart';

/// Temporary on-disk Hive environment for Collection Studio tests.
///
/// The feature never keeps state in globals, so each test gets a fresh temp
/// directory, fresh boxes and a freshly seeded store.
class CollectionTestHarness {
  late Directory directory;
  late CollectionStore store;

  Future<void> setUp() async {
    directory = await Directory.systemTemp.createTemp('lifeos_collection_');
    Hive.init(directory.path);
    await CollectionBoxes.openAll();
    await CollectionSchema.migrate();
    store = await CollectionStore.open();
  }

  Future<void> tearDown() async {
    store.dispose();
    await Hive.close();
    try {
      await directory.delete(recursive: true);
    } catch (_) {
      // Temp cleanup must never fail a test.
    }
  }
}

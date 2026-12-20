import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/features/collection_studio/models/collection_item.dart';
import 'package:lifeos/features/collection_studio/models/metadata_keys.dart';
import 'package:lifeos/features/collection_studio/providers/collection_store.dart';
import 'package:lifeos/features/collection_studio/repositories/collection_boxes.dart';
import 'package:lifeos/features/collection_studio/repositories/collection_migrations.dart';
import 'package:lifeos/features/collection_studio/repositories/item_repository.dart';
import 'package:lifeos/features/collection_studio/screens/collection_studio_screen.dart';
import 'package:lifeos/features/collection_studio/screens/item_detail_screen.dart';
import 'package:lifeos/features/collection_studio/services/collection_quick_add.dart';
import 'package:lifeos/theme/app_theme.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// কার্ডের নকশা আস্তে দোলে, তাই সামান্য pixel পার্থক্য মাফ।
class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent <= 0.01) return true;
    if (!result.passed) {
      throw FlutterError(await generateFailureOutput(result, golden, basedir));
    }
    return result.passed;
  }
}

CollectionItem _item(
  String id,
  String title, {
  String categoryId = 'book',
  Map<String, dynamic> metadata = const {},
  double? rating,
  bool favorite = false,
  String status = CollectionStatus.planned,
  DateTime? createdAt,
}) => CollectionItem(
  id: id,
  categoryId: categoryId,
  title: title,
  metadata: Map<String, dynamic>.from(metadata),
  rating: rating,
  favorite: favorite,
  status: status,
  createdAt: createdAt,
  updatedAt: createdAt,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/collection_redesign_test.dart'),
  );

  group('লিংক parse', () {
    test('YouTube সব ধরনের লিংক থেকে id ও thumbnail', () {
      expect(
        CollectionQuickAdd.youtubeId(
          'https://www.youtube.com/watch?v=abc123XYZ&t=4',
        ),
        'abc123XYZ',
      );
      expect(
        CollectionQuickAdd.youtubeId('https://youtu.be/abc123XYZ'),
        'abc123XYZ',
      );
      expect(
        CollectionQuickAdd.youtubeId(
          'https://www.youtube.com/shorts/abc123XYZ',
        ),
        'abc123XYZ',
      );
      expect(CollectionQuickAdd.youtubeId('https://example.com/x'), isNull);
      expect(
        CollectionQuickAdd.youtubeThumbnail('abc123XYZ'),
        contains('abc123XYZ'),
      );
    });

    test('OpenGraph থেকে নাম, ছবি, বর্ণনা; site নাম কাটা যায়', () {
      const html = '''
<html><head>
<meta property="og:title" content="সূরা লুকমান ১৭ | YouTube">
<meta property="og:site_name" content="YouTube">
<meta property="og:description" content="পুত্রকে উপদেশ &amp; শিক্ষা">
<meta property="og:image" content="/thumb.jpg">
</head></html>''';
      final draft = CollectionQuickAdd.parseHtml(
        html,
        'https://www.youtube.com/watch?v=abc123XYZ',
      );
      expect(draft.title, 'সূরা লুকমান ১৭');
      expect(draft.description, 'পুত্রকে উপদেশ & শিক্ষা');
      expect(draft.imageUrl, 'https://www.youtube.com/thumb.jpg');
      expect(draft.suggestedCategoryId, 'movie');
      expect(draft.externalUrl, contains('watch?v='));
    });

    test('লেখা থেকে লিংক বের হয়, শেষের যতিচিহ্ন বাদ', () {
      expect(
        CollectionQuickAdd.extractUrl('দেখো https://rokomari.com/book/123।'),
        'https://rokomari.com/book/123',
      );
      expect(
        CollectionQuickAdd.guessCategory('https://rokomari.com/x'),
        'book',
      );
    });

    test('scan: ISBN হলে বই, বারকোড আলাদা, লিংক হলে লিংক', () {
      final isbn = CollectionQuickAdd.fromScan('9789841234567');
      expect(isbn.suggestedCategoryId, 'book');
      expect(isbn.metadata[MetadataKeys.isbn], '9789841234567');
      final barcode = CollectionQuickAdd.fromScan('12345678');
      expect(barcode.metadata['barcode'], '12345678');
      final link = CollectionQuickAdd.fromScan('https://youtu.be/abc123XYZ');
      expect(link.imageUrl, contains('abc123XYZ'));
    });

    test('এলোমেলো লেখা local সাজানো: ট্যাগ, বছর, subtitle', () {
      final draft = CollectionQuickAdd.organizeLocally(
        'রিয়াদুস সালেহিন — ইমাম নববি\nহাদিসের বই ২০২০ #হাদিস #প্রিয়',
      );
      expect(draft.title, 'রিয়াদুস সালেহিন');
      expect(draft.subtitle, 'ইমাম নববি');
      expect(draft.tags, containsAll(['হাদিস', 'প্রিয়']));
      expect(draft.metadata[MetadataKeys.releaseYear], 2020);
    });

    test('AI উত্তর যাচাই: ভুল category বাদ, ট্যাগ সীমিত', () {
      final local = CollectionQuickAdd.organizeLocally('কিছু একটা');
      final parsed = CollectionQuickAdd.parseAiOrganize(
        '{"title":"নতুন নাম","category":"unknown","tags":["a","b","c","d","e","f"]}',
        local,
      );
      expect(parsed, isNotNull);
      expect(parsed!.title, 'নতুন নাম');
      expect(parsed.suggestedCategoryId, local.suggestedCategoryId);
      expect(parsed.tags.length, 5);
      expect(CollectionQuickAdd.parseAiOrganize('ভুল', local), isNull);
    });
  });

  group('duplicate ধরা', () {
    final items = [
      _item(
        '1',
        'রিয়াদুস সালেহিন',
        metadata: {
          MetadataKeys.isbn: '978-984-123456-7',
          MetadataKeys.externalUrl: 'https://rokomari.com/book/123',
        },
      ),
      _item(
        '2',
        'The Message',
        categoryId: 'movie',
        metadata: {MetadataKeys.externalUrl: 'https://youtu.be/abc123XYZ'},
      ),
    ];

    test('একই লিংক (YouTube রূপ বদলালেও) ধরা পড়ে', () {
      final hits = CollectionQuickAdd.findDuplicates(
        items: items,
        title: 'অন্য নাম',
        externalUrl: 'https://www.youtube.com/watch?v=abc123XYZ',
      );
      expect(hits.single.reason, 'url');
      expect(hits.single.item.id, '2');
    });

    test('একই ISBN ও হুবহু নাম ধরা পড়ে', () {
      expect(
        CollectionQuickAdd.findDuplicates(
          items: items,
          title: 'অন্য',
          isbn: '9789841234567',
        ).single.reason,
        'isbn',
      );
      expect(
        CollectionQuickAdd.findDuplicates(
          items: items,
          title: 'রিয়াদুস সালেহিন!',
        ).single.score,
        1,
      );
    });

    test('কাছাকাছি নাম ধরা পড়ে, আলাদা নাম পড়ে না', () {
      expect(
        CollectionQuickAdd.findDuplicates(
          items: items,
          title: 'রিয়াদুস সালেহিন বই',
        ),
        isNotEmpty,
      );
      expect(
        CollectionQuickAdd.findDuplicates(items: items, title: 'সহিহ বুখারি'),
        isEmpty,
      );
    });
  });

  group('অগ্রগতি ও সাজানো', () {
    test('শতাংশ বসালে status ও শেষ তারিখ ঠিক হয়', () {
      final item = _item('1', 'বই');
      CollectionQuickAdd.applyProgressPercent(item, 60);
      expect(CollectionQuickAdd.progressPercentOf(item), 60);
      expect(item.status, CollectionStatus.inProgress);
      expect(item.completionDate, isNull);
      CollectionQuickAdd.applyProgressPercent(item, 100);
      expect(item.status, CollectionStatus.completed);
      expect(item.completionDate, isNotNull);
      CollectionQuickAdd.applyProgressPercent(item, 40);
      expect(item.status, CollectionStatus.inProgress);
      expect(item.completionDate, isNull);
    });

    test('বইয়ের পৃষ্ঠা হিসাব শতাংশে আসে', () {
      final item = _item(
        '1',
        'বই',
        metadata: {MetadataKeys.totalPages: 200, MetadataKeys.currentPage: 50},
      );
      expect(CollectionQuickAdd.progressPercentOf(item), 25);
    });
  });

  group('store: undo, rating, সাজানো', () {
    late Directory dir;
    late CollectionStore store;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('collection_redesign_');
      Hive.init(dir.path);
      await CollectionBoxes.openAll();
      await CollectionSchema.migrate();
      store = await CollectionStore.open();
    });

    tearDown(() async {
      store.dispose();
      await Hive.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    test('মুছে ফেরত আনা (undo) একই id-তে হয়', () async {
      final item = await store.createItem(categoryId: 'book', title: 'বই ক');
      await store.deleteItem(item.id);
      expect(store.itemById(item.id), isNull);
      await store.restoreItem(item);
      expect(store.itemById(item.id)?.title, 'বই ক');
    });

    test('rating ও progress store দিয়ে সংরক্ষিত হয়', () async {
      final item = await store.createItem(categoryId: 'movie', title: 'ছবি');
      await store.setRating(item, 4.5);
      await store.setProgressPercent(item, 100);
      final saved = store.itemById(item.id)!;
      expect(saved.rating, 4.5);
      expect(saved.status, CollectionStatus.completed);
      expect(saved.completionDate, isNotNull);
    });

    test('নাম/রেটিং/তারিখ অনুযায়ী সাজানো', () async {
      await store.createItem(categoryId: 'book', title: 'খ বই');
      final a = await store.createItem(categoryId: 'book', title: 'ক বই');
      await store.setRating(a, 5);
      final byName = store.query(
        const CollectionQuery(sort: ItemSort.titleAsc),
      );
      expect(byName.first.title, 'ক বই');
      final byRating = store.query(
        const CollectionQuery(sort: ItemSort.ratingDesc),
      );
      expect(byRating.first.title, 'ক বই');
      final byDate = store.query(
        const CollectionQuery(sort: ItemSort.createdDesc),
      );
      expect(byDate.length, 2);
    });
  });

  // Golden-এর data আসল async-এ বসানো হয় (testWidgets-এর fake async-এ
  // Hive IO আটকে যায়)।
  late CollectionStore previewStore;
  late String previewBookId;

  Future<void> seedPreview() async {
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    final dir = await Directory.systemTemp.createTemp('collection_preview_');
    Hive.init(dir.path);
    await Hive.openBox('settings');
    await CollectionBoxes.openAll();
    await CollectionSchema.migrate();
    previewStore = await CollectionStore.open();
    final store = previewStore;

    final book = await store.createItem(
      categoryId: 'book',
      title: 'রিয়াদুস সালেহিন',
      subtitle: 'ইমাম নববি',
      metadata: {
        MetadataKeys.author: 'ইমাম নববি',
        MetadataKeys.totalPages: 320,
        MetadataKeys.currentPage: 192,
      },
      tags: ['হাদিস'],
    );
    previewBookId = book.id;
    book.favorite = true;
    book.status = CollectionStatus.inProgress;
    await store.setRating(book, 5);
    final movie = await store.createItem(
      categoryId: 'movie',
      title: 'The Message',
      metadata: {MetadataKeys.releaseYear: 1976},
    );
    await store.setRating(movie, 4.5);
    await store.setProgressPercent(movie, 100);
    await store.createItem(
      categoryId: 'memory',
      title: 'ধৈর্যই সফলতার চাবি',
      subtitle: 'প্রিয় উক্তি',
    );
    await store.createItem(
      categoryId: 'course',
      title: 'Flutter শেখা',
      metadata: {
        MetadataKeys.totalLessons: 40,
        MetadataKeys.completedLessons: 18,
      },
    );
  }

  testWidgets('golden preview: তালিকা + details', (tester) async {
    await tester.runAsync(seedPreview);
    tester.view.physicalSize = const Size(840, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Widget panel(String label, Widget child) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: const Color(0xFF141A22),
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          fontFamily: 'HindSiliguri',
          extensions: const [AppColors.obsidian],
        ),
        home: Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              panel('Collection তালিকা', const CollectionStudioScreen()),
              panel(
                'Details',
                ItemDetailScreen(store: previewStore, itemId: previewBookId),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('নতুন যোগ করুন'), findsOneWidget);
    expect(find.text('আমার রেটিং'), findsOneWidget);

    await expectLater(
      find.byType(Scaffold).first,
      matchesGoldenFile('goldens/collection_preview.png'),
    );
  });
}

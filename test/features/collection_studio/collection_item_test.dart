import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/collection_studio/models/card_design.dart';
import 'package:lifeos/features/collection_studio/models/collection_item.dart';

void main() {
  group('CollectionItem serialization', () {
    test('round-trips every stored field', () {
      final design = CardDesign(
        id: 'design-1',
        name: 'কার্ড',
        background: 0xFF000000,
        layers: <CardLayer>[
          CardLayer.text(
            id: 'title',
            name: 'শিরোনাম',
            text: 'শিরোনাম',
            bind: 'title',
            y: 400,
          ),
        ],
      );
      final item = CollectionItem(
        id: 'item-1',
        categoryId: 'book',
        title: 'পথের পাঁচালী',
        subtitle: 'বিভূতিভূষণ বন্দ্যোপাধ্যায়',
        description: 'উপন্যাস',
        coverImagePath: '/tmp/cover.jpg',
        metadata: <String, dynamic>{'totalPages': 320, 'currentPage': 80},
        tags: <String>['ক্লাসিক', 'বাংলা'],
        rating: 4.5,
        favorite: true,
        status: CollectionStatus.inProgress,
        startDate: DateTime(2026, 1, 2),
        review: 'দারুণ',
        notes: 'নোট',
        cardTemplateId: 'tpl_book_editorial',
        cardDesign: design,
        sessions: <CollectionSession>[
          CollectionSession(
            id: 'session-1',
            kind: 'read',
            at: DateTime(2026, 1, 3),
            amount: 30,
            position: 80,
          ),
        ],
        quotes: <CollectionQuote>[
          CollectionQuote(
            id: 'quote-1',
            text: 'একটি উক্তি',
            page: '১২',
            addedAt: DateTime(2026, 1, 4),
          ),
        ],
      );

      final restored = CollectionItem.fromMap(item.toMap());

      expect(restored.id, item.id);
      expect(restored.categoryId, 'book');
      expect(restored.title, 'পথের পাঁচালী');
      expect(restored.subtitle, item.subtitle);
      expect(restored.metadata['totalPages'], 320);
      expect(restored.tags, <String>['ক্লাসিক', 'বাংলা']);
      expect(restored.rating, 4.5);
      expect(restored.favorite, isTrue);
      expect(restored.status, CollectionStatus.inProgress);
      expect(restored.startDate, DateTime(2026, 1, 2));
      expect(restored.sessions.single.kind, 'read');
      expect(restored.sessions.single.position, 80);
      expect(restored.quotes.single.text, 'একটি উক্তি');
      expect(restored.cardDesign?.layers.single.bind, 'title');
      expect(restored.cardTemplateId, 'tpl_book_editorial');
    });

    test('legacy / incomplete maps fall back to safe defaults', () {
      final restored = CollectionItem.fromMap(<String, dynamic>{
        'id': 'old',
        'categoryId': 'movie',
      });

      expect(restored.title, 'শিরোনামহীন');
      expect(restored.status, CollectionStatus.planned);
      expect(restored.metadata, isEmpty);
      expect(restored.tags, isEmpty);
      expect(restored.sessions, isEmpty);
      expect(restored.cardDesign, isNull);
      expect(restored.verification.verified, isTrue);
    });

    test('duplicate clones content with a new id and resets favorite', () {
      final item = CollectionItem(
        id: 'item-1',
        categoryId: 'movie',
        title: 'সিনেমা',
        favorite: true,
        tags: <String>['প্রিয়'],
        metadata: <String, dynamic>{'director': 'পরিচালক'},
      );

      final clone = item.duplicate(newId: 'item-2');

      expect(clone.id, 'item-2');
      expect(clone.title, 'সিনেমা (কপি)');
      expect(clone.favorite, isFalse);
      expect(clone.categoryId, 'movie');
      expect(clone.tags, <String>['প্রিয়']);
      expect(clone.metadata['director'], 'পরিচালক');
      expect(clone.createdAt, isNot(item.createdAt));
    });
  });

  group('Progress calculation', () {
    CollectionItem item(Map<String, dynamic> metadata,
            {String status = CollectionStatus.inProgress}) =>
        CollectionItem(
          id: 'p',
          categoryId: 'book',
          title: 'প্রোগ্রেস',
          metadata: metadata,
          status: status,
        );

    test('books use currentPage / totalPages', () {
      final book = item(<String, dynamic>{
        'totalPages': 320,
        'currentPage': 80,
      });
      expect(book.progressRatio, closeTo(0.25, 0.0001));
      expect(book.progressLabel('book'), '80 / 320 পৃষ্ঠা');
    });

    test('series use watched / total episodes', () {
      final series = item(<String, dynamic>{
        'totalEpisodes': 12,
        'watchedEpisodes': 6,
      });
      expect(series.progressRatio, closeTo(0.5, 0.0001));
      expect(series.progressLabel('series'), '6 / 12 পর্ব');
    });

    test('games use progressPercent', () {
      final game = item(<String, dynamic>{'progressPercent': 42});
      expect(game.progressRatio, closeTo(0.42, 0.0001));
      expect(game.progressLabel('game'), '42% সম্পন্ন');
    });

    test('completed items are full even without numeric metadata', () {
      expect(
        item(const <String, dynamic>{}, status: CollectionStatus.completed)
            .progressRatio,
        1,
      );
    });

    test('values are clamped to 0..1', () {
      expect(
        item(<String, dynamic>{'totalPages': 10, 'currentPage': 50})
            .progressRatio,
        1,
      );
      expect(
        item(<String, dynamic>{'totalPages': 10, 'currentPage': -4})
            .progressRatio,
        0,
      );
    });
  });
}

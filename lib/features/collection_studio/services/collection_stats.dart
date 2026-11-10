import 'dart:math' as math;

import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../utils/builtin_categories.dart';

/// One month of activity for the dashboard sparkline.
class MonthlyActivity {
  final DateTime month;
  final int added;
  final int sessions;

  const MonthlyActivity({
    required this.month,
    required this.added,
    required this.sessions,
  });

  String get key => '${month.year}-${month.month.toString().padLeft(2, '0')}';
}

/// Aggregated, read-only statistics used by the dashboard and AI insights.
class CollectionStats {
  final int totalItems;
  final int favorites;
  final int completed;
  final int inProgress;
  final int planned;
  final int moviesWatched;
  final int booksCompleted;
  final int sessionsThisMonth;
  final double averageRating;

  final Map<String, int> perCategory;
  final Map<String, int> tagCounts;
  final List<CollectionItem> recentlyAdded;
  final List<CollectionItem> continueList;
  final List<MonthlyActivity> monthlyActivity;

  const CollectionStats({
    required this.totalItems,
    required this.favorites,
    required this.completed,
    required this.inProgress,
    required this.planned,
    required this.moviesWatched,
    required this.booksCompleted,
    required this.sessionsThisMonth,
    required this.averageRating,
    required this.perCategory,
    required this.tagCounts,
    required this.recentlyAdded,
    required this.continueList,
    required this.monthlyActivity,
  });

  static const empty = CollectionStats(
    totalItems: 0,
    favorites: 0,
    completed: 0,
    inProgress: 0,
    planned: 0,
    moviesWatched: 0,
    booksCompleted: 0,
    sessionsThisMonth: 0,
    averageRating: 0,
    perCategory: <String, int>{},
    tagCounts: <String, int>{},
    recentlyAdded: <CollectionItem>[],
    continueList: <CollectionItem>[],
    monthlyActivity: <MonthlyActivity>[],
  );

  factory CollectionStats.compute({
    required List<CollectionItem> items,
    List<CollectionCategory> categories = const <CollectionCategory>[],
    int months = 6,
  }) {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month);
    final perCategory = <String, int>{for (final c in categories) c.id: 0};
    final tagCounts = <String, int>{};
    final monthly = <String, MonthlyActivity>{};

    for (var i = months - 1; i >= 0; i--) {
      final month = DateTime(now.year, now.month - i);
      monthly[_monthKey(month)] = MonthlyActivity(
        month: month,
        added: 0,
        sessions: 0,
      );
    }

    var favoriteCount = 0;
    var completedCount = 0;
    var inProgressCount = 0;
    var plannedCount = 0;
    var moviesWatched = 0;
    var booksCompleted = 0;
    var sessionsThisMonth = 0;
    var ratingSum = 0.0;
    var ratingCount = 0;

    for (final item in items) {
      perCategory[item.categoryId] = (perCategory[item.categoryId] ?? 0) + 1;
      if (item.favorite) favoriteCount++;
      if (item.status == CollectionStatus.completed) {
        completedCount++;
        if (item.categoryId == BuiltinCategories.movie) moviesWatched++;
        if (item.categoryId == BuiltinCategories.book) booksCompleted++;
      } else if (item.status == CollectionStatus.inProgress) {
        inProgressCount++;
      } else if (item.status == CollectionStatus.planned) {
        plannedCount++;
      }
      if (item.rating != null) {
        ratingSum += item.rating!;
        ratingCount++;
      }
      for (final tag in item.tags) {
        tagCounts[tag] = (tagCounts[tag] ?? 0) + 1;
      }

      final addedKey = _monthKey(item.createdAt);
      final addedBucket = monthly[addedKey];
      if (addedBucket != null) {
        monthly[addedKey] = MonthlyActivity(
          month: addedBucket.month,
          added: addedBucket.added + 1,
          sessions: addedBucket.sessions,
        );
      }

      for (final session in item.sessions) {
        final sessionKey = _monthKey(session.at);
        final bucket = monthly[sessionKey];
        if (bucket != null) {
          monthly[sessionKey] = MonthlyActivity(
            month: bucket.month,
            added: bucket.added,
            sessions: bucket.sessions + 1,
          );
        }
        if (!session.at.isBefore(monthStart)) sessionsThisMonth++;
      }
    }

    final recentlyAdded = List<CollectionItem>.from(items)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final continueList = items
        .where((i) =>
            i.status == CollectionStatus.inProgress ||
            (i.status != CollectionStatus.completed && i.progressRatio > 0))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final sortedTags = tagCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return CollectionStats(
      totalItems: items.length,
      favorites: favoriteCount,
      completed: completedCount,
      inProgress: inProgressCount,
      planned: plannedCount,
      moviesWatched: moviesWatched,
      booksCompleted: booksCompleted,
      sessionsThisMonth: sessionsThisMonth,
      averageRating: ratingCount == 0 ? 0 : ratingSum / ratingCount,
      perCategory: perCategory,
      tagCounts: Map<String, int>.fromEntries(sortedTags),
      recentlyAdded: recentlyAdded.take(8).toList(growable: false),
      continueList: continueList.take(6).toList(growable: false),
      monthlyActivity: monthly.values.toList(growable: false),
    );
  }

  int countFor(String categoryId) => perCategory[categoryId] ?? 0;

  List<String> get topTags => tagCounts.keys.take(8).toList(growable: false);

  /// Plain-text summary used as the AI insight prompt and (when AI is off) as
  /// the deterministic Bengali insight on the dashboard.
  String summaryText(List<CollectionCategory> categories) {
    final names = <String, String>{
      for (final c in categories) c.id: c.name,
    };
    final parts = <String>[];
    parts.add('মোট $totalItemsটি আইটেম');
    if (completed > 0) parts.add('$completed সম্পন্ন');
    if (inProgress > 0) parts.add('$inProgress চলছে');
    if (favorites > 0) parts.add('$favorites প্রিয়');
    if (averageRating > 0) {
      parts.add('গড় রেটিং ${averageRating.toStringAsFixed(1)}/৫');
    }
    final busiest = perCategory.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (busiest.isNotEmpty) {
      final top = busiest.first;
      parts.add('সবচেয়ে বড় কালেকশন: ${names[top.key] ?? top.key} (${top.value})');
    }
    final monthTotal = monthlyActivity.fold<int>(0, (sum, m) => sum + m.added);
    parts.add('গত ${monthlyActivity.length} মাসে $monthTotalটি যোগ হয়েছে');
    return parts.join('। ');
  }

  static String _monthKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';

  static double ratio(int value, int max) {
    if (max <= 0) return 0;
    return math.min(1, value / max);
  }
}

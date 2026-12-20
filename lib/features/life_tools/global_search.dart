import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/features/collection_studio/repositories/collection_boxes.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/services/deen_seed.dart';

enum SearchKind { note, task, expense, dua, hadith, collection, surah }

class SearchHit {
  final SearchKind kind;
  final String id;
  final String title;
  final String subtitle;

  /// প্রাসঙ্গিকতা — title-এ মিল বেশি, লেখায় মিল কম।
  final int score;

  const SearchHit({
    required this.kind,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.score,
  });

  String get kindLabel => switch (kind) {
    SearchKind.note => 'নোট',
    SearchKind.task => 'কাজ',
    SearchKind.expense => 'হিসাব',
    SearchKind.dua => 'দোয়া',
    SearchKind.hadith => 'হাদিস',
    SearchKind.collection => 'Collection',
    SearchKind.surah => 'সূরা',
  };
}

/// এক জায়গা থেকে সব খোঁজা: নোট, কাজ, হিসাব, দোয়া/হাদিস,
/// collection, সূরা। বাংলা/ইংরেজি দুটোতেই, ছোট-বড় হরফ উপেক্ষা।
abstract final class GlobalSearch {
  static String _norm(String s) => s.trim().toLowerCase();

  /// মিলের score: 0 = মিল নেই, title শুরুতে 100, title-এ 60, লেখায় 20।
  static int scoreOf(String query, String title, [String body = '']) {
    final q = _norm(query);
    if (q.isEmpty) return 0;
    final t = _norm(title);
    if (t.startsWith(q)) return 100;
    if (t.contains(q)) return 60;
    if (_norm(body).contains(q)) return 20;
    // প্রতিটা শব্দ আলাদা করে মিললেও ধরো ("বাজার তালিকা")।
    final words = q.split(RegExp(r'\s+')).where((w) => w.length > 1);
    if (words.length > 1 &&
        words.every((w) => t.contains(w) || _norm(body).contains(w))) {
      return 30;
    }
    return 0;
  }

  static List<SearchHit> _sorted(List<SearchHit> hits, int limit) {
    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits.take(limit).toList();
  }

  /// ফোনের ভেতরের data (নোট/কাজ/হিসাব/collection) — সঙ্গে সঙ্গে।
  static List<SearchHit> searchLocal(String query, {int limit = 40}) {
    final hits = <SearchHit>[];
    if (Hive.isBoxOpen('notes')) {
      for (final n in Hive.box<Note>('notes').values) {
        if (n.isArchived) continue;
        final s = scoreOf(query, n.title, '${n.content} ${n.tags.join(' ')}');
        if (s > 0) {
          hits.add(
            SearchHit(
              kind: SearchKind.note,
              id: n.id,
              title: n.title.isEmpty ? 'শিরোনামহীন নোট' : n.title,
              subtitle: n.content.replaceAll('\n', ' '),
              score: s,
            ),
          );
        }
      }
    }
    if (Hive.isBoxOpen('tasks')) {
      for (final t in Hive.box<Task>('tasks').values) {
        final s = scoreOf(query, t.title, t.description ?? '');
        if (s > 0) {
          hits.add(
            SearchHit(
              kind: SearchKind.task,
              id: t.id,
              title: t.title,
              subtitle: t.isCompleted ? 'শেষ হয়েছে' : 'বাকি আছে',
              score: s,
            ),
          );
        }
      }
    }
    if (Hive.isBoxOpen('expenses')) {
      for (final e in Hive.box<Expense>('expenses').values) {
        final s = scoreOf(query, e.title, '${e.category} ${e.note ?? ''}');
        if (s > 0) {
          hits.add(
            SearchHit(
              kind: SearchKind.expense,
              id: e.id,
              title: e.title,
              subtitle:
                  '${e.isIncome ? 'আয়' : 'খরচ'} ${e.amount.toStringAsFixed(0)} টাকা',
              score: s,
            ),
          );
        }
      }
    }
    if (Hive.isBoxOpen(CollectionBoxes.items)) {
      for (final raw in Hive.box(CollectionBoxes.items).values) {
        if (raw is! Map) continue;
        final title = '${raw['title'] ?? ''}';
        final s = scoreOf(
          query,
          title,
          '${raw['subtitle'] ?? ''} ${raw['notes'] ?? ''}',
        );
        if (s > 0) {
          hits.add(
            SearchHit(
              kind: SearchKind.collection,
              id: '${raw['id'] ?? title}',
              title: title,
              subtitle: '${raw['subtitle'] ?? 'Collection'}',
              score: s,
            ),
          );
        }
      }
    }
    return _sorted(hits, limit);
  }

  /// দ্বীন content (দোয়া/হাদিস/সূরা) — cache থেকে, না থাকলে খালি।
  static Future<List<SearchHit>> searchDeen(
    String query, {
    int limit = 30,
  }) async {
    final hits = <SearchHit>[];
    try {
      for (final d in await DeenSeed.duas()) {
        final s = scoreOf(
          query,
          d.displayTitle,
          '${d.bangla} ${d.section} ${d.source}',
        );
        if (s > 0) {
          hits.add(
            SearchHit(
              kind: SearchKind.dua,
              id: d.id,
              title: d.displayTitle,
              subtitle: '${d.section} · ${d.source}',
              score: s,
            ),
          );
        }
      }
    } catch (_) {}
    try {
      for (final h in await DeenSeed.hadiths()) {
        final s = scoreOf(
          query,
          h.displayTitle,
          '${h.bangla} ${h.topic} ${h.sourceLabel}',
        );
        if (s > 0) {
          hits.add(
            SearchHit(
              kind: SearchKind.hadith,
              id: h.id,
              title: h.displayTitle,
              subtitle: '${h.topic} · ${h.sourceLabel}',
              score: s,
            ),
          );
        }
      }
    } catch (_) {}
    try {
      for (final s in await DeenSeed.surahs()) {
        final sc = scoreOf(
          query,
          'সূরা ${s.name}',
          '${s.nameMeaning} ${s.arabicName} ${s.index}',
        );
        if (sc > 0) {
          hits.add(
            SearchHit(
              kind: SearchKind.surah,
              id: '${s.index}',
              title: 'সূরা ${s.name}',
              subtitle: s.meta,
              score: sc,
            ),
          );
        }
      }
    } catch (_) {}
    return _sorted(hits, limit);
  }
}

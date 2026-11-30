import '../../../../models/task.dart';
import '../repositories/task_profile_repository.dart';

/// Lightweight, deterministic duplicate detection (no AI required).
class TaskDuplicateService {
  TaskDuplicateService._();

  /// Returns existing tasks that look like [title], excluding [ignoreId].
  /// Comparison is normalized (case/space/punctuation-insensitive) and uses a
  /// token-overlap heuristic so "Buy milk" and "buy  milk!" match.
  static List<Task> findSimilar(
    String title,
    Iterable<Task> candidates, {
    String? ignoreId,
    double threshold = 0.8,
  }) {
    final needle = _normalize(title);
    if (needle.isEmpty) return const [];
    final out = <Task>[];
    for (final task in candidates) {
      if (task.id == ignoreId) continue;
      final other = _normalize(task.title);
      if (other.isEmpty) continue;
      final score = _similarity(needle, other);
      if (score >= threshold) out.add(task);
    }
    return out;
  }

  static String _normalize(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static double _similarity(String a, String b) {
    if (a == b) return 1;
    if (a.contains(b) || b.contains(a)) return 0.92;
    final at = a.split(' ').toSet();
    final bt = b.split(' ').toSet();
    if (at.isEmpty || bt.isEmpty) return 0;
    final common = at.intersection(bt).length;
    return common / at.union(bt).length;
  }

  /// Profile tags help catch duplicates with different titles.
  static List<Task> findByTag(String tag, Iterable<Task> tasks) {
    final clean = tag.trim().toLowerCase();
    if (clean.isEmpty) return const [];
    return tasks.where((t) {
      final profile = TaskProfileRepository.get(t.id);
      return profile.tags.any((e) => e.toLowerCase() == clean);
    }).toList();
  }
}

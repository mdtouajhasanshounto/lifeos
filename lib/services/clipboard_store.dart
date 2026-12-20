import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/detect_text.dart';

/// Smart Clipboard-এর ডেটা ও নিয়ম — পর্দা থেকে আলাদা, test করা যায়।
///
/// গোপনীয়তা: 'clipboard' box sync থেকে আগেই বাদ (privacy_policy),
/// sensitive লেখা কখনো sync-এ যায় না।
class ClipboardStore {
  ClipboardStore._();

  static const boxName = 'clipboard';

  /// ইতিহাসের সীমা — পিন করা বাদে এর বেশি হলে পুরনো মুছে যাবে।
  static const maxEntries = 200;

  /// পিন না করা লেখা এত দিনের পুরনো হলে পরিষ্কার হবে।
  static const keepDays = 30;

  static Box get _box => Hive.box(boxName);

  static Map<String, dynamic> entryOf(dynamic raw) =>
      Map<String, dynamic>.from(raw is Map ? raw : const {});

  static bool isPinned(Map<String, dynamic> e) =>
      e['pinned'] == true || e['starred'] == true;

  /// নতুন লেখা জমা। একই লেখা আগে থাকলে সেটা উপরে উঠে আসবে
  /// (ডুপ্লিকেট নয়)। জমা হলে true।
  static bool add(String text, {DateTime? now, String source = 'app'}) {
    final t = text.trim();
    if (t.isEmpty || !Hive.isBoxOpen(boxName)) return false;
    final at = now ?? DateTime.now();
    final box = _box;
    for (var i = 0; i < box.length; i++) {
      final e = entryOf(box.getAt(i));
      if (e['text'] == t) {
        e['at'] = at.toIso8601String();
        box.putAt(i, e);
        return false;
      }
    }
    box.add({
      // একই মিলিসেকেন্ডে দুটো এলেও id আলাদা থাকবে।
      'id': '${at.microsecondsSinceEpoch}-${t.hashCode.abs()}',
      'text': t,
      'type': TextInsight.typeOf(t),
      'at': at.toIso8601String(),
      'sensitive': TextInsight.isSensitive(t),
      'pinned': false,
      'starred': false,
      'source': source,
    });
    prune(now: at);
    return true;
  }

  /// সীমা ও বয়স অনুযায়ী পুরনো পরিষ্কার — পিন করা কখনো মুছবে না।
  static void prune({DateTime? now}) {
    if (!Hive.isBoxOpen(boxName)) return;
    final at = now ?? DateTime.now();
    final box = _box;
    // বয়স: পিন ছাড়া keepDays-এর পুরনো মুছো।
    for (var i = box.length - 1; i >= 0; i--) {
      final e = entryOf(box.getAt(i));
      if (isPinned(e)) continue;
      final when = DateTime.tryParse(e['at'] as String? ?? '');
      if (when != null && at.difference(when).inDays > keepDays) {
        box.deleteAt(i);
      }
    }
    // সীমা: পিন ছাড়া সবচেয়ে পুরনোগুলো মুছো।
    var unpinned = 0;
    for (var i = 0; i < box.length; i++) {
      if (!isPinned(entryOf(box.getAt(i)))) unpinned++;
    }
    var i = 0;
    while (unpinned > maxEntries && i < box.length) {
      if (!isPinned(entryOf(box.getAt(i)))) {
        box.deleteAt(i);
        unpinned--;
      } else {
        i++;
      }
    }
  }

  static int _indexOf(String id) {
    final box = _box;
    for (var i = 0; i < box.length; i++) {
      if (entryOf(box.getAt(i))['id'] == id) return i;
    }
    return -1;
  }

  static void togglePin(String id) {
    final i = _indexOf(id);
    if (i < 0) return;
    final e = entryOf(_box.getAt(i));
    final next = !isPinned(e);
    e['pinned'] = next;
    e['starred'] = next;
    _box.putAt(i, e);
  }

  /// মুছে ফেলা entry ফেরত দেয় (undo-র জন্য), না থাকলে null।
  static Map<String, dynamic>? remove(String id) {
    final i = _indexOf(id);
    if (i < 0) return null;
    final e = entryOf(_box.getAt(i));
    _box.deleteAt(i);
    return e;
  }

  static void restore(Map<String, dynamic> e) => _box.add(e);

  /// পিন করা উপরে, তারপর নতুন থেকে পুরনো; filter ও খোঁজা প্রয়োগ।
  static List<Map<String, dynamic>> visible({
    String filter = 'all',
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    final items = _box.values
        .map(entryOf)
        .where(
          (e) =>
              filter == 'all' ||
              e['type'] == filter ||
              (filter == 'sensitive' && e['sensitive'] == true) ||
              (filter == 'pinned' && isPinned(e)),
        )
        .where(
          (e) =>
              q.isEmpty ||
              (e['text'] as String? ?? '').toLowerCase().contains(q),
        )
        .toList();
    items.sort((a, b) {
      final pa = isPinned(a) ? 0 : 1;
      final pb = isPinned(b) ? 0 : 1;
      if (pa != pb) return pa - pb;
      return (b['at'] as String? ?? '').compareTo(a['at'] as String? ?? '');
    });
    return items;
  }

  /// Details পর্দায় select করা অংশ — সীমা ঠিক করে কেটে দেয়।
  static String selectedPart(String text, int start, int end) {
    final s = start.clamp(0, text.length);
    final e = end.clamp(s, text.length);
    return text.substring(s, e);
  }
}

/// ধরন অনুযায়ী বাংলা নাম।
String clipTypeLabel(String type, {bool sensitive = false}) {
  if (sensitive) return 'গোপন';
  return switch (type) {
    'link' => 'লিংক',
    'phone' => 'নম্বর',
    'email' => 'ইমেইল',
    'wifi' => 'Wi-Fi',
    'code' => 'কোড',
    'json' => 'JSON',
    _ => 'লেখা',
  };
}

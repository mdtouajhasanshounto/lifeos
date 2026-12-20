/// নোট editor-এর markup logic — সব pure function, test করা যায়।
///
/// Markup ভাষা (আগেরটাই, ডেটা বদলায় না):
///  - `**bold**`, `*italic*`, `__underline__`, `<big>…</big>`, `<small>…</small>`
///  - `# heading`, `- bullet`, `1. numbered`, `☐ checklist`, `☑ done`, `> quote`
library;

/// (নতুন text, নতুন selection start, নতুন selection end)
typedef MarkupEdit = ({String text, int start, int end});

int _clamp(int v, int len) => v < 0 ? len : (v > len ? len : v);

/// Selection-এর চারপাশে [before]/[after] বসায়; আগে থেকেই থাকলে খুলে ফেলে
/// (toggle)। খালি selection হলে জোড়া বসিয়ে কার্সর মাঝখানে রাখে, যাতে
/// লিখলেই bold/italic হয়। Invalid selection (-1) হলে শেষে বসায় — crash নয়।
MarkupEdit toggleWrap(
  String text,
  int selStart,
  int selEnd,
  String before,
  String after,
) {
  final len = text.length;
  var start = _clamp(selStart, len);
  var end = _clamp(selEnd, len);
  if (start > end) (start, end) = (end, start);
  final selected = text.substring(start, end);

  // Selection-এর ভেতরেই marker আছে → খুলে ফেলো।
  if (selected.length >= before.length + after.length &&
      selected.startsWith(before) &&
      selected.endsWith(after)) {
    final inner = selected.substring(
      before.length,
      selected.length - after.length,
    );
    return (
      text: text.substring(0, start) + inner + text.substring(end),
      start: start,
      end: start + inner.length,
    );
  }
  // Selection-এর বাইরে marker আছে → খুলে ফেলো।
  if (start >= before.length &&
      end + after.length <= len &&
      text.substring(start - before.length, start) == before &&
      text.substring(end, end + after.length) == after) {
    return (
      text:
          text.substring(0, start - before.length) +
          selected +
          text.substring(end + after.length),
      start: start - before.length,
      end: end - before.length,
    );
  }
  final newText =
      text.substring(0, start) +
      before +
      selected +
      after +
      text.substring(end);
  if (selected.isEmpty) {
    final caret = start + before.length;
    return (text: newText, start: caret, end: caret);
  }
  return (
    text: newText,
    start: start + before.length,
    end: end + before.length,
  );
}

enum LineKind { heading, bullet, numbered, checklist, quote }

final _prefixRe = RegExp(
  r'^(\s*)(#{1,3}\s+|[-*+]\s+(?:☐\s+|☑\s+|\[\s?\]\s+|\[x\]\s+)?|☐\s+|☑\s+|\[\s?\]\s+|\[x\]\s+|\d+[.)]\s+|>\s*)',
);

String _prefixFor(LineKind kind, int index) => switch (kind) {
  LineKind.heading => '# ',
  LineKind.bullet => '- ',
  LineKind.numbered => '${index + 1}. ',
  LineKind.checklist => '☐ ',
  LineKind.quote => '> ',
};

bool _hasKind(String line, LineKind kind) {
  final t = line.trimLeft();
  return switch (kind) {
    LineKind.heading => RegExp(r'^#{1,3}\s').hasMatch(t),
    LineKind.bullet =>
      RegExp(r'^[-*+]\s').hasMatch(t) &&
          !RegExp(r'^[-*+]\s+(☐|☑|\[)').hasMatch(t),
    LineKind.numbered => RegExp(r'^\d+[.)]\s').hasMatch(t),
    LineKind.checklist => RegExp(
      r'^(☐|☑|\[\s?\]|\[x\]|[-*+]\s+(☐|☑|\[\s?\]|\[x\]))\s',
    ).hasMatch(t),
    LineKind.quote => t.startsWith('>'),
  };
}

/// Selection যে লাইনগুলো ছুঁয়েছে সেগুলোতে prefix বসায়/খোলে (toggle)।
/// অন্য ধরনের prefix থাকলে বদলে দেয়, স্তূপ করে না। Numbered হলে
/// পরপর নম্বর দেয়। খালি লাইনে শুধু prefix বসে, লিখলেই item হবে।
MarkupEdit toggleLinePrefix(
  String text,
  int selStart,
  int selEnd,
  LineKind kind,
) {
  final len = text.length;
  var start = _clamp(selStart, len);
  var end = _clamp(selEnd, len);
  if (start > end) (start, end) = (end, start);

  final lineStart = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
  var lineEnd = text.indexOf('\n', end);
  if (lineEnd < 0) lineEnd = len;
  // Selection ঠিক লাইনের শেষে থাকলে পরের লাইন ধরবে না।
  if (end > start && end == lineStart && end > 0) {
    lineEnd = end - 1;
  }

  final block = text.substring(lineStart, lineEnd);
  final lines = block.split('\n');
  final allHave = lines.every((l) => l.trim().isEmpty || _hasKind(l, kind));

  var index = 0;
  final out = <String>[];
  for (final line in lines) {
    final m = _prefixRe.firstMatch(line);
    final indent = m?.group(1) ?? '';
    final rest = m == null ? line : line.substring(m.end);
    if (allHave) {
      out.add(rest.isEmpty && line.trim().isEmpty ? line : '$indent$rest');
    } else {
      out.add('$indent${_prefixFor(kind, index)}$rest');
    }
    index++;
  }
  final newBlock = out.join('\n');
  final newText =
      text.substring(0, lineStart) + newBlock + text.substring(lineEnd);
  // কার্সর: এক লাইন হলে prefix-এর পরে, বহু লাইন হলে পুরো block select।
  if (lines.length == 1) {
    final caret =
        lineStart +
        newBlock.length -
        (out.first.trimLeft().isEmpty ? 0 : _restLength(out.first));
    final pos = allHave
        ? lineStart + out.first.length
        : (out.first.trim() == _prefixFor(kind, 0).trim()
              ? lineStart + out.first.length
              : caret.clamp(lineStart, lineStart + newBlock.length));
    return (text: newText, start: pos, end: pos);
  }
  return (text: newText, start: lineStart, end: lineStart + newBlock.length);
}

int _restLength(String line) {
  final m = _prefixRe.firstMatch(line);
  return m == null ? line.length : line.length - m.end;
}

/// Checklist লাইনের টিক বদলায় (☐↔☑, [ ]↔[x])। না থাকলে text অপরিবর্তিত।
String toggleCheckLine(String text, int lineIndex) {
  final lines = text.split('\n');
  if (lineIndex < 0 || lineIndex >= lines.length) return text;
  var l = lines[lineIndex];
  if (l.contains('☐')) {
    l = l.replaceFirst('☐', '☑');
  } else if (l.contains('☑')) {
    l = l.replaceFirst('☑', '☐');
  } else if (l.contains('[ ]')) {
    l = l.replaceFirst('[ ]', '[x]');
  } else if (l.contains('[x]')) {
    l = l.replaceFirst('[x]', '[ ]');
  } else {
    return text;
  }
  lines[lineIndex] = l;
  return lines.join('\n');
}

/// Checklist অগ্রগতি: (মোট, টিক দেওয়া)।
({int total, int done}) checklistProgress(String text) {
  var total = 0;
  var done = 0;
  for (final line in text.split('\n')) {
    final t = line.trimLeft();
    if (RegExp(r'^(☐|\[\s?\]|[-*+]\s+(☐|\[\s?\]))\s').hasMatch(t)) {
      total++;
    } else if (RegExp(r'^(☑|\[x\]|[-*+]\s+(☑|\[x\]))\s').hasMatch(t)) {
      total++;
      done++;
    }
  }
  return (total: total, done: done);
}

/// কার্সরের চারপাশে marker আছে কিনা — toolbar active দেখাতে।
bool isWrapped(String text, int selStart, int selEnd, String marker) {
  final len = text.length;
  var start = _clamp(selStart, len);
  var end = _clamp(selEnd, len);
  if (start > end) (start, end) = (end, start);
  final selected = text.substring(start, end);
  if (selected.startsWith(marker) &&
      selected.endsWith(marker) &&
      selected.length >= marker.length * 2) {
    return true;
  }
  return start >= marker.length &&
      end + marker.length <= len &&
      text.substring(start - marker.length, start) == marker &&
      text.substring(end, end + marker.length) == marker;
}

/// তারিখ অনুযায়ী ভাগ: আজ / গতকাল / আগের।
String noteDayGroup(DateTime updatedAt, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(updatedAt.year, updatedAt.month, updatedAt.day);
  final diff = today.difference(day).inDays;
  if (diff <= 0) return 'আজ';
  if (diff == 1) return 'গতকাল';
  return 'আগের';
}

/// খোঁজা: title, লেখা (markup ছাড়া), ট্যাগ, ফোল্ডার — সব জায়গায়।
bool noteMatchesQuery({
  required String title,
  required String plainContent,
  required List<String> tags,
  String? folder,
  required String query,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  if (title.toLowerCase().contains(q)) return true;
  if (plainContent.toLowerCase().contains(q)) return true;
  if (folder != null && folder.toLowerCase().contains(q)) return true;
  return tags.any((t) => t.toLowerCase().contains(q));
}

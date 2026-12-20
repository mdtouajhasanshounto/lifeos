import 'dart:convert';

import 'ai_enhancer.dart';
import 'text_normalizer.dart';

/// নোটের ভুল/প্রস্তাব — লেখায় লাল দাগ, চাপ দিলে ঠিক।
class NoteIssue {
  final int start;
  final int end;
  final String original;
  final List<String> suggestions;
  final String kind; // বানান | বড় হাতের | Banglish

  const NoteIssue({
    required this.start,
    required this.end,
    required this.original,
    required this.suggestions,
    required this.kind,
  });
}

enum NoteArrangeStyle { beautiful, list, summary, title }

extension NoteArrangeStyleX on NoteArrangeStyle {
  String get label => switch (this) {
    NoteArrangeStyle.beautiful => 'সুন্দর নোট',
    NoteArrangeStyle.list => 'তালিকা',
    NoteArrangeStyle.summary => 'সারাংশ',
    NoteArrangeStyle.title => 'শিরোনাম বসাও',
  };

  String get task => switch (this) {
    NoteArrangeStyle.summary => 'সারাংশ',
    NoteArrangeStyle.title => 'শিরোনাম',
    _ => 'নোট সাজানো',
  };
}

class NoteAiResult {
  final String text;
  final bool usedOnline;
  final String? provider;
  const NoteAiResult(this.text, {this.usedOnline = false, this.provider});
}

class NoteAi {
  NoteAi._();

  /// সাধারণ বানান ভুল → শুদ্ধ (offline-ও ধরে)।
  static const _misspellings = <String, String>{
    'তেলাওয়াত': 'তিলাওয়াত',
    'ইনশাআল্লাহাই': 'ইনশাআল্লাহ',
    'ইনশাল্লাহ': 'ইনশাআল্লাহ',
    'আলহামদুলিল্লাহি': 'আলহামদুলিল্লাহ',
    'নামাজে': 'নামাজে',
    'কুরআন': 'কুরআন',
    'মসজিদে': 'মসজিদে',
    'বন্ধুদের': 'বন্ধুদের',
    'কেনাকাটা': 'কেনাকাটা',
    'হইছে': 'হয়েছে',
    'করছি': 'করছি',
    'যাইতেছি': 'যাচ্ছি',
    'আসতেছি': 'আসছি',
    'খাইতেছি': 'খাচ্ছি',
    'বলতেছি': 'বলছি',
    'দেখতেছি': 'দেখছি',
    'করতেছি': 'করছি',
    'হইলো': 'হলো',
    'গেলাম': 'গেলাম',
    'আসিলাম': 'এলাম',
    'ভূল': 'ভুল',
    'শুদ্ব': 'শুদ্ধ',
    'অনেকগুলা': 'অনেকগুলো',
    'কিছুটা': 'কিছুটা',
    'সবগুলা': 'সবগুলো',
    'এগুলা': 'এগুলো',
    'ওগুলা': 'ওগুলো',
    'করবো': 'করব',
    'যাবো': 'যাব',
    'খাবো': 'খাব',
    'হবো': 'হব',
    'দিবো': 'দেব',
    'নিবো': 'নেব',
    'পড়বো': 'পড়ব',
    'লিখবো': 'লিখব',
  };

  static const _properNames = <String, String>{
    'shanto': 'Shanto',
    'dhaka': 'Dhaka',
    'bangladesh': 'Bangladesh',
    'allah': 'Allah',
    'inshaallah': 'InshaAllah',
    'alhamdulillah': 'Alhamdulillah',
    'ramadan': 'Ramadan',
    'eid': 'Eid',
    'quran': 'Quran',
    'islam': 'Islam',
    'lifeos': 'LifeOS',
    'gemini': 'Gemini',
    'chatgpt': 'ChatGPT',
    'youtube': 'YouTube',
    'facebook': 'Facebook',
    'google': 'Google',
  };

  /// লেখাটা Banglish কিনা — ল্যাটিন হরফের ভাগ দেখে।
  static bool looksBanglish(String text) {
    final latin = RegExp(r'[A-Za-z]').allMatches(text).length;
    final bangla = RegExp(r'[\u0980-\u09FF]').allMatches(text).length;
    final words = RegExp(r'[A-Za-z]{2,}').allMatches(text).length;
    return words >= 3 && latin > bangla;
  }

  /// Offline যাচাই — বানান অভিধান + বড় হাতের প্রস্তাব।
  static List<NoteIssue> checkOffline(String text) {
    final issues = <NoteIssue>[];
    final seen = <String>{};
    void add(NoteIssue issue) {
      if (issue.original == issue.suggestions.first) return;
      if (!seen.add('${issue.start}:${issue.end}')) return;
      issues.add(issue);
    }

    for (final e in _misspellings.entries) {
      if (e.key == e.value) continue;
      var from = 0;
      while (true) {
        final i = text.indexOf(e.key, from);
        if (i < 0) break;
        add(
          NoteIssue(
            start: i,
            end: i + e.key.length,
            original: e.key,
            suggestions: [e.value, '${e.key}ই থাক'],
            kind: 'বানান',
          ),
        );
        from = i + e.key.length;
      }
    }

    // নামের বড় হাতের অক্ষর।
    for (final m in RegExp(r'[A-Za-z]+').allMatches(text)) {
      final word = m.group(0)!;
      final proper = _properNames[word.toLowerCase()];
      if (proper != null && word != proper) {
        add(
          NoteIssue(
            start: m.start,
            end: m.end,
            original: word,
            suggestions: [proper],
            kind: 'বড় হাতের',
          ),
        );
      }
    }

    // বাক্যের শুরুতে ছোট হাতের ইংরেজি অক্ষর।
    for (final m in RegExp(
      r'(^|[.!?।]\s+)([a-z][A-Za-z]*)',
      multiLine: true,
    ).allMatches(text)) {
      final word = m.group(2)!;
      if (_properNames.containsKey(word.toLowerCase())) continue;
      final start = m.start + m.group(0)!.length - word.length;
      add(
        NoteIssue(
          start: start,
          end: start + word.length,
          original: word,
          suggestions: ['${word[0].toUpperCase()}${word.substring(1)}'],
          kind: 'বড় হাতের',
        ),
      );
    }

    issues.sort((a, b) => a.start.compareTo(b.start));
    return issues;
  }

  /// AI দিয়ে যাচাই (key থাকলে) + offline মিলিয়ে। ব্যর্থ হলে offline-ই।
  static Future<List<NoteIssue>> check(String text) async {
    final offline = checkOffline(text);
    if (text.trim().length < 8) return offline;
    try {
      final r = await AiEnhancer.completeText(
        'তুমি বাংলা বানান যাচাইকারী। শুধু JSON দাও: '
        '{"issues":[{"original":"ভুল শব্দ","suggestion":"শুদ্ধ শব্দ"}]}। '
        'original হুবহু লেখা থেকে নাও। ভুল না থাকলে খালি তালিকা। '
        'নাম/জায়গার বড় হাতের অক্ষরও ধরো। ব্যাখ্যা নয়।',
        text,
        task: 'ভুল ঠিক করা',
        jsonMode: true,
        temperature: 0.1,
      );
      if (r == null) return offline;
      final decoded = jsonDecode(r.text);
      final list = decoded is Map ? decoded['issues'] : null;
      if (list is! List) return offline;
      final merged = [...offline];
      final used = offline.map((i) => '${i.start}:${i.end}').toSet();
      for (final raw in list.whereType<Map>()) {
        final original = '${raw['original'] ?? ''}'.trim();
        final suggestion = '${raw['suggestion'] ?? ''}'.trim();
        if (original.isEmpty || suggestion.isEmpty) continue;
        if (original == suggestion) continue;
        var from = 0;
        while (true) {
          final i = text.indexOf(original, from);
          if (i < 0) break;
          final key = '$i:${i + original.length}';
          if (used.add(key)) {
            merged.add(
              NoteIssue(
                start: i,
                end: i + original.length,
                original: original,
                suggestions: [suggestion, '$originalই থাক'],
                kind: 'বানান',
              ),
            );
          }
          from = i + original.length;
        }
      }
      merged.sort((a, b) => a.start.compareTo(b.start));
      return merged;
    } catch (_) {
      return offline;
    }
  }

  /// একটা প্রস্তাব বসানো — বাকি লেখা হুবহু থাকে।
  static String applyIssue(String text, NoteIssue issue, String suggestion) {
    if (issue.start < 0 || issue.end > text.length) return text;
    if (text.substring(issue.start, issue.end) != issue.original) return text;
    if (suggestion == '${issue.original}ই থাক') return text;
    return text.replaceRange(issue.start, issue.end, suggestion);
  }

  /// সব ভুল একবারে ঠিক — প্রতিটার প্রথম প্রস্তাব, পেছন থেকে বসে
  /// যাতে আগের জায়গার হিসাব না নড়ে। ওভারল্যাপ/বদলে যাওয়া বাদ।
  static (String, int) applyAllIssues(String text, List<NoteIssue> issues) {
    final sorted = [...issues]..sort((a, b) => b.start.compareTo(a.start));
    var out = text;
    var count = 0;
    var minStart = text.length + 1;
    for (final issue in sorted) {
      if (issue.suggestions.isEmpty) continue;
      final suggestion = issue.suggestions.first;
      if (suggestion == '${issue.original}ই থাক') continue;
      if (issue.start < 0 || issue.end > text.length) continue;
      if (issue.end > minStart) continue; // ওভারল্যাপ
      if (text.substring(issue.start, issue.end) != issue.original) continue;
      out = out.replaceRange(issue.start, issue.end, suggestion);
      minStart = issue.start;
      count++;
    }
    return (out, count);
  }

  /// Banglish → বাংলা। AI থাকলে AI, না থাকলে offline অভিধান।
  static Future<NoteAiResult> banglishToBangla(String text) async {
    try {
      final r = await AiEnhancer.completeText(
        'Banglish (ইংরেজি হরফে বাংলা) লেখাকে বাংলা হরফে বদলাও। '
        'মানে বদলাবে না, নাম ঠিক রাখো, শুধু বদলানো লেখাটা দাও।',
        text,
        task: 'Banglish > বাংলা',
        temperature: 0.2,
      );
      if (r != null && r.text.trim().isNotEmpty) {
        return NoteAiResult(
          r.text.trim(),
          usedOnline: true,
          provider: r.provider,
        );
      }
    } catch (_) {
      // offline-এ নামা
    }
    final n = TextNormalizer.run(text);
    return NoteAiResult(n.text);
  }

  /// সাজাও — ধরন অনুযায়ী। AI থাকলে AI, না থাকলে offline গোছানো।
  static Future<NoteAiResult> arrange(
    String text,
    NoteArrangeStyle style,
  ) async {
    final system = switch (style) {
      NoteArrangeStyle.beautiful =>
        'বাংলা নোট সুন্দর করে সাজাও: শিরোনাম #, পয়েন্ট - বুলেট, '
            'বানান ঠিক করো, মানে বদলাবে না। শুধু সাজানো নোটটা দাও।',
      NoteArrangeStyle.list =>
        'লেখাটাকে পরিষ্কার তালিকা বানাও: প্রতিটি বিষয় "- " দিয়ে আলাদা লাইনে, '
            'বানান ঠিক করো, নতুন কিছু যোগ করবে না। শুধু তালিকাটা দাও।',
      NoteArrangeStyle.summary =>
        'লেখাটার সংক্ষিপ্ত সারাংশ বাংলায় দাও (৩-৫ লাইন)। '
            'মূল কথাগুলো থাকবে, নতুন তথ্য নয়। শুধু সারাংশটা দাও।',
      NoteArrangeStyle.title =>
        'নোটটার জন্য একটা ছোট শিরোনাম দাও, তারপর মূল লেখাটা হুবহু রাখো। '
            'আকার: প্রথম লাইনে "# শিরোনাম", তারপর খালি লাইন, তারপর মূল লেখা।',
    };
    try {
      final r = await AiEnhancer.completeText(
        system,
        text,
        task: style.task,
        temperature: 0.35,
      );
      if (r != null && r.text.trim().isNotEmpty) {
        return NoteAiResult(
          r.text.trim(),
          usedOnline: true,
          provider: r.provider,
        );
      }
    } catch (_) {
      // offline-এ নামা
    }
    return NoteAiResult(arrangeOffline(text, style));
  }

  static String arrangeOffline(String text, NoteArrangeStyle style) {
    final lines = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return text;
    switch (style) {
      case NoteArrangeStyle.list:
        return lines
            .map((l) => l.startsWith('-') || l.startsWith('•') ? l : '- $l')
            .join('\n');
      case NoteArrangeStyle.summary:
        final sentences = text
            .replaceAll('\n', ' ')
            .split(RegExp(r'(?<=[।.!?])\s+'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        return sentences.take(3).join(' ');
      case NoteArrangeStyle.title:
        final first = lines.first.replaceFirst(RegExp(r'^#+\s*'), '');
        final title = first.length > 40 ? '${first.substring(0, 40)}…' : first;
        return '# $title\n\n$text';
      case NoteArrangeStyle.beautiful:
        final first = lines.first.replaceFirst(RegExp(r'^#+\s*'), '');
        final rest = lines
            .skip(1)
            .map((l) => l.startsWith('-') || l.startsWith('#') ? l : '- $l');
        return ['# $first', ...rest].join('\n');
    }
  }
}

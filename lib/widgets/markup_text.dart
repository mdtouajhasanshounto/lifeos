import 'package:flutter/material.dart';
import 'package:lifeos/services/note_markup.dart';
import 'package:lifeos/theme/app_theme.dart';

/// A small markdown-ish renderer used by the advanced notes editor.
///
/// Block rules:
///  - `# `, `## `, `### `  -> headings
///  - `- `                  -> bullet point
///  - `1. `, `2. ` ...      -> numbered item
///
/// Inline rules:
///  - `**text**`            -> bold
///  - `*text*`              -> italic
///  - `__text__`            -> underline
///  - `<big>text</big>`     -> larger font
///  - `<small>text</small>` -> smaller font
///  - `<b>`, `<i>`, `<u>`   -> tag aliases
class MarkupText extends StatelessWidget {
  final String content;
  final Color? baseColor;

  /// When true, checklist boxes become tappable; [onToggleCheck] receives the
  /// 0-based line index of the tapped item.
  final bool interactiveChecks;
  final ValueChanged<int>? onToggleCheck;

  const MarkupText(
    this.content, {
    super.key,
    this.baseColor,
    this.interactiveChecks = false,
    this.onToggleCheck,
  });

  static final RegExp _inlineRe = RegExp(
    r'(\*\*([^*]+)\*\*)|(\*([^*]+)\*)|(__([^_]+)__)|(<big>|</big>)|(<small>|</small>)|(<b>|</b>)|(<i>|</i>)|(<u>|</u>)',
  );

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final color = baseColor ?? c.textPrimary;
    final lines = content.replaceAll('\r\n', '\n').split('\n');
    const pad = EdgeInsets.only(bottom: 4);
    final children = <Widget>[];
    int auto = 0;
    int lineIndex = 0;
    for (final raw in lines) {
      final curLine = lineIndex;
      lineIndex++;
      final line = raw.trimRight();
      if (line.isEmpty) {
        children.add(const SizedBox(height: 8));
        continue;
      }
      final trimmed = line.trimLeft();
      final inherited = DefaultTextStyle.of(context).style;
      TextStyle base = TextStyle(
        fontSize: 14,
        height: 1.5,
        color: color,
        fontFamily: inherited.fontFamily,
        fontFamilyFallback: inherited.fontFamilyFallback,
      );
      String display = trimmed;
      bool bullet = false;
      bool numbered = false;
      bool quote = false;
      bool checklist = false;
      bool checked = false;
      if (trimmed == '---' || trimmed == '***') {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Container(
              height: 1.4,
              decoration: BoxDecoration(
                color: AppTheme.of(context).textSecondary
                    .withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('### ')) {
        display = trimmed.substring(4);
        base = base.copyWith(fontSize: 16, fontWeight: FontWeight.w700);
      } else if (trimmed.startsWith('## ')) {
        display = trimmed.substring(3);
        base = base.copyWith(fontSize: 19, fontWeight: FontWeight.w700);
      } else if (trimmed.startsWith('# ')) {
        display = trimmed.substring(2);
        base = base.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          height: 1.3,
        );
      } else if (trimmed.startsWith('> ')) {
        display = trimmed.substring(2);
        quote = true;
      } else if (trimmed.startsWith('- ')) {
        var rest = trimmed.substring(2);
        final chk = RegExp(r'^(\[\s?\]|\[x\]|☐|☑)\s+').firstMatch(rest);
        if (chk != null) {
          checklist = true;
          checked = chk.group(1)!.contains('x') || chk.group(1) == '☑';
          display = rest.substring(chk.group(0)!.length);
        } else {
          display = rest;
          bullet = true;
        }
      } else {
        final chk = RegExp(r'^(\[\s?\]|\[x\]|☐|☑)\s+').firstMatch(trimmed);
        if (chk != null) {
          checklist = true;
          checked = chk.group(1)!.contains('x') || chk.group(1) == '☑';
          display = trimmed.substring(chk.group(0)!.length);
        } else {
          final num = RegExp(r'^(\d+)[.)]\s+').firstMatch(trimmed);
          if (num != null) {
            auto = int.parse(num.group(1)!);
            display = trimmed.substring(num.group(0)!.length);
            numbered = true;
          }
        }
      }
      final spans = _parseInline(display, base);
      if (!numbered) auto = 0;
      if (bullet || numbered) {
        children.add(
          RichText(
            text: TextSpan(
              style: base,
              children: [
                TextSpan(
                  text: numbered ? '$auto. ' : '•  ',
                  style: TextStyle(
                    color: AppTheme.of(context).primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                ...spans,
              ],
            ),
            textScaler: MediaQuery.textScalerOf(context),
          ),
        );
        if (numbered) auto++;
      } else if (checklist) {
        final box = GestureDetector(
          onTap: interactiveChecks && onToggleCheck != null
              ? () => onToggleCheck!(curLine)
              : null,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.only(top: 2, right: 6),
            child: Icon(
              checked
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 16,
              color: checked
                  ? AppTheme.of(context).primary
                  : AppTheme.of(context).textSecondary,
            ),
          ),
        );
        children.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              box,
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: base.copyWith(
                      decoration: checked ? TextDecoration.lineThrough : null,
                    ),
                    children: spans,
                  ),
                  textScaler: MediaQuery.textScalerOf(context),
                ),
              ),
            ],
          ),
        );
      } else if (quote) {
        children.add(
          Container(
            padding: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: AppTheme.of(context).primary.withValues(alpha: 0.6),
                  width: 3,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: RichText(
                text: TextSpan(
                  style: base.copyWith(
                    fontStyle: FontStyle.italic,
                    color: AppTheme.of(context).textSecondary,
                  ),
                  children: spans,
                ),
                textScaler: MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        );
      } else {
        children.add(
          RichText(
            text: TextSpan(style: base, children: spans),
            textScaler: MediaQuery.textScalerOf(context),
          ),
        );
      }
      children.add(Padding(padding: pad, child: const SizedBox.shrink()));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  List<TextSpan> _parseInline(String s, TextStyle base) {
    final spans = <TextSpan>[];
    final tags = <String>[]; // active open tags: b, i, u, big, small
    final matches = _inlineRe.allMatches(s).toList();
    int pos = 0;
    for (final m in matches) {
      if (m.start > pos) {
        spans.add(
          TextSpan(text: s.substring(pos, m.start), style: _apply(base, tags)),
        );
      }
      pos = m.end;
      // classify
      String? wrapped;
      String? open;
      String? close;
      if (m.group(1) != null) wrapped = m.group(2);
      if (m.group(3) != null) wrapped = m.group(4);
      if (m.group(5) != null) wrapped = m.group(6);
      final tagTok = m.group(7) ?? m.group(8) ?? m.group(9) ?? m.group(10);
      if (tagTok != null) {
        if (tagTok.startsWith('</')) {
          close = tagTok.substring(2, tagTok.length - 1);
        } else {
          open = tagTok.substring(1, tagTok.length - 1);
        }
      }
      if (wrapped != null) {
        final tag = m.group(1) != null ? 'b' : (m.group(3) != null ? 'i' : 'u');
        spans.add(TextSpan(text: wrapped, style: _apply(base, [...tags, tag])));
      } else if (open != null) {
        tags.add(open);
      } else if (close != null) {
        tags.remove(close);
      }
    }
    if (pos < s.length) {
      spans.add(TextSpan(text: s.substring(pos), style: _apply(base, tags)));
    }
    return spans;
  }

  TextStyle _apply(TextStyle base, List<String> tags) {
    var st = base;
    if (tags.contains('b')) st = st.copyWith(fontWeight: FontWeight.w700);
    if (tags.contains('i')) st = st.copyWith(fontStyle: FontStyle.italic);
    if (tags.contains('u'))
      st = st.copyWith(decoration: TextDecoration.underline);
    if (tags.contains('big'))
      st = st.copyWith(fontSize: (st.fontSize ?? 14) + 4);
    if (tags.contains('small'))
      st = st.copyWith(fontSize: ((st.fontSize ?? 14) - 2).clamp(9.0, 30.0));
    return st;
  }

  /// Renders markup into a `TextSpan` for the note editor: the formatted
  /// text shows formatted while typing, and the markers themselves stay
  /// visible but faint. Keeping every character rendered is what keeps the
  /// caret/selection offsets exact — hiding markers made the cursor land
  /// in the wrong place and bold feel broken.
  static TextSpan renderInlineSpans(String text, TextStyle base) {
    final spans = <TextSpan>[];
    final buf = StringBuffer();
    var bold = false;
    var italic = false;
    var under = false;
    var big = false;
    var small = false;

    void flush() {
      if (buf.isEmpty) return;
      var st = base;
      if (bold) st = st.copyWith(fontWeight: FontWeight.w700);
      if (italic) st = st.copyWith(fontStyle: FontStyle.italic);
      if (under) st = st.copyWith(decoration: TextDecoration.underline);
      if (big) st = st.copyWith(fontSize: (st.fontSize ?? 14) + 3);
      if (small)
        st = st.copyWith(
          fontSize: ((st.fontSize ?? 14) - 1.5).clamp(9.0, 30.0),
        );
      spans.add(TextSpan(text: buf.toString(), style: st));
      buf.clear();
    }

    void marker(String m) {
      flush();
      spans.add(
        TextSpan(
          text: m,
          style: base.copyWith(
            color: (base.color ?? const Color(0xFF888888)).withValues(
              alpha: 0.35,
            ),
            fontWeight: FontWeight.w400,
            fontStyle: FontStyle.normal,
            decoration: TextDecoration.none,
          ),
        ),
      );
    }

    var i = 0;
    while (i < text.length) {
      final rest = text.substring(i);
      if (rest.startsWith('**')) {
        marker('**');
        bold = !bold;
        i += 2;
      } else if (rest.startsWith('__')) {
        marker('__');
        under = !under;
        i += 2;
      } else if (rest.startsWith('*')) {
        marker('*');
        italic = !italic;
        i += 1;
      } else if (rest.startsWith('<big>')) {
        marker('<big>');
        big = true;
        i += 5;
      } else if (rest.startsWith('</big>')) {
        marker('</big>');
        big = false;
        i += 6;
      } else if (rest.startsWith('<small>')) {
        marker('<small>');
        small = true;
        i += 7;
      } else if (rest.startsWith('</small>')) {
        marker('</small>');
        small = false;
        i += 8;
      } else if (rest.startsWith('<b>')) {
        marker('<b>');
        bold = true;
        i += 3;
      } else if (rest.startsWith('</b>')) {
        marker('</b>');
        bold = false;
        i += 4;
      } else if (rest.startsWith('<i>')) {
        marker('<i>');
        italic = true;
        i += 3;
      } else if (rest.startsWith('</i>')) {
        marker('</i>');
        italic = false;
        i += 4;
      } else if (rest.startsWith('<u>')) {
        marker('<u>');
        under = true;
        i += 3;
      } else if (rest.startsWith('</u>')) {
        marker('</u>');
        under = false;
        i += 4;
      } else {
        final code = text.codeUnitAt(i);
        buf.writeCharCode(code);
        i++;
        // keep surrogate pairs (emoji) together
        if (code >= 0xD800 && code <= 0xDBFF && i < text.length) {
          buf.writeCharCode(text.codeUnitAt(i));
          i++;
        }
      }
    }
    flush();
    return TextSpan(style: base, children: spans);
  }
}

/// Removes all markup tokens so plain text can be used for search/preview.
String stripMarkup(String s) {
  var out = s.replaceAll('\r\n', '\n');
  out = out
      .replaceAllMapped(
        RegExp(r'(\*{2}|_{2})(.*?)\1', multiLine: true),
        (m) => m.group(2) ?? '',
      )
      .replaceAllMapped(RegExp(r'\*(.*?)\*'), (m) => m.group(1) ?? '')
      .replaceAll(RegExp(r'</?(big|small)>'), '')
      .replaceAll(RegExp(r'</?[biu]>'), '');
  final lines = out
      .split('\n')
      .map((l) {
        var t = l;
        if (t.trim() == '---' || t.trim() == '***') return ' ';
        t = t.replaceFirst(RegExp(r'^#{1,3} '), '');
        t = t.replaceFirst(RegExp(r'^>\s+'), '');
        t = t.replaceFirst(RegExp(r'^[-*+]\s+(\[\s?\]|\[x\]|☐|☑)\s+'), '');
        t = t.replaceFirst(RegExp(r'^(\[\s?\]|\[x\]|☐|☑)\s+'), '');
        t = t
            .replaceFirst(RegExp(r'^\d+[.)]\s+'), '')
            .replaceFirst(RegExp(r'^-\s+'), '');
        return t;
      })
      .join('\n');
  return lines.trim();
}

/// Wraps the selection with [before]/[after], or unwraps when already
/// wrapped (toggle). Empty selection: pair inserted, caret in the middle.
/// Invalid selection never crashes.
TextSelection wrapSelection(
  TextEditingController ctrl,
  TextSelection sel,
  String before,
  String after,
) {
  final r = toggleWrap(ctrl.text, sel.start, sel.end, before, after);
  ctrl.value = TextEditingValue(
    text: r.text,
    selection: TextSelection(baseOffset: r.start, extentOffset: r.end),
  );
  return ctrl.selection;
}

/// Toggles a line prefix (heading/bullet/numbered/checklist/quote) on the
/// selected lines. [token] is the prefix text ('# ', '- ', '1. ', '☐ ', '> ').
TextSelection insertToken(
  TextEditingController ctrl,
  TextSelection sel,
  String token, {
  bool block = false,
}) {
  if (!block) {
    final r = toggleWrap(ctrl.text, sel.start, sel.end, token, '');
    ctrl.value = TextEditingValue(
      text: r.text,
      selection: TextSelection(baseOffset: r.start, extentOffset: r.end),
    );
    return ctrl.selection;
  }
  final kind = switch (token.trim()) {
    '#' => LineKind.heading,
    '-' || '*' || '+' => LineKind.bullet,
    '☐' || '[ ]' => LineKind.checklist,
    '>' => LineKind.quote,
    _ => LineKind.numbered,
  };
  final r = toggleLinePrefix(ctrl.text, sel.start, sel.end, kind);
  ctrl.value = TextEditingValue(
    text: r.text,
    selection: TextSelection(baseOffset: r.start, extentOffset: r.end),
  );
  return ctrl.selection;
}

/// Copy/share-এর জন্য পাঠযোগ্য লেখা: markup marker বাদ, কিন্তু checklist-এর
/// ☐/☑ আর bullet থাকে — যাতে copy করা তালিকা তালিকাই থাকে।
String plainNoteText(String title, String content) {
  final lines = <String>[];
  for (final raw in content.replaceAll('\r\n', '\n').split('\n')) {
    final t = raw.trimLeft();
    final chk = RegExp(r'^(?:[-*+]\s+)?(☐|☑|\[\s?\]|\[x\])\s+(.*)$')
        .firstMatch(t);
    if (chk != null) {
      final done = chk.group(1) == '☑' || chk.group(1) == '[x]';
      lines.add('${done ? '☑' : '☐'} ${stripMarkup(chk.group(2)!)}');
    } else if (RegExp(r'^[-*+]\s+').hasMatch(t)) {
      lines.add('- ${stripMarkup(t.replaceFirst(RegExp(r'^[-*+]\s+'), ''))}');
    } else {
      lines.add(stripMarkup(raw));
    }
  }
  final body = lines.join('\n').trim();
  final head = title.trim();
  if (head.isEmpty) return body;
  return body.isEmpty ? head : '$head\n\n$body';
}

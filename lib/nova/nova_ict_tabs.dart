import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:lifeos/services/ai_enhancer.dart';
import 'package:lifeos/theme/app_theme.dart';

import 'calculator_engine.dart';
import 'nova_widgets.dart' show novaExplain, novaSaveHistory;

/// ICT Number System: binary/octal/decimal/hex বদল + logic gate।
class NumberSystemTab extends StatefulWidget {
  const NumberSystemTab({super.key});
  @override
  State<NumberSystemTab> createState() => _NumberSystemTabState();
}

class _NumberSystemTabState extends State<NumberSystemTab> {
  final _input = TextEditingController(text: '25');
  int _base = 10;
  bool _a = true;
  bool _b = false;

  static const _bases = [
    (2, 'Binary'),
    (8, 'Octal'),
    (10, 'Decimal'),
    (16, 'Hex'),
  ];

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final result = calcNumberSystem(_input.text, _base);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      children: [
        _card(
          c,
          'সংখ্যা পদ্ধতি বদল',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 7,
                children: [
                  for (final b in _bases)
                    ChoiceChip(
                      label: Text('${b.$2} (${b.$1})'),
                      selected: _base == b.$1,
                      onSelected: (_) => setState(() => _base = b.$1),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _input,
                onChanged: (_) => setState(() {}),
                style: TextStyle(color: c.textPrimary, fontSize: 20),
                decoration: InputDecoration(
                  labelText: 'সংখ্যা লিখুন',
                  hintText: _base == 16 ? 'যেমন FF' : 'যেমন 1010',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 14),
              if (result == null)
                Text(
                  'এই base-এ সংখ্যাটা ঠিক নয়',
                  style: TextStyle(color: c.expense),
                )
              else ...[
                _row(c, 'Binary (2)', result.binary),
                _row(c, 'Octal (8)', result.octal),
                _row(c, 'Decimal (10)', '${result.decimal}'),
                _row(c, 'Hexadecimal (16)', result.hex),
                const SizedBox(height: 6),
                Text(
                  'ধাপ: প্রথমে Decimal-এ নিন (${result.decimal}), '
                  'তারপর ভাগশেষ সাজিয়ে অন্য base।',
                  style: TextStyle(color: c.textSecondary, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          c,
          'Logic Gate',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  _bitToggle(c, 'A', _a, (v) => setState(() => _a = v)),
                  _bitToggle(c, 'B', _b, (v) => setState(() => _b = v)),
                ],
              ),
              const SizedBox(height: 12),
              for (final gate in calcLogicGates)
                _row(
                  c,
                  gate == 'NOT' ? 'NOT A' : '$gate (A, B)',
                  calcLogicGate(gate, _a, _b) ? '1' : '0',
                  strong: true,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bitToggle(
    AppColors c,
    String label,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label = ',
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        ChoiceChip(
          label: const Text('0'),
          selected: !value,
          onSelected: (_) => onChanged(false),
        ),
        const SizedBox(width: 6),
        ChoiceChip(
          label: const Text('1'),
          selected: value,
          onSelected: (_) => onChanged(true),
        ),
      ],
    );
  }
}

/// AI Teacher: হিসাবের ধাপ সহজ বাংলায় বোঝানো।
/// Online AI চালু থাকলে Gemini/GPT, নইলে offline ধাপ-ব্যাখ্যা।
class AiTeacherTab extends StatefulWidget {
  const AiTeacherTab({super.key});
  @override
  State<AiTeacherTab> createState() => _AiTeacherTabState();
}

class _AiTeacherTabState extends State<AiTeacherTab> {
  final _input = TextEditingController(text: '1250+340×2');
  String? _answer;
  List<String> _steps = const [];
  String? _note;
  bool _loading = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _explain() async {
    final q = _input.text.trim();
    if (q.isEmpty) return;
    setState(() => _loading = true);
    final r = CalculatorEngine.evaluate(q);
    var note = novaExplain('calc', q);
    // Online AI থাকলে সহজ ব্যাখ্যা চাওয়া; না থাকলে offline-ই যথেষ্ট।
    try {
      final json = await AiEnhancer.completeJson(
        'তুমি একজন বাংলা গণিত শিক্ষক। শুধু JSON দাও: '
            '{"explanation":"সহজ বাংলায় ২-৩ লাইনে ব্যাখ্যা"}',
        'হিসাব: $q${r.ok ? '\nউত্তর: ${calcFormat(r.value!)}' : ''}',
      );
      if (json != null) {
        final decoded = jsonDecode(json);
        final text = decoded is Map ? decoded['explanation'] : null;
        if (text is String && text.trim().isNotEmpty) note = text.trim();
      }
    } catch (_) {
      // offline ব্যাখ্যাই থাকবে
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _answer = r.ok ? calcFormat(r.value!) : (r.error ?? 'হিসাব করা যায়নি');
      _steps = r.steps;
      _note = note;
    });
    if (r.ok) {
      novaSaveHistory(
        category: 'ai_teacher',
        expr: q,
        result: calcFormat(r.value!),
        steps: r.steps,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      children: [
        _card(
          c,
          'AI Teacher — ধাপে ধাপে বুঝুন',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _input,
                style: TextStyle(color: c.textPrimary, fontSize: 19),
                decoration: const InputDecoration(
                  labelText: 'হিসাব লিখুন',
                  hintText: 'যেমন (25+15)×4 অথবা sin(30)',
                  isDense: true,
                ),
                onSubmitted: (_) => _explain(),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _loading ? null : _explain,
                  icon: _loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.school_outlined, size: 18),
                  label: const Text('বুঝিয়ে দাও'),
                ),
              ),
              if (_answer != null) ...[
                const SizedBox(height: 16),
                Text(
                  'উত্তর: $_answer',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (_steps.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (var i = 0; i < _steps.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${i + 1}. ',
                            style: TextStyle(
                              color: c.notebook ? c.textSecondary : c.glow,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              _steps[i],
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 14.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (_note != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (c.notebook ? c.textPrimary : c.glow).withValues(
                        alpha: 0.08,
                      ),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: (c.notebook ? c.textPrimary : c.glow).withValues(
                          alpha: 0.35,
                        ),
                      ),
                    ),
                    child: Text(
                      _note!,
                      style: TextStyle(color: c.textPrimary, height: 1.55),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          c,
          'ঝটপট শিখুন',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final tip in const [
                'আগে বন্ধনীর ভেতরের হিসাব, তারপর গুণ-ভাগ, শেষে যোগ-বিয়োগ।',
                'শতাংশ: 200+10% মানে 200-এর 10% (20) যোগ = 220।',
                'Binary-তে শুধু 0 আর 1; Decimal 25 = Binary 11001।',
                'sin/cos-এ DEG মানে ডিগ্রি, RAD মানে রেডিয়ান।',
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.local_florist_outlined,
                        size: 15,
                        color:
                            (c.notebook ? c.marginColor : c.glow) ??
                            c.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tip,
                          style: TextStyle(color: c.textPrimary, height: 1.5),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Widget _card(AppColors c, String title, Widget child) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: c.notebook
          ? c.cardColor
          : Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.07),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: c.notebook
            ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35)
            : Colors.white.withValues(alpha: 0.14),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

Widget _row(AppColors c, String label, String value, {bool strong = false}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: c.textSecondary, fontSize: 13.5),
          ),
        ),
        SelectableText(
          value,
          style: TextStyle(
            color: c.textPrimary,
            fontSize: strong ? 17 : 15.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
          ),
        ),
      ],
    ),
  );
}

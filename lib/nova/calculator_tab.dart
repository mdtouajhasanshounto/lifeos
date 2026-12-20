import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/theme/app_theme.dart';

import 'calculator_engine.dart';
import 'nova_widgets.dart' show novaHistory, novaSaveHistory;

/// সহজ calculator: ঢুকলেই বড় display আর বড় বোতাম,
/// লিখতে লিখতেই উত্তর। বৈজ্ঞানিক/একক/টাকা ভাঁজে লুকানো।
class CalculatorTab extends StatefulWidget {
  /// Preview/test-এর জন্য শুরুর লেখা।
  final String initialExpr;
  const CalculatorTab({super.key, this.initialExpr = ''});

  @override
  State<CalculatorTab> createState() => _CalculatorTabState();
}

class _CalculatorTabState extends State<CalculatorTab> {
  String _expr = '';
  String _previous = '';
  bool _justEvaluated = false;
  bool _degree = true;
  bool _scientific = false;
  bool _bengali = false;

  @override
  void initState() {
    super.initState();
    _expr = widget.initialExpr;
    if (Hive.isBoxOpen('settings')) {
      _bengali = Hive.box('settings').get('calc_bengali_digits') == true;
    }
  }

  CalcResult get _live => CalculatorEngine.evaluate(_expr, degree: _degree);

  String _show(String s) => _bengali ? calcToBengaliDigits(s) : s;

  void _setBengali(bool v) {
    setState(() => _bengali = v);
    if (Hive.isBoxOpen('settings')) {
      Hive.box('settings').put('calc_bengali_digits', v);
    }
  }

  // ─── বোতামের কাজ ──────────────────────────────────────────────────────

  void _press(String key) {
    HapticFeedback.selectionClick();
    setState(() {
      switch (key) {
        case 'C':
          _expr = '';
          _previous = '';
          _justEvaluated = false;
        case '⌫':
          _backspace();
        case '=':
          _equals();
        case '±':
          _toggleSign();
        case '( )':
          _paren();
        case '.':
          _dot();
        case '+':
        case '−':
        case '×':
        case '÷':
        case '^':
          _operator(key);
        case '%':
        case '!':
        case '²':
          if (_expr.isNotEmpty) _expr += key;
          _justEvaluated = false;
        default:
          // সংখ্যা, π, e, function
          if (_justEvaluated &&
              RegExp(r'^[0-9πe]').hasMatch(key) &&
              !key.endsWith('(')) {
            _previous = '';
            _expr = key;
          } else {
            _expr += key;
          }
          _justEvaluated = false;
      }
    });
  }

  void _backspace() {
    if (_expr.isEmpty) return;
    // function-এর নাম একসঙ্গে মুছা (sin(, log( ইত্যাদি)
    final fn = RegExp(r'(sin|cos|tan|asin|acos|atan|log|ln|sqrt)\($')
        .firstMatch(_expr);
    if (fn != null) {
      _expr = _expr.substring(0, fn.start);
    } else {
      _expr = _expr.substring(0, _expr.length - 1);
    }
    _justEvaluated = false;
  }

  void _equals() {
    final r = _live;
    if (!r.ok) return;
    final resultText = calcFormat(r.value!).replaceAll(',', '');
    _previous = '${_show(_expr)} =';
    if (Hive.isBoxOpen('nova_history')) {
      novaSaveHistory(
        category: 'calc',
        expr: _expr,
        result: calcFormat(r.value!),
        steps: r.steps,
      );
    }
    _expr = resultText;
    _justEvaluated = true;
    HapticFeedback.mediumImpact();
  }

  void _toggleSign() {
    if (_expr.isEmpty) {
      _expr = '-';
      return;
    }
    // শেষ সংখ্যাটার চিহ্ন বদলানো
    final m = RegExp(r'(\d+\.?\d*)$').firstMatch(_expr);
    if (m == null) return;
    final before = _expr.substring(0, m.start);
    if (before.endsWith('-') &&
        (before.length == 1 ||
            '+-−×÷(^('.contains(before[before.length - 2]))) {
      _expr = before.substring(0, before.length - 1) + m.group(0)!;
    } else {
      _expr = '$before-${m.group(0)}';
    }
    _justEvaluated = false;
  }

  void _paren() {
    final open = '('.allMatches(_expr).length;
    final close = ')'.allMatches(_expr).length;
    final last = _expr.isEmpty ? '' : _expr[_expr.length - 1];
    if (open > close && RegExp(r'[0-9)%!²πe]').hasMatch(last)) {
      _expr += ')';
    } else {
      _expr += '(';
    }
    _justEvaluated = false;
  }

  void _dot() {
    final segment = _expr.split(RegExp(r'[+\-−×÷^()%]')).last;
    if (segment.contains('.')) return;
    _expr += segment.isEmpty ? '0.' : '.';
    _justEvaluated = false;
  }

  void _operator(String op) {
    if (_expr.isEmpty) {
      if (op == '−') _expr = '-';
      return;
    }
    final last = _expr[_expr.length - 1];
    if ('+−×÷^'.contains(last)) {
      _expr = _expr.substring(0, _expr.length - 1) + op;
    } else if (last == '(' && op != '−') {
      return;
    } else {
      _expr += op;
    }
    _justEvaluated = false;
  }

  Future<void> _copyResult() async {
    final r = _live;
    if (!r.ok) return;
    await Clipboard.setData(ClipboardData(text: calcFormat(r.value!)));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('উত্তর copy হয়েছে')));
    }
  }

  // ─── পর্দা ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final live = _live;
    final showLive =
        _expr.isNotEmpty &&
        !_justEvaluated &&
        live.ok &&
        calcFormat(live.value!).replaceAll(',', '') != _expr;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
      child: Column(
        children: [
          _display(c, live, showLive),
          const SizedBox(height: 8),
          _toolbar(c),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: _scientific
                ? Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _scientificPad(c),
                  )
                : const SizedBox.shrink(),
          ),
          const SizedBox(height: 10),
          Expanded(child: _keypad(c)),
        ],
      ),
    );
  }

  Widget _display(AppColors c, CalcResult live, bool showLive) {
    final notebook = c.notebook;
    return GestureDetector(
      // উপরে টানলেই ইতিহাস
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < -250) _openHistory();
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        decoration: BoxDecoration(
          color: notebook
              ? c.cardColor
              : Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: notebook
                ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: 0.14),
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              left: -6,
              top: -8,
              child: Transform.rotate(
                angle: -0.4,
                child: Icon(
                  Icons.local_florist_outlined,
                  size: 44,
                  color: (notebook ? (c.marginColor ?? c.glow) : c.glow)
                      .withValues(alpha: 0.14),
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  height: 20,
                  child: Text(
                    _previous,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.textSecondary, fontSize: 13),
                  ),
                ),
                SizedBox(
                  height: 52,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        _expr.isEmpty ? _show('0') : _show(_expr),
                        maxLines: 1,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 40,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 26,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: AnimatedOpacity(
                      opacity: showLive ? 1 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: Text(
                        showLive
                            ? '= ${calcFormat(live.value!, bengali: _bengali)}'
                            : '',
                        style: TextStyle(
                          color: notebook ? c.textSecondary : c.glow,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(AppColors c) {
    Widget chip(
      String label,
      IconData? icon,
      VoidCallback onTap, {
      bool active = false,
    }) {
      return Padding(
        padding: const EdgeInsets.only(right: 7),
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: active
                  ? c.primary.withValues(alpha: c.notebook ? 0.16 : 0.25)
                  : (c.notebook
                        ? c.cardColor
                        : Colors.white.withValues(alpha: 0.07)),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: active
                    ? c.primary.withValues(alpha: 0.6)
                    : c.textSecondary.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: c.textPrimary),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip('ইতিহাস', Icons.history, _openHistory),
          chip('Copy', Icons.content_copy_outlined, _copyResult),
          chip(
            _bengali ? '১২৩' : '123',
            null,
            () => _setBengali(!_bengali),
            active: _bengali,
          ),
          chip(
            'বৈজ্ঞানিক',
            _scientific ? Icons.expand_less : Icons.expand_more,
            () => setState(() => _scientific = !_scientific),
            active: _scientific,
          ),
          chip('একক বদল', Icons.straighten, () => _openUnitSheet()),
          chip('টাকার হিসাব', Icons.payments_outlined, () => _openMoneySheet()),
          chip('⌫', null, () => _press('⌫')),
        ],
      ),
    );
  }

  Widget _scientificPad(AppColors c) {
    final keys = <(String, String)>[
      ('sin', 'sin('),
      ('cos', 'cos('),
      ('tan', 'tan('),
      ('log', 'log('),
      ('ln', 'ln('),
      ('√', 'sqrt('),
      ('x²', '²'),
      ('x^y', '^'),
      ('π', 'π'),
      ('e', 'e'),
      ('x!', '!'),
      (_degree ? 'DEG' : 'RAD', ''),
    ];
    return GridView.count(
      crossAxisCount: 6,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 7,
      crossAxisSpacing: 7,
      childAspectRatio: 1.55,
      children: [
        for (final k in keys)
          _CalcButton(
            label: k.$1,
            small: true,
            kind: _BtnKind.sci,
            onTap: () {
              if (k.$1 == 'DEG' || k.$1 == 'RAD') {
                setState(() => _degree = !_degree);
              } else {
                _press(k.$2);
              }
            },
          ),
      ],
    );
  }

  Widget _keypad(AppColors c) {
    const rows = [
      ['C', '( )', '%', '÷'],
      ['7', '8', '9', '×'],
      ['4', '5', '6', '−'],
      ['1', '2', '3', '+'],
      ['±', '0', '.', '='],
    ];
    return Column(
      children: [
        for (final row in rows)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  for (final key in row)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _CalcButton(
                          label: _show(key),
                          kind: switch (key) {
                            'C' => _BtnKind.clear,
                            '=' => _BtnKind.equals,
                            '+' || '−' || '×' || '÷' => _BtnKind.operator,
                            '( )' || '%' || '±' => _BtnKind.sci,
                            _ => _BtnKind.digit,
                          },
                          onTap: () => _press(key),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // ─── Sheet গুলো ───────────────────────────────────────────────────────

  Future<void> _openHistory() async {
    final items = Hive.isBoxOpen('nova_history')
        ? novaHistory().where((e) => e['category'] == 'calc').take(50).toList()
        : <Map>[];
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final c = AppTheme.of(ctx);
        return _SheetShell(
          title: 'হিসাবের ইতিহাস',
          child: items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Text(
                    'এখনো কোনো হিসাব নেই',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.textSecondary),
                  ),
                )
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.55,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, _) =>
                        Divider(color: c.textSecondary.withValues(alpha: 0.15)),
                    itemBuilder: (_, i) {
                      final e = items[i];
                      return ListTile(
                        dense: true,
                        title: Text(
                          '${e['expr'] ?? ''}',
                          style: TextStyle(color: c.textPrimary),
                        ),
                        trailing: Text(
                          '= ${e['result'] ?? ''}',
                          style: TextStyle(
                            color: c.notebook ? c.textPrimary : c.glow,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        onTap: () => Navigator.pop(ctx, '${e['expr'] ?? ''}'),
                      );
                    },
                  ),
                ),
        );
      },
    );
    if (picked != null && picked.isNotEmpty && mounted) {
      setState(() {
        _expr = picked;
        _previous = '';
        _justEvaluated = false;
      });
    }
  }

  Future<void> _openUnitSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) =>
          const _SheetShell(title: 'একক বদল', child: _UnitConverter()),
    );
  }

  Future<void> _openMoneySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) =>
          const _SheetShell(title: 'টাকার হিসাব', child: _MoneyConverter()),
    );
  }
}

enum _BtnKind { digit, operator, equals, clear, sci }

class _CalcButton extends StatefulWidget {
  final String label;
  final _BtnKind kind;
  final bool small;
  final VoidCallback onTap;
  const _CalcButton({
    required this.label,
    required this.kind,
    required this.onTap,
    this.small = false,
  });

  @override
  State<_CalcButton> createState() => _CalcButtonState();
}

class _CalcButtonState extends State<_CalcButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final notebook = c.notebook;
    final (bg, fg, border) = switch (widget.kind) {
      _BtnKind.equals => (
        notebook ? c.textPrimary : c.glow,
        notebook ? (c.paperColor ?? Colors.white) : Colors.black,
        Colors.transparent,
      ),
      _BtnKind.clear => (
        c.expense.withValues(alpha: notebook ? 0.1 : 0.16),
        c.expense,
        c.expense.withValues(alpha: 0.45),
      ),
      _BtnKind.operator => (
        (notebook ? c.textPrimary : c.glow).withValues(
          alpha: notebook ? 0.08 : 0.18,
        ),
        notebook ? c.textPrimary : c.glow,
        (notebook ? c.textPrimary : c.glow).withValues(alpha: 0.4),
      ),
      _BtnKind.sci => (
        notebook
            ? c.surfaceColor
            : Colors.white.withValues(alpha: c.isLight ? 0.4 : 0.05),
        c.textPrimary,
        c.textSecondary.withValues(alpha: 0.3),
      ),
      _BtnKind.digit => (
        notebook
            ? c.cardColor
            : Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.08),
        c.textPrimary,
        notebook
            ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.3)
            : Colors.white.withValues(alpha: 0.12),
      ),
    };
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.93 : 1,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: border),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              color: fg,
              fontSize: widget.small ? 14.5 : 21,
              fontWeight: widget.kind == _BtnKind.digit
                  ? FontWeight.w700
                  : FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetShell extends StatelessWidget {
  final String title;
  final Widget child;
  const _SheetShell({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      padding: EdgeInsets.fromLTRB(
        16,
        14,
        16,
        16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: c.notebook ? (c.paperColor ?? c.background) : c.surfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.textSecondary.withValues(alpha: 0.25)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close, color: c.textSecondary, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

class _UnitConverter extends StatefulWidget {
  const _UnitConverter();
  @override
  State<_UnitConverter> createState() => _UnitConverterState();
}

class _UnitConverterState extends State<_UnitConverter> {
  int _cat = 0;
  int _from = 2;
  int _to = 3;
  final _input = TextEditingController(text: '1');

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final cat = calcUnitCategories[_cat];
    final value = double.tryParse(calcToEnglishDigits(_input.text).trim()) ?? 0;
    final result = calcConvertUnit(
      cat,
      cat.units[_from],
      cat.units[_to],
      value,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (var i = 0; i < calcUnitCategories.length; i++)
              ChoiceChip(
                label: Text(calcUnitCategories[i].label),
                selected: _cat == i,
                onSelected: (_) => setState(() {
                  _cat = i;
                  _from = 0;
                  _to = calcUnitCategories[i].units.length > 1 ? 1 : 0;
                }),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                style: TextStyle(color: c.textPrimary, fontSize: 18),
                decoration: const InputDecoration(
                  labelText: 'পরিমাণ',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _unitDropdown(c, cat, _from, (v) {
                setState(() => _from = v);
              }),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            IconButton(
              onPressed: () => setState(() {
                final t = _from;
                _from = _to;
                _to = t;
              }),
              icon: Icon(Icons.swap_vert, color: c.textPrimary),
              tooltip: 'অদল-বদল',
            ),
            Expanded(
              child: _unitDropdown(c, cat, _to, (v) {
                setState(() => _to = v);
              }),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: (c.notebook ? c.textPrimary : c.glow).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: (c.notebook ? c.textPrimary : c.glow).withValues(
                alpha: 0.4,
              ),
            ),
          ),
          child: Text(
            '${calcFormat(value)} ${cat.units[_from].symbol} = '
            '${calcFormat(result)} ${cat.units[_to].symbol}',
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _unitDropdown(
    AppColors c,
    CalcUnitCategory cat,
    int value,
    ValueChanged<int> onChanged,
  ) {
    return DropdownButtonFormField<int>(
      initialValue: value,
      isExpanded: true,
      dropdownColor: c.notebook ? c.paperColor : c.surfaceColor,
      style: TextStyle(color: c.textPrimary),
      decoration: const InputDecoration(isDense: true),
      items: [
        for (var i = 0; i < cat.units.length; i++)
          DropdownMenuItem(
            value: i,
            child: Text('${cat.units[i].label} (${cat.units[i].symbol})'),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

class _MoneyConverter extends StatefulWidget {
  const _MoneyConverter();
  @override
  State<_MoneyConverter> createState() => _MoneyConverterState();
}

class _MoneyConverterState extends State<_MoneyConverter> {
  final _amount = TextEditingController(text: '1000');
  final _percent = TextEditingController(text: '10');

  @override
  void dispose() {
    _amount.dispose();
    _percent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final amount =
        double.tryParse(calcToEnglishDigits(_amount.text).trim()) ?? 0;
    final percent =
        double.tryParse(calcToEnglishDigits(_percent.text).trim()) ?? 0;
    final r = calcMoney(amount, percent);
    Widget field(TextEditingController ctl, String label) {
      return Expanded(
        child: TextField(
          controller: ctl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          style: TextStyle(color: c.textPrimary, fontSize: 18),
          decoration: InputDecoration(labelText: label, isDense: true),
        ),
      );
    }

    Widget line(String label, double v, {bool strong = false}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(color: c.textSecondary, fontSize: 14),
              ),
            ),
            Text(
              '${calcFormat(v)} টাকা',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: strong ? 19 : 15,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            field(_amount, 'টাকার পরিমাণ'),
            const SizedBox(width: 12),
            field(_percent, 'শতাংশ %'),
          ],
        ),
        const SizedBox(height: 14),
        line('${calcFormat(percent)}% মানে', r.percentAmount),
        line('ছাড়ের পর দাম', r.afterDiscount, strong: true),
        line('বাড়তি যোগ হলে', r.afterIncrease),
      ],
    );
  }
}

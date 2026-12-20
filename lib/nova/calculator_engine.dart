import 'dart:math' as math;

/// সহজ calculator-এর নিজস্ব হিসাব engine।
/// বাংলা সংখ্যা, শতাংশ, বন্ধনী, বৈজ্ঞানিক function — সব এখানে।
/// NOVA-র ভারী engine (একক, সমীকরণ) আগের মতোই আলাদা থাকে।
class CalcResult {
  final double? value;
  final String? error;
  final List<String> steps;
  const CalcResult({this.value, this.error, this.steps = const []});
  bool get ok => error == null && value != null && value!.isFinite;
}

const _bnDigits = '০১২৩৪৫৬৭৮৯';

/// বাংলা সংখ্যা → ইংরেজি সংখ্যা (হিসাবের জন্য)।
String calcToEnglishDigits(String s) {
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = _bnDigits.indexOf(ch);
    b.write(i >= 0 ? '$i' : ch);
  }
  return b.toString();
}

/// ইংরেজি সংখ্যা → বাংলা সংখ্যা (দেখানোর জন্য)।
String calcToBengaliDigits(String s) {
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final code = ch.codeUnitAt(0);
    if (code >= 0x30 && code <= 0x39) {
      b.write(_bnDigits[code - 0x30]);
    } else {
      b.write(ch);
    }
  }
  return b.toString();
}

/// ফলাফল সুন্দর করে সাজানো: লাখ-ভিত্তিক কমা (১,৯৩০ / ১,২৩,৪৫৬),
/// অপ্রয়োজনীয় দশমিক বাদ, খুব বড়/ছোট হলে exponential।
String calcFormat(double v, {bool bengali = false}) {
  String s;
  if (v.isNaN) {
    s = 'অসংজ্ঞায়িত';
  } else if (v.isInfinite) {
    s = v.isNegative ? '-∞' : '∞';
  } else if (v == 0) {
    s = '0';
  } else if (v.abs() >= 1e13 || v.abs() < 1e-9) {
    s = v.toStringAsExponential(6);
    s = s.replaceFirst(RegExp(r'\.?0+e'), 'e');
  } else {
    // ভাসমান ভুল ঝাড়া: 0.1+0.2 = 0.30000000000000004 → 0.3
    final rounded = double.parse(v.toStringAsPrecision(12));
    s = rounded.toStringAsFixed(10);
    while (s.contains('.') && (s.endsWith('0') || s.endsWith('.'))) {
      s = s.substring(0, s.length - 1);
    }
    final neg = s.startsWith('-');
    final body = neg ? s.substring(1) : s;
    final parts = body.split('.');
    final intPart = parts[0];
    final grouped = _lakhGroup(intPart);
    s = '${neg ? '-' : ''}$grouped${parts.length > 1 ? '.${parts[1]}' : ''}';
  }
  return bengali ? calcToBengaliDigits(s) : s;
}

/// বাংলাদেশি ধাঁচে কমা: শেষ তিন ঘর, তারপর দুই ঘর করে।
String _lakhGroup(String digits) {
  if (digits.length <= 3) return digits;
  final tail = digits.substring(digits.length - 3);
  var head = digits.substring(0, digits.length - 3);
  final chunks = <String>[];
  while (head.length > 2) {
    chunks.insert(0, head.substring(head.length - 2));
    head = head.substring(0, head.length - 2);
  }
  if (head.isNotEmpty) chunks.insert(0, head);
  return '${chunks.join(',')},$tail';
}

class _Val {
  final double v;

  /// শতাংশ চিহ্নসহ এসেছে কিনা (200+10% = 220 করার জন্য)।
  final bool percent;
  const _Val(this.v, {this.percent = false});
}

class CalculatorEngine {
  /// [expr] হিসাব করা। অসম্পূর্ণ লেখায় (যেমন "12+") error ফেরত আসে,
  /// live preview তখন চুপ থাকে।
  static CalcResult evaluate(String expr, {bool degree = true}) {
    final steps = <String>[];
    try {
      var clean = calcToEnglishDigits(expr)
          .replaceAll('×', '*')
          .replaceAll('÷', '/')
          .replaceAll('−', '-')
          .replaceAll(',', '')
          .replaceAll(' ', '')
          .trim();
      if (clean.isEmpty) return const CalcResult(error: 'খালি');
      // খোলা বন্ধনী নিজে বন্ধ করে live preview দেওয়া
      final open = '('.allMatches(clean).length;
      final close = ')'.allMatches(clean).length;
      if (open > close) clean = clean + ')' * (open - close);
      final p = _Parser(clean, degree: degree, steps: steps);
      final r = p.parseExpr();
      if (!p.atEnd) throw const FormatException('ভুল লেখা');
      if (!r.v.isFinite) {
        return CalcResult(error: 'ফলাফল অসীম', steps: steps);
      }
      return CalcResult(value: r.v, steps: steps);
    } on FormatException catch (e) {
      return CalcResult(error: e.message, steps: steps);
    } catch (_) {
      return CalcResult(error: 'হিসাব করা যায়নি', steps: steps);
    }
  }
}

class _Parser {
  final String s;
  final bool degree;
  final List<String> steps;
  int pos = 0;
  _Parser(this.s, {required this.degree, required this.steps});

  bool get atEnd => pos >= s.length;
  String? get _peek => atEnd ? null : s[pos];

  _Val parseExpr() {
    var left = _parseTerm();
    while (_peek == '+' || _peek == '-') {
      final op = s[pos++];
      final right = _parseTerm();
      // 200 + 10% মানে 200-এর 10% যোগ
      final rv = right.percent ? left.v * right.v : right.v;
      final before = left.v;
      left = _Val(op == '+' ? left.v + rv : left.v - rv);
      steps.add(
        '${calcFormat(before)} $op ${calcFormat(rv)} = ${calcFormat(left.v)}',
      );
    }
    return left;
  }

  _Val _parseTerm() {
    var left = _parseUnary();
    while (true) {
      final ch = _peek;
      if (ch == '*' || ch == '/') {
        pos++;
        final right = _parseUnary();
        if (ch == '/' && right.v == 0) {
          throw const FormatException('শূন্য দিয়ে ভাগ করা যায় না');
        }
        final before = left.v;
        left = _Val(ch == '*' ? left.v * right.v : left.v / right.v);
        steps.add(
          '${calcFormat(before)} ${ch == '*' ? '×' : '÷'} ${calcFormat(right.v)} = ${calcFormat(left.v)}',
        );
      } else if (ch == '(' || ch == 'π' || _isLetter(ch)) {
        // অন্তর্নিহিত গুণ: 2(3+1), 2π, 3sin(30)
        final right = _parseUnary();
        left = _Val(left.v * right.v);
      } else {
        break;
      }
    }
    return left;
  }

  bool _isLetter(String? ch) => ch != null && RegExp(r'[a-zA-Z]').hasMatch(ch);

  _Val _parseUnary() {
    if (_peek == '-') {
      pos++;
      final v = _parseUnary();
      return _Val(-v.v, percent: v.percent);
    }
    if (_peek == '+') {
      pos++;
      return _parseUnary();
    }
    return _parsePower();
  }

  _Val _parsePower() {
    var base = _parsePostfix();
    if (_peek == '^') {
      pos++;
      final exp = _parseUnary();
      final r = math.pow(base.v, exp.v).toDouble();
      steps.add(
        '${calcFormat(base.v)}^${calcFormat(exp.v)} = ${calcFormat(r)}',
      );
      base = _Val(r);
    }
    return base;
  }

  _Val _parsePostfix() {
    var v = _parseAtom();
    while (true) {
      if (_peek == '%') {
        pos++;
        v = _Val(v.v / 100, percent: true);
      } else if (_peek == '!') {
        pos++;
        v = _Val(_factorial(v.v));
      } else if (_peek == '²') {
        pos++;
        v = _Val(v.v * v.v);
      } else {
        break;
      }
    }
    return v;
  }

  double _factorial(double n) {
    if (n < 0 || n != n.roundToDouble() || n > 170) {
      throw const FormatException('factorial শুধু ০–১৭০ পূর্ণ সংখ্যায়');
    }
    var r = 1.0;
    for (var i = 2; i <= n; i++) {
      r *= i;
    }
    return r;
  }

  _Val _parseAtom() {
    final ch = _peek;
    if (ch == null) throw const FormatException('অসম্পূর্ণ হিসাব');
    if (ch == '(') {
      pos++;
      final v = parseExpr();
      if (_peek != ')') throw const FormatException('বন্ধনী মেলেনি');
      pos++;
      return _Val(v.v);
    }
    if (ch == 'π') {
      pos++;
      return const _Val(math.pi);
    }
    if (ch == '√') {
      pos++;
      final v = _parseUnary();
      if (v.v < 0) throw const FormatException('ঋণাত্মক সংখ্যার বর্গমূল নেই');
      return _Val(math.sqrt(v.v));
    }
    if (RegExp(r'[0-9.]').hasMatch(ch)) {
      final start = pos;
      var dots = 0;
      while (!atEnd && RegExp(r'[0-9.]').hasMatch(s[pos])) {
        if (s[pos] == '.') dots++;
        pos++;
      }
      if (dots > 1) throw const FormatException('দশমিক বেশি হয়ে গেছে');
      final text = s.substring(start, pos);
      final value = double.tryParse(text);
      if (value == null) throw const FormatException('ভুল সংখ্যা');
      return _Val(value);
    }
    if (_isLetter(ch)) {
      final start = pos;
      while (!atEnd && _isLetter(s[pos])) {
        pos++;
      }
      final name = s.substring(start, pos).toLowerCase();
      if (name == 'e') return const _Val(math.e);
      if (name == 'pi') return const _Val(math.pi);
      if (_peek == '(') {
        pos++;
        final arg = parseExpr();
        if (_peek != ')') throw const FormatException('বন্ধনী মেলেনি');
        pos++;
        return _Val(_applyFunction(name, arg.v));
      }
      throw FormatException('অজানা: $name');
    }
    throw const FormatException('ভুল চিহ্ন');
  }

  double _applyFunction(String name, double x) {
    final rad = degree ? x * math.pi / 180 : x;
    final r = switch (name) {
      'sin' => math.sin(rad),
      'cos' => math.cos(rad),
      'tan' => math.tan(rad),
      'asin' => _fromRad(math.asin(x)),
      'acos' => _fromRad(math.acos(x)),
      'atan' => _fromRad(math.atan(x)),
      'log' =>
        x <= 0
            ? throw const FormatException('log শুধু ধনাত্মক সংখ্যায়')
            : math.log(x) / math.ln10,
      'ln' =>
        x <= 0
            ? throw const FormatException('ln শুধু ধনাত্মক সংখ্যায়')
            : math.log(x),
      'sqrt' =>
        x < 0
            ? throw const FormatException('ঋণাত্মক সংখ্যার বর্গমূল নেই')
            : math.sqrt(x),
      'abs' => x.abs(),
      _ => throw FormatException('অজানা function: $name'),
    };
    steps.add('$name(${calcFormat(x)}) = ${calcFormat(r)}');
    return r;
  }

  double _fromRad(double r) => degree ? r * 180 / math.pi : r;
}

// ─── একক বদল ──────────────────────────────────────────────────────────────

class CalcUnit {
  final String label;
  final String symbol;

  /// মূল এককে নেওয়ার গুণক (তাপমাত্রা ছাড়া)।
  final double factor;
  const CalcUnit(this.label, this.symbol, this.factor);
}

class CalcUnitCategory {
  final String label;
  final IconKind icon;
  final List<CalcUnit> units;
  const CalcUnitCategory(this.label, this.icon, this.units);
}

enum IconKind { length, weight, temperature, area, data, money }

const calcUnitCategories = <CalcUnitCategory>[
  CalcUnitCategory('দৈর্ঘ্য', IconKind.length, [
    CalcUnit('মিলিমিটার', 'mm', 0.001),
    CalcUnit('সেন্টিমিটার', 'cm', 0.01),
    CalcUnit('মিটার', 'm', 1),
    CalcUnit('কিলোমিটার', 'km', 1000),
    CalcUnit('ইঞ্চি', 'in', 0.0254),
    CalcUnit('ফুট', 'ft', 0.3048),
    CalcUnit('গজ', 'yd', 0.9144),
    CalcUnit('মাইল', 'mi', 1609.344),
  ]),
  CalcUnitCategory('ওজন', IconKind.weight, [
    CalcUnit('গ্রাম', 'g', 0.001),
    CalcUnit('কিলোগ্রাম', 'kg', 1),
    CalcUnit('টন', 't', 1000),
    CalcUnit('পাউন্ড', 'lb', 0.45359237),
    CalcUnit('আউন্স', 'oz', 0.028349523125),
    CalcUnit('ভরি', 'ভরি', 0.0116638038),
    CalcUnit('মণ', 'মণ', 37.3242),
  ]),
  CalcUnitCategory('তাপমাত্রা', IconKind.temperature, [
    CalcUnit('সেলসিয়াস', '°C', 1),
    CalcUnit('ফারেনহাইট', '°F', 1),
    CalcUnit('কেলভিন', 'K', 1),
  ]),
  CalcUnitCategory('ক্ষেত্রফল', IconKind.area, [
    CalcUnit('বর্গমিটার', 'm²', 1),
    CalcUnit('বর্গফুট', 'ft²', 0.09290304),
    CalcUnit('শতক', 'শতক', 40.4686),
    CalcUnit('কাঠা', 'কাঠা', 66.8903),
    CalcUnit('বিঘা', 'বিঘা', 1337.806),
    CalcUnit('একর', 'acre', 4046.8564224),
    CalcUnit('হেক্টর', 'ha', 10000),
    CalcUnit('বর্গকিলোমিটার', 'km²', 1000000),
  ]),
  CalcUnitCategory('ডেটা', IconKind.data, [
    CalcUnit('বাইট', 'B', 1),
    CalcUnit('কিলোবাইট', 'KB', 1024),
    CalcUnit('মেগাবাইট', 'MB', 1024 * 1024),
    CalcUnit('গিগাবাইট', 'GB', 1024 * 1024 * 1024),
    CalcUnit('টেরাবাইট', 'TB', 1024.0 * 1024 * 1024 * 1024),
  ]),
];

/// একক বদল। তাপমাত্রা আলাদা সূত্রে।
double calcConvertUnit(
  CalcUnitCategory cat,
  CalcUnit from,
  CalcUnit to,
  double value,
) {
  if (cat.icon == IconKind.temperature) {
    final celsius = switch (from.symbol) {
      '°F' => (value - 32) * 5 / 9,
      'K' => value - 273.15,
      _ => value,
    };
    return switch (to.symbol) {
      '°F' => celsius * 9 / 5 + 32,
      'K' => celsius + 273.15,
      _ => celsius,
    };
  }
  return value * from.factor / to.factor;
}

/// টাকার হিসাব: ছাড়ের পর দাম, শতাংশ পরিমাণ, বাড়তি শতাংশ।
class MoneyCalc {
  final double percentAmount;
  final double afterDiscount;
  final double afterIncrease;
  const MoneyCalc(this.percentAmount, this.afterDiscount, this.afterIncrease);
}

MoneyCalc calcMoney(double amount, double percent) {
  final p = amount * percent / 100;
  return MoneyCalc(p, amount - p, amount + p);
}

// ─── Number System (ICT) ───────────────────────────────────────────────────

class NumberSystemResult {
  final int decimal;
  final String binary;
  final String octal;
  final String hex;
  const NumberSystemResult(this.decimal, this.binary, this.octal, this.hex);
}

/// যেকোনো base (2/8/10/16) থেকে সব base-এ।
NumberSystemResult? calcNumberSystem(String input, int fromBase) {
  final clean = calcToEnglishDigits(input).trim().toUpperCase();
  if (clean.isEmpty) return null;
  final value = int.tryParse(clean, radix: fromBase);
  if (value == null) return null;
  return NumberSystemResult(
    value,
    value.toRadixString(2),
    value.toRadixString(8),
    value.toRadixString(16).toUpperCase(),
  );
}

/// Logic gate-এর ফল।
bool calcLogicGate(String gate, bool a, bool b) {
  return switch (gate) {
    'AND' => a && b,
    'OR' => a || b,
    'XOR' => a != b,
    'NAND' => !(a && b),
    'NOR' => !(a || b),
    'XNOR' => a == b,
    'NOT' => !a,
    _ => false,
  };
}

const calcLogicGates = ['AND', 'OR', 'XOR', 'NAND', 'NOR', 'XNOR', 'NOT'];

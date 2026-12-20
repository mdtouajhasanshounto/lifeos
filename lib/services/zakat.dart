import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/text_normalizer.dart';

/// 💰 যাকাত হিসাব — সম্পদ, নিসাব, ২.৫% যাকাত, দেওয়ার হিসাব।
///
/// হিসাব deen_meta box-এ 'zakat' key-তে save থাকে (sync allowlist-এ
/// যোগ করা)। সোনা/রুপার দাম ব্যবহারকারী নিজে বসান — অ্যাপ দাম বানায় না।
/// ধর্মীয় হিসাবের চূড়ান্ত যাচাই আলেমের কাছে করার note পর্দায় থাকে।

enum NisabBasis { gold, silver }

extension NisabBasisLabel on NisabBasis {
  String get label =>
      this == NisabBasis.gold ? 'সোনা (সাড়ে ৭ ভরি)' : 'রুপা (সাড়ে ৫২ ভরি)';
}

/// একবার যাকাত দেওয়ার রেকর্ড — কাকে, কত, কবে।
class ZakatPayment {
  final String id;
  final String toWhom;
  final double amount;
  final DateTime date;
  final bool inMoney; // Money-তে খরচ হিসেবে যোগ করা হয়েছে কিনা

  const ZakatPayment({
    required this.id,
    required this.toWhom,
    required this.amount,
    required this.date,
    this.inMoney = false,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'to': toWhom,
    'amount': amount,
    'date': date.toIso8601String(),
    'inMoney': inMoney,
  };

  factory ZakatPayment.fromMap(Map<dynamic, dynamic> m) => ZakatPayment(
    id: (m['id'] ?? '').toString(),
    toWhom: (m['to'] ?? '').toString(),
    amount: (m['amount'] as num?)?.toDouble() ?? 0,
    date: DateTime.tryParse((m['date'] ?? '').toString()) ?? DateTime.now(),
    inMoney: m['inMoney'] == true,
  );
}

/// ব্যবহারকারীর বসানো হিসাবের সব input।
class ZakatInput {
  double cash; // নগদ টাকা
  double bank; // ব্যাংক
  double mobileBanking; // মোবাইল ব্যাংকিং (বিকাশ/নগদ ইত্যাদি)
  double goldAmount; // সোনার পরিমাণ (unit অনুযায়ী)
  bool goldInGram; // false = ভরি, true = গ্রাম
  double goldPricePerVori; // প্রতি ভরি সোনার দাম (নিজে বসানো)
  double silverAmount;
  bool silverInGram;
  double silverPricePerVori;
  double business; // ব্যবসার মাল
  double otherAssets; // অন্য সম্পদ
  double debt; // ঋণ বাদ
  NisabBasis basis;

  /// যাকাতের বছর যেদিন পূর্ণ হয় (হিজরি তারিখের ভিত্তি)।
  /// null হলে এখনো ঠিক করা হয়নি।
  DateTime? zakatDate;

  ZakatInput({
    this.cash = 0,
    this.bank = 0,
    this.mobileBanking = 0,
    this.goldAmount = 0,
    this.goldInGram = false,
    this.goldPricePerVori = 0,
    this.silverAmount = 0,
    this.silverInGram = false,
    this.silverPricePerVori = 0,
    this.business = 0,
    this.otherAssets = 0,
    this.debt = 0,
    this.basis = NisabBasis.gold,
    this.zakatDate,
  });

  Map<String, dynamic> toMap() => {
    'cash': cash,
    'bank': bank,
    'mobileBanking': mobileBanking,
    'goldAmount': goldAmount,
    'goldInGram': goldInGram,
    'goldPricePerVori': goldPricePerVori,
    'silverAmount': silverAmount,
    'silverInGram': silverInGram,
    'silverPricePerVori': silverPricePerVori,
    'business': business,
    'otherAssets': otherAssets,
    'debt': debt,
    'basis': basis.name,
    'zakatDate': zakatDate?.toIso8601String(),
  };

  factory ZakatInput.fromMap(Map<dynamic, dynamic>? m) {
    if (m == null) return ZakatInput();
    double d(String k) => (m[k] as num?)?.toDouble() ?? 0;
    return ZakatInput(
      cash: d('cash'),
      bank: d('bank'),
      mobileBanking: d('mobileBanking'),
      goldAmount: d('goldAmount'),
      goldInGram: m['goldInGram'] == true,
      goldPricePerVori: d('goldPricePerVori'),
      silverAmount: d('silverAmount'),
      silverInGram: m['silverInGram'] == true,
      silverPricePerVori: d('silverPricePerVori'),
      business: d('business'),
      otherAssets: d('otherAssets'),
      debt: d('debt'),
      basis: m['basis'] == 'silver' ? NisabBasis.silver : NisabBasis.gold,
      zakatDate: DateTime.tryParse((m['zakatDate'] ?? '').toString()),
    );
  }
}

/// হিসাবের ফলাফল।
class ZakatResult {
  final double goldValue;
  final double silverValue;
  final double totalAssets; // ঋণ বাদ দেওয়ার আগে
  final double netWealth; // ঋণ বাদে, ০-এর নিচে নয়
  final double nisab; // ০ হলে দাম বসানো হয়নি — নিসাব জানা যায়নি
  final bool nisabKnown;
  final bool aboveNisab;
  final double zakatDue; // নিসাবের নিচে/অজানা হলে ০

  const ZakatResult({
    required this.goldValue,
    required this.silverValue,
    required this.totalAssets,
    required this.netWealth,
    required this.nisab,
    required this.nisabKnown,
    required this.aboveNisab,
    required this.zakatDue,
  });
}

class Zakat {
  Zakat._();

  static Box get _box => Hive.box('deen_meta');
  static const _key = 'zakat';

  /// ১ ভরি = ১১.৬৬৪ গ্রাম।
  static const double gramsPerVori = 11.664;

  /// নিসাব: সোনা সাড়ে ৭ ভরি, রুপা সাড়ে ৫২ ভরি।
  static const double goldNisabVori = 7.5;
  static const double silverNisabVori = 52.5;

  static double toVori(double amount, {required bool inGram}) =>
      inGram ? amount / gramsPerVori : amount;

  static ZakatResult calculate(ZakatInput input) {
    final goldValue =
        toVori(input.goldAmount, inGram: input.goldInGram) *
        input.goldPricePerVori;
    final silverValue =
        toVori(input.silverAmount, inGram: input.silverInGram) *
        input.silverPricePerVori;
    final total =
        input.cash +
        input.bank +
        input.mobileBanking +
        goldValue +
        silverValue +
        input.business +
        input.otherAssets;
    final net = total - input.debt;
    final netWealth = net < 0 ? 0.0 : net;
    final nisab = input.basis == NisabBasis.gold
        ? goldNisabVori * input.goldPricePerVori
        : silverNisabVori * input.silverPricePerVori;
    final known = nisab > 0;
    final above = known && netWealth >= nisab;
    return ZakatResult(
      goldValue: goldValue,
      silverValue: silverValue,
      totalAssets: total,
      netWealth: netWealth,
      nisab: nisab,
      nisabKnown: known,
      aboveNisab: above,
      zakatDue: above ? netWealth * 0.025 : 0,
    );
  }

  // ─── Save / load ───

  static Map<dynamic, dynamic>? _raw() {
    if (!Hive.isBoxOpen('deen_meta')) return null;
    final v = _box.get(_key);
    return v is Map ? v : null;
  }

  static ZakatInput loadInput() {
    final raw = _raw();
    final input = raw?['input'];
    return ZakatInput.fromMap(input is Map ? input : null);
  }

  static List<ZakatPayment> loadPayments() {
    final raw = _raw();
    final list = raw?['payments'];
    if (list is! List) return <ZakatPayment>[];
    return [
      for (final e in list)
        if (e is Map) ZakatPayment.fromMap(e),
    ];
  }

  static void save(ZakatInput input, List<ZakatPayment> payments) {
    _box.put(_key, {
      'input': input.toMap(),
      'payments': [for (final p in payments) p.toMap()],
      'savedAt': DateTime.now().toIso8601String(),
    });
  }

  static double totalPaid(List<ZakatPayment> payments) =>
      payments.fold(0.0, (sum, p) => sum + p.amount);

  /// বাকি যাকাত — বেশি দিয়ে ফেললে ০ (ঋণাত্মক দেখানো হয় না)।
  static double remaining(double due, List<ZakatPayment> payments) {
    final left = due - totalPaid(payments);
    return left < 0 ? 0 : left;
  }

  // ─── হিজরি বছর ঘোরার তারিখ ───

  /// [zakatDate]-এর হিজরি মাস/দিন ধরে পরের বছর পূর্ণ হওয়ার দিন।
  /// আজ সেই দিন পেরিয়ে গেলে তার পরের বছর।
  static DateTime nextDueDate(DateTime zakatDate, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final today = DateTime(at.year, at.month, at.day);
    final hijri = PrayerDayService.hijriOf(zakatDate);
    var year = PrayerDayService.hijriOf(today).year;
    var candidate = PrayerDayService.gregorianOfHijri(
      year,
      hijri.month,
      hijri.day,
    );
    if (candidate.isBefore(today)) {
      year++;
      candidate = PrayerDayService.gregorianOfHijri(
        year,
        hijri.month,
        hijri.day,
      );
    }
    return candidate;
  }

  /// হিজরি তারিখ বাংলায়: "১ রমজান ১৪৪৭ হিজরি"।
  static String hijriLabel(DateTime date) {
    final h = PrayerDayService.hijriOf(date);
    final month = PrayerDayService.hijriMonthNames[h.month - 1];
    return TextNormalizer.banglaDigits('${h.day} $month ${h.year} হিজরি');
  }

  /// টাকা বাংলায়, ভারতীয় ধাঁচে কমা: ১২,০০,০০০ ৳
  static String tk(double v) {
    final n = v.round().abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < n.length; i++) {
      final fromRight = n.length - i;
      buf.write(n[i]);
      if (fromRight > 1 &&
          (fromRight == 4 || (fromRight > 4 && fromRight.isEven))) {
        buf.write(',');
      }
    }
    final sign = v < 0 ? '−' : '';
    return '$sign${TextNormalizer.banglaDigits(buf.toString())} ৳';
  }
}

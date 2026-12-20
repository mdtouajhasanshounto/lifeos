import 'command_parser.dart';

/// ঝটপট খরচ লেখা: "বাস ভাড়া ২০০", "২০০ বাস ভাড়া", "খরচ 120 lunch",
/// "120 tk lunch" — সবই ধরে। বাংলা সংখ্যা ইংরেজিতে বদলে নেয়।
class MoneyQuickParse {
  final String title;
  final double amount;
  final String category;
  const MoneyQuickParse(this.title, this.amount, this.category);

  static String bnToEn(String s) {
    const bn = '০১২৩৪৫৬৭৮৯';
    return s.split('').map((ch) {
      final i = bn.indexOf(ch);
      return i >= 0 ? '$i' : ch;
    }).join();
  }

  static MoneyQuickParse? parse(String raw) {
    final text = bnToEn(raw).trim();
    if (text.isEmpty) return null;

    // আগে বিদ্যমান parser (খরচ 120 / 120 tk ধাঁচ)।
    final p = CommandParser.parse(text);
    if (p != null &&
        p.type == CommandType.expense &&
        p.amount != null &&
        p.amount! > 0) {
      return MoneyQuickParse(p.title, p.amount!, p.category ?? 'other');
    }

    // শেষে টাকা: "বাস ভাড়া 200" / "বাজার ৫০০ টাকা"
    final tail = RegExp(
      r'^(.+?)\s+([\d,]+(?:\.\d+)?)\s*(?:tk|taka|৳|টাকা)?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (tail != null) {
      final amount = double.tryParse(tail.group(2)!.replaceAll(',', ''));
      final title = tail.group(1)!.trim();
      if (amount != null && amount > 0 && title.isNotEmpty) {
        return MoneyQuickParse(title, amount, categorize(title));
      }
    }

    // শুরুতে টাকা: "200 বাস ভাড়া"
    final head = RegExp(
      r'^([\d,]+(?:\.\d+)?)\s*(?:tk|taka|৳|টাকা)?\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (head != null) {
      final amount = double.tryParse(head.group(1)!.replaceAll(',', ''));
      final title = head.group(2)!.trim();
      if (amount != null && amount > 0 && title.isNotEmpty) {
        return MoneyQuickParse(title, amount, categorize(title));
      }
    }
    return null;
  }

  static String categorize(String title) {
    final l = title.toLowerCase();
    bool has(String pattern) => RegExp(pattern).hasMatch(l);
    if (has(
      r'বাস|রিকশা|ট্রেন|ভাড়া|যাতায়াত|উবার|পাঠাও|bus|train|rickshaw|uber|pathao|transport',
    )) {
      return 'transport';
    }
    if (has(
      r'বাজার|চাল|ডিম|দুধ|সবজি|মাছ|মাংস|খাবার|ভাত|চা|কফি|নাস্তা|দুপুর|রাতের|lunch|dinner|breakfast|food|grocery',
    )) {
      return 'food';
    }
    if (has(
      r'ইন্টারনেট|ওয়াইফাই|রিচার্জ|মোবাইল|ব্যালেন্স|internet|wifi|recharge',
    )) {
      return 'internet';
    }
    if (has(r'বিদ্যুৎ|গ্যাস|পানি|বিল|ভাড়া বাসা|বাসা ভাড়া|bill|electric')) {
      return 'bills';
    }
    if (has(r'ওষুধ|ডাক্তার|হাসপাতাল|চিকিৎসা|medicine|doctor')) {
      return 'health';
    }
    if (has(r'বই|কোর্স|স্কুল|কলেজ|পরীক্ষা|শিক্ষা|book|course')) {
      return 'education';
    }
    if (has(r'গেম|গেমিং|game|gaming')) return 'gaming';
    if (has(r'কাপড়|জামা|শপিং|জুতা|shopping|cloth')) return 'shopping';
    if (has(r'বাড়ি|ঘর|আসবাব|home')) return 'home';
    return 'other';
  }
}

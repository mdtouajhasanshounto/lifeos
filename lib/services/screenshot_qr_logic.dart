import 'package:lifeos/services/screenshot_parser.dart';

/// Screenshot-এর ধরন — তালিকায় ভাগ করার জন্য।
enum ShotKind { receipt, chat, text, other }

extension ShotKindLabel on ShotKind {
  String get label => switch (this) {
    ShotKind.receipt => 'রসিদ',
    ShotKind.chat => 'চ্যাট',
    ShotKind.text => 'লেখা',
    ShotKind.other => 'অন্য',
  };
  String get emoji => switch (this) {
    ShotKind.receipt => '🧾',
    ShotKind.chat => '💬',
    ShotKind.text => '📝',
    ShotKind.other => '🖼️',
  };
}

class ShotInfo {
  final ShotKind kind;
  final String title;
  final double? amount;
  final String? category;
  final DateTime? date;
  const ShotInfo(
    this.kind,
    this.title, {
    this.amount,
    this.category,
    this.date,
  });
}

class ScreenshotClassify {
  ScreenshotClassify._();

  static final _receiptHints = RegExp(
    r'bkash|nagad|rocket|upay|বিকাশ|নগদ|রকেট|receipt|invoice|payment|paid|transaction|trx|রসিদ|পেমেন্ট|লেনদেন|বিল|total|মোট',
    caseSensitive: false,
  );
  static final _chatHints = RegExp(
    r'whatsapp|messenger|telegram|imo|online|typing|seen|delivered|আজ|গতকাল|\b(am|pm)\b',
    caseSensitive: false,
  );

  /// OCR লেখা থেকে ধরন, শিরোনাম, টাকা ও তারিখ।
  static ShotInfo of(String rawOcr) {
    final parsed = ScreenshotParser.parse(rawOcr);
    final text = ScreenshotParser.normalizeDigits(rawOcr.trim());
    if (parsed.amount != null || _receiptHints.hasMatch(text)) {
      return ShotInfo(
        ShotKind.receipt,
        _receiptTitle(text, parsed.title),
        amount: parsed.amount,
        category: parsed.category,
        date: parsed.date,
      );
    }
    final lines = text.split('\n').where((l) => l.trim().length >= 2).length;
    if (_chatHints.hasMatch(text) && lines >= 3) {
      return ShotInfo(ShotKind.chat, _title(text, 'চ্যাটের ছবি'));
    }
    if (text.replaceAll(RegExp(r'\s'), '').length >= 40) {
      return ShotInfo(ShotKind.text, _title(text, 'লেখা'));
    }
    return ShotInfo(ShotKind.other, _title(text, 'Screenshot'));
  }

  static String _receiptTitle(String text, String parsed) {
    final first = _title(text, '');
    if (first.isNotEmpty &&
        !RegExp(r'amount|total|মোট', caseSensitive: false).hasMatch(first)) {
      return first;
    }
    return parsed.isEmpty ? 'রসিদ' : parsed;
  }

  static String _title(String text, String fallback) {
    for (final line in text.split('\n')) {
      final t = line.trim();
      if (t.length >= 3) return t.length > 48 ? '${t.substring(0, 48)}…' : t;
    }
    return fallback;
  }

  /// পুরনো screenshot পরিষ্কারের পরামর্শ: [days]-এর বেশি পুরনো সংখ্যা।
  static int oldCount(List<DateTime> received, {int days = 30, DateTime? now}) {
    final cutoff = (now ?? DateTime.now()).subtract(Duration(days: days));
    return received.where((d) => d.isBefore(cutoff)).length;
  }
}

/// QR payload বানানো ও টাকা-পাঠানোর নম্বর চেনা।
class QrPayload {
  QrPayload._();

  static String wifi({
    required String ssid,
    String password = '',
    String security = 'WPA',
  }) {
    String esc(String s) =>
        s.replaceAllMapped(RegExp(r'([\\;,:"])'), (m) => '\\${m.group(1)}');
    final t = password.isEmpty ? 'nopass' : security;
    return 'WIFI:T:$t;S:${esc(ssid)};P:${esc(password)};;';
  }

  static String phone(String number) =>
      'TEL:${number.replaceAll(RegExp(r'[\s\-()]'), '')}';

  static String link(String url) {
    final u = url.trim();
    return (u.startsWith('http://') || u.startsWith('https://'))
        ? u
        : 'https://$u';
  }

  static String text(String value) => value.trim();

  /// বিকাশ/নগদ/রকেট নম্বর কিনা — keyword বা খালি BD মোবাইল নম্বর।
  /// ফেরত: (সেবার নাম, নম্বর) বা null।
  static (String, String)? paymentOf(String raw) {
    final v = ScreenshotParser.normalizeDigits(raw.trim());
    final lower = v.toLowerCase();
    final num = RegExp(r'(?:\+?880|0)?1[3-9]\d{8}').firstMatch(v);
    if (num == null) return null;
    var number = num.group(0)!;
    if (number.startsWith('+880')) number = '0${number.substring(4)}';
    if (number.startsWith('880')) number = '0${number.substring(3)}';
    if (lower.contains('bkash') || v.contains('বিকাশ'))
      return ('বিকাশ', number);
    if (lower.contains('nagad') || v.contains('নগদ')) return ('নগদ', number);
    if (lower.contains('rocket') || v.contains('রকেট')) return ('রকেট', number);
    if (lower.contains('upay') || v.contains('উপায়')) return ('উপায়', number);
    // শুধু নম্বরটাই QR-এ থাকলে টাকা পাঠানোর নম্বর ধরে নেওয়া হয়।
    final onlyNumber = v.replaceAll(RegExp(r'[\s\-+()]'), '');
    if (RegExp(r'^(880|0)?1[3-9]\d{8}$').hasMatch(onlyNumber)) {
      return ('মোবাইল ব্যাংকিং', number);
    }
    return null;
  }
}

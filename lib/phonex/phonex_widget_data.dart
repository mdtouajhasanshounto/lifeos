import 'package:flutter/material.dart';

/// PhoneX widget-এর হিসাব — native widget একই নিয়মে আঁকে,
/// এখানে খাঁটি হিসাব test করা যায়।
class PhonexWidgetRow {
  final String pkg;
  final String label;
  final int minutes;
  const PhonexWidgetRow(this.pkg, this.label, this.minutes);
}

class PhonexWidgetData {
  final List<PhonexWidgetRow> rows;
  final int totalMinutes;
  final int yesterdayMinutes;

  const PhonexWidgetData({
    required this.rows,
    required this.totalMinutes,
    required this.yesterdayMinutes,
  });

  /// usage হিসাব থেকে: মোট, বেশি ব্যবহারের ক্রম, systemui বাদ।
  factory PhonexWidgetData.fromUsage(
    Map<String, int> minutesByPkg,
    Map<String, String> labels, {
    required int yesterdayMinutes,
  }) {
    final entries =
        minutesByPkg.entries
            .where((e) => e.value > 0 && e.key != 'com.android.systemui')
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    return PhonexWidgetData(
      rows: [
        for (final e in entries.take(4))
          PhonexWidgetRow(e.key, labels[e.key] ?? e.key, e.value),
      ],
      totalMinutes: entries.fold(0, (sum, e) => sum + e.value),
      yesterdayMinutes: yesterdayMinutes,
    );
  }

  List<PhonexWidgetRow> visibleRows({required bool large}) =>
      rows.take(large ? 4 : 3).toList();

  String get totalText => formatMinutes(totalMinutes);

  String? get compareText {
    if (yesterdayMinutes <= 0) return null;
    final diff = totalMinutes - yesterdayMinutes;
    if (diff > 0) return 'গতকালের চেয়ে ${bn(diff)} মিনিট বেশি';
    if (diff < 0) return 'গতকালের চেয়ে ${bn(-diff)} মিনিট কম';
    return 'গতকালের সমান';
  }

  static String bn(int n) {
    const digits = '০১২৩৪৫৬৭৮৯';
    return n.toString().split('').map((ch) {
      final d = int.tryParse(ch);
      return d == null ? ch : digits[d];
    }).join();
  }

  static String formatMinutes(int minutes) => minutes >= 60
      ? '${bn(minutes ~/ 60)}ঘণ্টা ${bn(minutes % 60)}মিনিট'
      : '${bn(minutes)}মিনিট';

  static String formatShort(int minutes) => minutes >= 60
      ? '${bn(minutes ~/ 60)}ঘণ্টা ${bn(minutes % 60)}মি'
      : '${bn(minutes)}মি';
}

/// Widget-এর রং theme অনুযায়ী (native-এর সঙ্গে মিলিয়ে)।
({Color bg, Color text, Color sub, Color track}) phonexWidgetColors(
  String style, {
  Color paper = const Color(0xFFFDF6E3),
  Color ink = const Color(0xFF3D2C1E),
}) {
  return switch (style) {
    'notebook' => (
      bg: paper,
      text: ink,
      sub: ink,
      track: const Color(0x33785A28),
    ),
    'glass' => (
      bg: const Color(0xFFF2FBF7),
      text: const Color(0xFF0F2832),
      sub: const Color(0xFF5A7A72),
      track: const Color(0xFFDCEEE6),
    ),
    _ => (
      bg: const Color(0xFF0B1020),
      text: Colors.white,
      sub: const Color(0xFF9AA0B4),
      track: const Color(0xFF2A3048),
    ),
  };
}

import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/theme/app_theme.dart';

/// জুমুআর unique theme — শুধু জুমুআর জন্য।
/// বৃহস্পতিবার মাগরিব থেকে শুক্রবার মাগরিব পর্যন্ত নিজে চালু হয়,
/// অন্য দিনে বেছে নেওয়া যায় না (theme তালিকায় নেই)।
/// Settings-এ বন্ধ করার switch আর রঙ জুটি বদলানোর option আছে।
class FridayColorPair {
  final String name;
  final Color deep; // background গভীর রং
  final Color deep2; // gradient-এর দ্বিতীয় রং
  final Color card;
  final Color accent; // সোনালি/ফ্রেম
  final Color bright; // প্রধান উজ্জ্বল রং
  const FridayColorPair(
    this.name,
    this.deep,
    this.deep2,
    this.card,
    this.accent,
    this.bright,
  );
}

abstract final class FridayTheme {
  static const enabledKey = 'friday_theme_enabled';
  static const colorKey = 'friday_color_pair';
  static const keys = <String>[enabledKey, colorKey];

  static const pairs = <FridayColorPair>[
    FridayColorPair(
      'সবুজ-সোনালি',
      Color(0xFF06231A),
      Color(0xFF0B3D2C),
      Color(0xFF0E4634),
      Color(0xFFD4AF37),
      Color(0xFF3DDC97),
    ),
    FridayColorPair(
      'নীল-সোনালি',
      Color(0xFF071A33),
      Color(0xFF0E2E52),
      Color(0xFF123A66),
      Color(0xFFD4AF37),
      Color(0xFF5EC8F2),
    ),
    FridayColorPair(
      'বেগুনি-সোনালি',
      Color(0xFF1D0B33),
      Color(0xFF2E1450),
      Color(0xFF3A1C63),
      Color(0xFFE3B94E),
      Color(0xFFC39BFF),
    ),
    FridayColorPair(
      'মেরুন-সোনালি',
      Color(0xFF2B0A12),
      Color(0xFF471423),
      Color(0xFF571B2D),
      Color(0xFFE3B94E),
      Color(0xFFFF8FA3),
    ),
    FridayColorPair(
      'কালো-সোনালি',
      Color(0xFF0A0A0C),
      Color(0xFF1A1A1F),
      Color(0xFF232329),
      Color(0xFFD4AF37),
      Color(0xFFF2D98C),
    ),
  ];

  static bool enabled(Box<dynamic> box) =>
      box.get(enabledKey, defaultValue: true) != false;

  static FridayColorPair pair(Box<dynamic> box) {
    final i = (box.get(colorKey, defaultValue: 0) as num?)?.toInt() ?? 0;
    return pairs[i.clamp(0, pairs.length - 1)];
  }

  /// খাঁটি সময়-যুক্তি: [thuMaghrib, friMaghrib) জানালার ভেতরে কিনা।
  static bool inWindow(
    DateTime now, {
    required DateTime thuMaghrib,
    required DateTime friMaghrib,
  }) => !now.isBefore(thuMaghrib) && now.isBefore(friMaghrib);

  /// এই সপ্তাহের জুমুআ জানালা — now-এর কাছের বৃহস্পতি/শুক্র মাগরিব।
  /// নামাজের সময় ব্যবস্থা (অবস্থান/পদ্ধতি/custom) দিয়েই হিসাব।
  static ({DateTime start, DateTime end}) windowFor(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    // এই সপ্তাহের শুক্রবার (আজ শুক্র/শনি হলে চলতি/গত শুক্রবার)।
    var friday = today.add(Duration(days: DateTime.friday - today.weekday));
    if (today.weekday == DateTime.saturday) {
      friday = today.subtract(const Duration(days: 1));
    }
    final thursday = friday.subtract(const Duration(days: 1));
    return (
      start: PrayerDayService.timesFor(thursday).maghrib,
      end: PrayerDayService.timesFor(friday).maghrib,
    );
  }

  static bool activeAt(DateTime now, {required bool enabled}) {
    if (!enabled) return false;
    final w = windowFor(now);
    return inWindow(now, thuMaghrib: w.start, friMaghrib: w.end);
  }

  static bool activeNow(Box<dynamic> box) =>
      activeAt(DateTime.now(), enabled: enabled(box));

  /// Friday palette — base-এর priority/income/expense রং থাকে,
  /// বাকি সব জুমুআর নিজস্ব। notebook বন্ধ, friday চালু।
  static AppColors colors(AppColors base, FridayColorPair p) {
    return base.copyWith(
      primary: p.bright,
      secondary: p.accent,
      background: p.deep,
      cardColor: p.card,
      surfaceColor: Color.lerp(p.deep, p.card, 0.55),
      textPrimary: const Color(0xFFF7F1DC),
      textSecondary: const Color(0xFFC9BFA3),
      gradientTop: p.deep2,
      gradientBottom: p.deep,
      glow: p.accent,
      notebook: false,
      dot: false,
      friday: true,
      ramadan: false,
    );
  }
}

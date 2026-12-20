import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/ramadan.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/friday_theme.dart';

/// রমজানের unique theme — গভীর নীল-সোনালি, চাঁদ-তারা pattern,
/// খিলান কার্ড। রমজান মাসে নিজে চালু হয় (আগের সন্ধ্যা মাগরিব থেকে
/// শেষ রোজার ইফতার পর্যন্ত), Settings-এ বন্ধ switch ও রঙ বদলানো যায়।
///
/// সংঘর্ষের নিয়ম: রমজানের শুক্রবারে রমজান theme-ই প্রাধান্য পায়
/// (মাসজুড়ে ধারাবাহিক চেহারা), জুমুআর কার্ড/পেজ তবু পাওয়া যায়।
class RamadanTheme {
  RamadanTheme._();

  static const enabledKey = 'ramadan_theme_enabled';
  static const colorKey = 'ramadan_color_pair';
  static const keys = <String>[enabledKey, colorKey];

  static const pairs = <FridayColorPair>[
    FridayColorPair(
      'নীল-সোনালি',
      Color(0xFF06142E),
      Color(0xFF0D2A57),
      Color(0xFF12325F),
      Color(0xFFD4AF37),
      Color(0xFF7FD4FF),
    ),
    FridayColorPair(
      'সবুজ-সোনালি',
      Color(0xFF06231A),
      Color(0xFF0B3D2C),
      Color(0xFF0E4634),
      Color(0xFFD4AF37),
      Color(0xFF3DDC97),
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

  /// Theme জানালা: ১ রমজানের আগের সন্ধ্যা মাগরিব → ৩০ রমজানের
  /// ইফতার (মাগরিব)। চাঁদ-সমন্বিত তারিখ দিয়েই হিসাব।
  static ({DateTime start, DateTime end}) windowFor(DateTime now) {
    final year = Ramadan.yearFor(now);
    final start = Ramadan.startOf(year);
    final eve = start.subtract(const Duration(days: 1));
    final lastDay = start.add(const Duration(days: 29));
    return (
      start: PrayerDayService.timesFor(eve).maghrib,
      end: PrayerDayService.timesFor(lastDay).maghrib,
    );
  }

  static bool activeAt(DateTime now, {required bool enabled}) {
    if (!enabled) return false;
    final w = windowFor(now);
    return !now.isBefore(w.start) && now.isBefore(w.end);
  }

  static bool activeNow(Box<dynamic> box) =>
      activeAt(DateTime.now(), enabled: enabled(box));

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
      friday: false,
      ramadan: true,
    );
  }
}

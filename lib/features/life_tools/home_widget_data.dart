import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/features/life_tools/life_tools_store.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/tasbih_store.dart';

/// Home screen widget-এর তথ্য native দিকে পাঠায় (SharedPreferences)।
/// Widget নিজে (Kotlin AppWidgetProvider) সেখান থেকে পড়ে দেখায় আর
/// প্রতি মিনিটে countdown হালনাগাদ করে।
abstract final class HomeWidgetData {
  static const _channel = MethodChannel('lifeos/widget');

  static Future<void> push() async {
    try {
      final now = DateTime.now();
      final current = PrayerDayService.currentWindow(now);
      final next = PrayerDayService.nextWindow(now);
      var tasksLeft = 0;
      if (Hive.isBoxOpen('tasks')) {
        final today = DateTime(now.year, now.month, now.day);
        tasksLeft = Hive.box<Task>('tasks').values.where((t) {
          if (t.isCompleted) return false;
          final d = t.deadline;
          return d == null || !DateTime(d.year, d.month, d.day).isAfter(today);
        }).length;
      }
      var tasbihToday = 0;
      try {
        tasbihToday = TasbihStore.totalBetween(now, now);
      } catch (_) {}
      await _channel.invokeMethod('update', {
        'waqt': current?.name ?? next?.name ?? '',
        'waqtEndsAt': (current?.end ?? next?.start)?.millisecondsSinceEpoch,
        'nextWaqt': next?.name ?? '',
        'nextWaqtAt': next?.start.millisecondsSinceEpoch,
        'tasksLeft': tasksLeft,
        'tasbihToday': tasbihToday,
        'updatedAt': now.millisecondsSinceEpoch,
      });
    } catch (_) {
      // Widget না থাকলে/চ্যানেল না মিললে চুপচাপ বাদ।
    }
  }

  static String summaryLine() {
    final now = DateTime.now();
    final current = PrayerDayService.currentWindow(now);
    if (current == null) return 'নামাজের সময় widget-এ দেখা যাবে';
    final left = current.end.difference(now);
    return '${current.name} শেষ হতে ${LifeTools.bnNum(left.inHours)} ঘণ্টা '
        '${LifeTools.bnNum(left.inMinutes % 60)} মিনিট বাকি';
  }
}

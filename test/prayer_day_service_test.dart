import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/services/pray_times.dart';
import 'package:lifeos/services/prayer_day_service.dart';

import 'features/task_manager/task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();
  setUp(() async {
    await harness.setUp();
    if (!Hive.isBoxOpen('deen_settings')) {
      await Hive.openBox('deen_settings');
    }
  });
  tearDown(harness.tearDown);

  test('waqt windows are ordered and current/next agree', () {
    final date = DateTime(2026, 12, 17);
    final windows = PrayerDayService.windowsFor(date);
    expect(windows, hasLength(5));
    // Fajr ends at sunrise and dhuhr starts later (duha/forbidden gap);
    // from dhuhr onward each waqt starts where the previous ended.
    for (var i = 1; i < windows.length; i++) {
      expect(windows[i].start.isBefore(windows[i - 1].end), isFalse);
    }
    for (var i = 2; i < windows.length; i++) {
      expect(windows[i].start, windows[i - 1].end);
    }
    final noon = windows[1].start.add(const Duration(minutes: 5));
    expect(PrayerDayService.currentWindow(noon)?.kind, PrayerKind.dhuhr);
    expect(PrayerDayService.nextWindow(noon)?.kind, PrayerKind.asr);
  });

  test('forbidden windows bracket sunrise, zawal and sunset', () {
    final date = DateTime(2026, 12, 17);
    final times = PrayerDayService.timesFor(date);
    final forbidden = PrayerDayService.forbiddenFor(date);
    expect(forbidden, hasLength(3));
    expect(forbidden[0].start, times.sunrise);
    expect(forbidden[1].end, times.dhuhr);
    expect(forbidden[2].end, times.maghrib);
  });

  test('hijri conversion round-trips and ramadan schedule is sane', () {
    final date = DateTime(2026, 12, 17);
    final hijri = PrayerDayService.hijriOf(date);
    final back = PrayerDayService.gregorianOfHijri(
      hijri.year,
      hijri.month,
      hijri.day,
    );
    expect(back, date);

    final ramadan = PrayerDayService.ramadanSchedule(now: date);
    expect(ramadan, hasLength(30));
    expect(ramadan.first.day, 1);
    expect(ramadan.last.date.difference(ramadan.first.date).inDays, 29);
    for (final day in ramadan) {
      expect(day.sehriEnd.isBefore(day.iftar), isTrue);
    }
  });
}

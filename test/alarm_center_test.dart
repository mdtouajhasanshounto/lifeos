import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/screens/deen/alarm_center_screen.dart';
import 'package:lifeos/services/alarm_center.dart';
import 'package:lifeos/theme/app_theme.dart';

void main() {
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('alarm_test');
    Hive.init(dir.path);
    await Hive.openBox('deen_settings');
    await Hive.openBox('settings');
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() async {
    await Hive.box('deen_settings').clear();
  });

  test('custom alarm next occurrence respects days', () {
    // 2026-12-20 রবিবার (weekday 7)।
    final sunday = DateTime(2026, 12, 20, 10);
    const daily = CustomAlarm(id: 'a', label: 'x', hour: 5, minute: 30);
    expect(daily.nextFrom(sunday), DateTime(2026, 12, 21, 5, 30));
    const friday = CustomAlarm(
      id: 'b',
      label: 'y',
      hour: 5,
      minute: 30,
      days: [5],
    );
    expect(friday.nextFrom(sunday)!.weekday, 5);
    const off = CustomAlarm(
      id: 'c',
      label: 'z',
      hour: 5,
      minute: 30,
      on: false,
    );
    expect(off.nextFrom(sunday), isNull);
  });

  test('waqt-before defaults: fajr on, others off', () async {
    expect(AlarmCenter.waqtBefore('fajr').on, isTrue);
    expect(AlarmCenter.waqtBefore('asr').on, isFalse);
    await AlarmCenter.setWaqtBefore('asr', on: true, minutes: 15);
    expect(AlarmCenter.waqtBefore('asr').on, isTrue);
    expect(AlarmCenter.waqtBefore('asr').minutes, 15);
  });

  test('mission prefs and custom alarms persist', () async {
    await AlarmCenter.setMissionPrefs(
      mission: 'math',
      snoozeMinutes: 10,
      escalate: false,
    );
    expect(AlarmCenter.mission, 'math');
    expect(AlarmCenter.snoozeMinutes, 10);
    expect(AlarmCenter.escalate, isFalse);
    await AlarmCenter.saveCustomAlarms(const [
      CustomAlarm(id: 'a1', label: 'ফজর', hour: 4, minute: 45, days: [1, 5]),
    ]);
    final loaded = AlarmCenter.customAlarms.single;
    expect(loaded.label, 'ফজর');
    expect(loaded.days, [1, 5]);
  });

  test('sleep minutes across midnight and weekly log', () async {
    expect(
      AlarmCenter.sleepMinutesBetween(
        bedHour: 23,
        bedMinute: 30,
        wakeHour: 5,
        wakeMinute: 0,
      ),
      330,
    );
    final today = DateTime(2026, 12, 20);
    await AlarmCenter.logSleep(today, minutes: 405);
    await AlarmCenter.logSleep(
      today.subtract(const Duration(days: 1)),
      minutes: 360,
      source: 'estimate',
    );
    expect(AlarmCenter.sleepOn(today)!.minutes, 405);
    expect(
      AlarmCenter.sleepOn(today.subtract(const Duration(days: 1)))!.source,
      'estimate',
    );
    final week = AlarmCenter.lastWeek(today);
    expect(week.length, 7);
    expect(week.last.entry!.minutes, 405);
    expect(week.first.entry, isNull);
  });

  test('next alarm finds fajr-before or custom', () async {
    await AlarmCenter.saveCustomAlarms(const [
      CustomAlarm(id: 'a1', label: 'নিজের', hour: 23, minute: 59),
    ]);
    final next = AlarmCenter.nextAlarm(DateTime(2026, 12, 20, 12));
    expect(next, isNotNull);
    expect(next!.when.isAfter(DateTime(2026, 12, 20, 12)), isTrue);
  });

  testWidgets('alarm screen renders both tabs at 320dp', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: const [
            AppColors(
              primary: DotPalette.accent,
              secondary: DotPalette.textSecondary,
              background: DotPalette.background,
              cardColor: DotPalette.card,
              surfaceColor: DotPalette.surface,
              textPrimary: DotPalette.textPrimary,
              textSecondary: DotPalette.textSecondary,
              dot: true,
            ),
          ],
        ),
        home: const AlarmCenterScreen(),
      ),
    );
    await tester.pump();
    expect(find.text('পরের অ্যালার্ম'), findsOneWidget);
    expect(find.text('ওয়াক্তের আগে মনে করানো'), findsOneWidget);
    await tester.tap(find.text('ঘুমের হিসাব'));
    await tester.pump();
    expect(find.text('গত রাতের ঘুম'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

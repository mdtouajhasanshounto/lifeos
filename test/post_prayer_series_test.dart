import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/tasbih_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/post_prayer_series.dart';
import 'package:lifeos/theme/app_theme.dart';

void main() {
  group('series ক্রম', () {
    test('সুবহানাল্লাহ ৩৩, আলহামদুলিল্লাহ ৩৩, আল্লাহু আকবার ৩৪, আস্তাগফিরুল্লাহ ৩৩', () {
      expect(postPrayerSeriesSteps.map((s) => s.name).toList(), [
        'সুবহানাল্লাহ',
        'আলহামদুলিল্লাহ',
        'আল্লাহু আকবার',
        'আস্তাগফিরুল্লাহ',
      ]);
      expect(postPrayerSeriesSteps.map((s) => s.target).toList(), [
        33,
        33,
        34,
        33,
      ]);
      for (final s in postPrayerSeriesSteps) {
        expect(s.arabic, isNotEmpty);
      }
    });

    test('resume: মাঝপথের ধাপ ও গণনা ফিরে আসে', () {
      final r = normalizeSeriesResume(step: 2, counts: [33, 33, 20]);
      expect(r.step, 2);
      expect(r.counts, [33, 33, 20, 0]);
      expect(r.currentCount, 20);
      expect(r.alreadyComplete, isFalse);
    });

    test('resume: পূর্ণ ধাপে আটকে থাকলে পরের ধাপে এগোয়', () {
      final r = normalizeSeriesResume(step: 0, counts: [33, 5]);
      expect(r.step, 1);
      expect(r.currentCount, 5);
    });

    test('resume: done হলে নতুন করে শুরু', () {
      final r = normalizeSeriesResume(
        step: 3,
        counts: [33, 33, 34, 33],
        done: true,
      );
      expect(r.step, 0);
      expect(r.counts, [0, 0, 0, 0]);
      expect(r.alreadyComplete, isTrue);
    });

    test('resume: নষ্ট/বাড়তি মান clamp হয়', () {
      final r = normalizeSeriesResume(step: 99, counts: [999, -5, 34, 10]);
      expect(r.step, 3);
      expect(r.counts, [33, 0, 34, 10]);
    });
  });

  group('TasbihScreen series (widget)', () {
    late Directory dir;

    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp('series_test');
      Hive.init(dir.path);
      await Hive.openBox('tasbih_session');
      await Hive.openBox('amal_log');
      await Hive.openBox('deen_settings');
      await Hive.openBox('settings');
    });

    tearDownAll(() async {
      // Widget test-এর fake-async zone থেকে করা Hive put-এর জন্য
      // Hive.close() আটকে যেতে পারে — timeout দিয়ে এগিয়ে যাও।
      try {
        await Hive.close().timeout(const Duration(seconds: 5));
      } catch (_) {}
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    Widget app(String waqt, String waqtName) => MaterialApp(
      theme: AppTheme.build(AppColors.obsidian),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      TasbihScreen(seriesWaqt: waqt, seriesWaqtName: waqtName),
                ),
              ),
              child: const Text('খুলুন'),
            ),
          ),
        ),
      ),
    );

    Future<void> openSeries(
      WidgetTester tester, {
      String waqt = 'fajr',
      String waqtName = 'ফজর',
    }) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(app(waqt, waqtName));
      await tester.tap(find.text('খুলুন'));
      await tester.pumpAndSettle();
    }

    Future<void> tapCount(WidgetTester tester, int n) async {
      final add = find.byIcon(Icons.add_rounded);
      for (var i = 0; i < n; i++) {
        await tester.tap(add);
        await tester.pump();
      }
    }

    testWidgets('ধাপ শেষ হলে auto পরের ধাপ, অগ্রগতি persist হয়', (
      tester,
    ) async {
      await openSeries(tester);
      expect(find.text('সুবহানাল্লাহ · ফজর'), findsOneWidget);

      await tapCount(tester, 33);
      await tester.pump();
      // Auto পরের ধাপে গেছে।
      expect(find.text('আলহামদুলিল্লাহ · ফজর'), findsOneWidget);

      final save = DeenStore.postPrayerSave(
        DeenStore.dayKey(DateTime.now()),
        'fajr',
      );
      expect(save, isNotNull);
      expect(save!.step, 1);
      expect(save.counts, [33, 0, 0, 0]);
      expect(save.done, isFalse);
      // SnackBar timer শেষ করো।
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('resume: সংরক্ষিত ধাপ/গণনা থেকে শুরু', (tester) async {
      DeenStore.savePostPrayer(
        DeenStore.dayKey(DateTime.now()),
        'dhuhr',
        step: 2,
        counts: [33, 33, 30, 0],
        done: false,
      );
      await openSeries(tester, waqt: 'dhuhr', waqtName: 'যোহর');
      expect(find.text('আল্লাহু আকবার · যোহর'), findsOneWidget);
      expect(find.text('গণনা: ৩০ / ৩৪'), findsOneWidget);

      // ৩৪ পূর্ণ হলে আস্তাগফিরুল্লাহ।
      await tapCount(tester, 4);
      await tester.pump();
      expect(find.text('আস্তাগফিরুল্লাহ · যোহর'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('সব শেষ হলে সম্পন্ন বার্তা + auto back, done=true', (
      tester,
    ) async {
      DeenStore.savePostPrayer(
        DeenStore.dayKey(DateTime.now()),
        'maghrib',
        step: 3,
        counts: [33, 33, 34, 32],
        done: false,
      );
      await openSeries(tester, waqt: 'maghrib', waqtName: 'মাগরিব');
      await tapCount(tester, 1);
      await tester.pump();
      expect(find.textContaining('তাসবিহ সম্পন্ন'), findsWidgets);

      final save = DeenStore.postPrayerSave(
        DeenStore.dayKey(DateTime.now()),
        'maghrib',
      );
      expect(save!.done, isTrue);
      expect(save.counts, [33, 33, 34, 33]);

      // সামান্য delay-র পর নিজে থেকে আগের পর্দায় ফিরে যায়।
      await tester.pump(const Duration(milliseconds: 1700));
      await tester.pumpAndSettle();
      expect(find.byType(TasbihScreen), findsNothing);
      expect(find.text('খুলুন'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });
  });
}

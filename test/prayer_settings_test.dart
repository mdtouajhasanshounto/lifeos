import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/salah_settings_page.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/theme/app_theme.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Widget _app(AppColors colors) {
  final theme = AppTheme.build(colors).copyWith(
    textTheme: AppTheme.build(colors).textTheme.apply(
      fontFamily: 'HindSiliguri',
    ),
  );
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    builder: (context, child) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'HindSiliguri'),
      child: child!,
    ),
    home: const Scaffold(body: SalahSettingsPage()),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Reschedule-এর platform call test-এ আটকে না থাকে।
    for (final name in [
      'lifeos/alarm',
      'dexterous.com/flutter/local_notifications',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async {
            if (call.method == 'canScheduleExactNotifications') return true;
            return null;
          });
    }
    final dir = await Directory.systemTemp.createTemp('prayer_settings');
    Hive.init(dir.path);
    for (final box in [
      'settings',
      'deen_settings',
      'salah_log',
      'amal_log',
      'tasbih_session',
      'deen_meta',
    ]) {
      await Hive.openBox(box);
    }
    DeenStore.savePlaceName('মাগুরা');
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  Future<void> reset(WidgetTester tester) async {
    Hive.box('deen_settings').clear();
    Hive.box('settings').put('design_pack', 'glass');
    DeenStore.savePlaceName('মাগুরা');
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('toggle বদলালেই সঙ্গে সঙ্গে save হয়', (tester) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await reset(tester);

    await tester.pumpWidget(_app(AppColors.minimalWhite));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);

    // সব ভাগ আছে কিনা।
    for (final title in [
      'গণনা পদ্ধতি',
      'অবস্থান',
      'অ্যালার্ম ও নোটিফিকেশন',
    ]) {
      expect(find.text(title), findsOneWidget);
    }

    final before = DeenStore.alarmForbidden;
    await tester.ensureVisible(
      find.byKey(const Key('settings-alarm-forbidden')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('settings-alarm-forbidden')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));
    expect(DeenStore.alarmForbidden, isNot(before));

    // অটো সাইলেন্ট ও আরও ভাগ scroll করে পাওয়া যায়।
    await tester.scrollUntilVisible(find.text('অটো সাইলেন্ট'), 200);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('অটো সাইলেন্ট'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('আরও'), 200);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('আরও'), findsOneWidget);
    expect(find.byKey(const Key('settings-custom-fajr')), findsOneWidget);
    expect(
      find.byKey(const Key('settings-perm-notification')),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('পদ্ধতি বদলালে নামাজের সময় বদলায়', (tester) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await reset(tester);

    final before = PrayerDayService.timesFor(DateTime.now()).fajr;
    await tester.pumpWidget(_app(AppColors.minimalWhite));
    await tester.pump(const Duration(milliseconds: 600));

    await tester.tap(find.byKey(const Key('settings-method')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('মিশরীয়'), findsOneWidget);
    await tester.ensureVisible(find.text('মিশরীয়'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('মিশরীয়'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 100));

    expect(DeenStore.methodKey, 'egyptian');
    final after = PrayerDayService.timesFor(DateTime.now()).fajr;
    expect(after, isNot(before));

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

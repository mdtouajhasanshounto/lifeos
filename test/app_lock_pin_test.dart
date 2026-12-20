/// App lock PIN: ৬ অঙ্ক পুরো হলেই মেলানো, পুরোনো ৪ অঙ্কের PIN-ও চলে।
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/features/life_tools/app_lock_gate.dart';
import 'package:lifeos/features/life_tools/life_tools_store.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

Widget _app() {
  final colors = const DesignSettings(pack: DesignPack.dot).effectiveColors(
    AppColors.obsidian,
  );
  return MaterialApp(
    theme: AppTheme.build(colors),
    home: const AppLockGate(child: Scaffold(body: Text('ভেতরে'))),
  );
}

/// Keypad-এর InkWell ক্রম: 1 2 3 / 4 5 6 / 7 8 9 / bio 0 del
Future<void> _enter(WidgetTester tester, String digits) async {
  const order = ['1', '2', '3', '4', '5', '6', '7', '8', '9', 'bio', '0', 'del'];
  for (final d in digits.split('')) {
    await tester.tap(find.byType(InkWell).at(order.indexOf(d)));
    await tester.pump(const Duration(milliseconds: 60));
  }
  // Hive লেখা আসল async — fake zone-এর বাইরে শেষ হতে দাও।
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 120)),
  );
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _legacyPin(String pin) async {
  await AppLockConfig.setPin(pin, biometric: false);
  final cfg = LifeTools.mapOf('app_lock')..remove('pinLength');
  await LifeTools.saveMap('app_lock', cfg);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('app_lock_pin');
    Hive.init(dir.path);
    await Hive.openBox('settings');
    await Hive.openBox(LifeTools.boxName);
  });

  testWidgets('৬ অঙ্ক পুরো না হলে মেলায় না, পুরোনো ৪ অঙ্কও চলে', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // ৬ অঙ্কের PIN: ৪ অঙ্কে ভুল দেখাবে না, ব্যর্থও গুনবে না।
    await tester.runAsync(() => AppLockConfig.setPin('123456', biometric: false));
    expect(AppLockConfig.pinLength, 6);
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('LifeOS তালাবদ্ধ'), findsOneWidget);
    await _enter(tester, '1234');
    expect(find.text('LifeOS তালাবদ্ধ'), findsOneWidget);
    expect(find.textContaining('মেলেনি'), findsNothing);
    expect(AppLockConfig.failed, 0);
    await _enter(tester, '56');
    expect(find.text('ভেতরে'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    // পুরোনো ৪ অঙ্কের PIN (দৈর্ঘ্য লেখা নেই): ৪ অঙ্কেই খোলে,
    // দৈর্ঘ্য লিখে migration হয়।
    await tester.runAsync(() => _legacyPin('4321'));
    expect(AppLockConfig.pinLength, isNull);
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 300));
    await _enter(tester, '4321');
    expect(find.text('ভেতরে'), findsOneWidget);
    expect(AppLockConfig.pinLength, 4);
    await tester.pumpWidget(const SizedBox());

    // পুরোনো ৬ অঙ্কের PIN: মাঝপথে ভুল নয়, পুরো দিলে খোলে।
    await tester.runAsync(() => _legacyPin('654321'));
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 300));
    await _enter(tester, '6543');
    expect(find.textContaining('মেলেনি'), findsNothing);
    expect(AppLockConfig.failed, 0);
    await _enter(tester, '21');
    expect(find.text('ভেতরে'), findsOneWidget);
    expect(AppLockConfig.pinLength, 6);
    await tester.pumpWidget(const SizedBox());

    // ভুল ৬ অঙ্ক: পুরো দেওয়ার পর ভুল + ব্যর্থ গোনা।
    await tester.runAsync(() => AppLockConfig.setPin('111111', biometric: false));
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 300));
    await _enter(tester, '22222');
    expect(find.textContaining('মেলেনি'), findsNothing);
    await _enter(tester, '2');
    expect(find.textContaining('মেলেনি'), findsOneWidget);
    expect(AppLockConfig.failed, 1);
    expect(tester.takeException(), isNull);
  });
}

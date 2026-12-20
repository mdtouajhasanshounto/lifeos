import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/phonex/app_lock_screen.dart';
import 'package:lifeos/phonex/phonex_screen.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.build(AppColors.minimalWhite),
  home: child,
);

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('lifeos_perf_test');
    Hive.init(dir.path);
    await Hive.openBox('settings');
    // Native উত্তর ধীর হলেও পেজ আগে খুলবে — এখানে সঙ্গে সঙ্গে উত্তর।
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('lifeos/device'), (
          call,
        ) async {
          switch (call.method) {
            case 'installedApps':
              return [
                {'pkg': 'com.example.a', 'label': 'Alpha', 'iconPng': null},
                {'pkg': 'com.example.b', 'label': 'Beta', 'iconPng': null},
              ];
            case 'lockedApps':
              return <String>[];
            case 'failedAttempts':
              return 0;
            case 'batteryNow':
            case 'storageInfo':
            case 'phonexSettings':
              return <String, dynamic>{};
            case 'usageStats':
            case 'appLimits':
            case 'focusRules':
            case 'events':
            case 'permissionRisks':
            case 'largeDownloads':
            case 'dataUsage':
            case 'intruderPhotos':
              return <dynamic>[];
            default:
              return true;
          }
        });
  });

  testWidgets('কার্ডে অনন্ত animation নেই — settle হয়ে যায়', (tester) async {
    await tester.pumpWidget(
      _app(
        const Scaffold(
          body: SlimGlassCard(
            icon: Icons.star_rounded,
            title: 'পরীক্ষা',
            subtitle: 'স্থির নকশা',
            accent: Colors.teal,
          ),
        ),
      ),
    );
    // আগে দোলা animation-এর জন্য pumpAndSettle কখনো শেষ হতো না।
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.text('পরীক্ষা'), findsOneWidget);
  });

  testWidgets('App Lock পেজ সঙ্গে সঙ্গে খোলে, তালিকা পরে আসে', (tester) async {
    await tester.pumpWidget(_app(const AppLockScreen()));
    await tester.pump();
    expect(find.text('App Lock'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
  });

  testWidgets('PhoneX পেজ সঙ্গে সঙ্গে খোলে', (tester) async {
    await tester.pumpWidget(_app(const PhonexScreen()));
    await tester.pump();
    expect(find.text('PhoneX'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('আজ'), findsWidgets);
  });
}

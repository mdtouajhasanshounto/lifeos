import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/phonex/app_lock_screen.dart';
import 'package:lifeos/phonex/phonex_engine.dart';
import 'package:lifeos/phonex/phonex_screen.dart';
import 'package:lifeos/theme/app_theme.dart';

const _png1x1 =
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAEklEQVR4nGMQWdDzHx9mGBkKAM6vj8FAj1OxAAAAAElFTkSuQmCC';

Map<String, dynamic> _app(String pkg, String label) => {
  'pkg': pkg,
  'label': label,
  'iconPng': _png1x1,
};

void _mockDeviceChannel() {
  const channel = MethodChannel('lifeos/device');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
        final now = DateTime.now().millisecondsSinceEpoch;
        switch (call.method) {
          case 'usageAccessGranted':
          case 'notifListenerEnabled':
          case 'accessibilityEnabled':
          case 'serviceRunning':
            return true;
          case 'batteryNow':
            return {
              'percent': 72,
              'charging': false,
              'tempC': 31.5,
              'technology': 'Li-ion',
            };
          case 'storageInfo':
            return {
              'totalBytes': 128 * 1024 * 1024 * 1024,
              'freeBytes': 41 * 1024 * 1024 * 1024,
              'usedBytes': 87 * 1024 * 1024 * 1024,
            };
          case 'phonexSettings':
            return {'prayer_focus_pkgs': 'com.facebook.katana'};
          case 'usageStats':
            return [
              {
                'pkg': 'com.facebook.katana',
                'totalTime': 6000000,
                'lastTime': now,
              },
              {
                'pkg': 'com.google.android.youtube',
                'totalTime': 3300000,
                'lastTime': now,
              },
              {
                'pkg': 'com.bKash.customerapp',
                'totalTime': 900000,
                'lastTime': now,
              },
            ];
          case 'installedApps':
            return [
              _app('com.facebook.katana', 'Facebook'),
              _app('com.google.android.youtube', 'YouTube'),
              _app('com.bKash.customerapp', 'bKash'),
              _app('com.whatsapp', 'WhatsApp'),
            ];
          case 'appLimits':
            return [
              {'pkg': 'com.facebook.katana', 'minutes': 120, 'action': 'lock'},
            ];
          case 'focusRules':
            return [
              {
                'id': 1,
                'pkg': 'com.facebook.katana',
                'startMin': 21 * 60,
                'endMin': 22 * 60,
                'daysMask': 127,
                'enabled': true,
                'label': null,
              },
            ];
          case 'events':
            return [
              {
                'id': 1,
                'ts': now - 3600000,
                'type': 'unlock',
                'pkg': null,
                'extra': null,
              },
              {
                'id': 2,
                'ts': now - 1800000,
                'type': 'unlock',
                'pkg': null,
                'extra': null,
              },
              {
                'id': 3,
                'ts': now - 900000,
                'type': 'notif',
                'pkg': 'com.whatsapp',
                'extra': 'পরিবার — বাসায় এসো',
              },
            ];
          case 'permissionRisks':
            return [
              {
                'pkg': 'com.facebook.katana',
                'label': 'Facebook',
                'iconPng': _png1x1,
                'permissions': ['ক্যামেরা', 'মাইক্রোফোন', 'সঠিক অবস্থান'],
              },
            ];
          case 'largeDownloads':
            return [
              {
                'name': 'video-backup.zip',
                'sizeBytes': 840 * 1024 * 1024,
                'modifiedMs': now,
              },
            ];
          case 'dataUsage':
            return [
              {
                'pkg': 'com.google.android.youtube',
                'label': 'YouTube',
                'iconPng': _png1x1,
                'rxBytes': 320 * 1024 * 1024,
                'txBytes': 12 * 1024 * 1024,
              },
            ];
          case 'intruderPhotos':
            return [];
          case 'lockedApps':
            return ['com.bKash.customerapp', 'com.whatsapp'];
          case 'failedAttempts':
            return 0;
          default:
            return true;
        }
      });
}

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) return;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('phonex_preview');
    Hive.init(dir.path);
    await Hive.openBox('settings');
    _mockDeviceChannel();
    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    if (File('assets/fonts/HindSiliguri-Regular.ttf').existsSync()) {
      await _loadFont('HindSiliguri', [
        'assets/fonts/HindSiliguri-Regular.ttf',
        'assets/fonts/HindSiliguri-Bold.ttf',
      ]);
    }
    if (File('/tmp/preview_fonts/NotoColorEmoji.ttf').existsSync()) {
      await _loadFont('NotoColorEmoji', [
        '/tmp/preview_fonts/NotoColorEmoji.ttf',
      ]);
    }
  });

  test('সীমা হিসাব: শেষ, কাছাকাছি, বাকি', () {
    const usage = AppUsage(pkg: 'a', totalTimeSec: 5400, lastTimeMs: 0);
    final state = limitStateFor(
      usage,
      const AppLimit(pkg: 'a', minutes: 120, action: 'lock'),
    );
    expect(state.fraction, 0.75);
    expect(state.exceeded, isFalse);
    expect(state.remainingSec, 1800);
    final over = limitStateFor(
      const AppUsage(pkg: 'a', totalTimeSec: 7300, lastTimeMs: 0),
      const AppLimit(pkg: 'a', minutes: 120),
    );
    expect(over.exceeded, isTrue);
    expect(limitStateFor(null, null).fraction, 0);
  });

  test('Focus নিয়ম: সাধারণ ও রাত পেরোনো সময়', () {
    const day = FocusRule(id: 1, pkg: 'a', startMin: 21 * 60, endMin: 22 * 60);
    expect(day.activeAt(DateTime(2026, 12, 18, 21, 30)), isTrue);
    expect(day.activeAt(DateTime(2026, 12, 18, 20, 30)), isFalse);
    const night = FocusRule(id: 2, pkg: 'a', startMin: 23 * 60, endMin: 60);
    expect(night.activeAt(DateTime(2026, 12, 18, 23, 30)), isTrue);
    expect(night.activeAt(DateTime(2026, 12, 18, 0, 30)), isTrue);
    expect(night.activeAt(DateTime(2026, 12, 18, 12)), isFalse);
    const off = FocusRule(
      id: 3,
      pkg: 'a',
      startMin: 0,
      endMin: 0,
      enabled: false,
    );
    expect(off.activeAt(DateTime(2026, 12, 18, 12)), isFalse);
  });

  test('lock logic: unlock window, focus, limit, pin ক্রম', () {
    expect(
      lockDecision(
        hasPinLock: true,
        focusActive: true,
        limitExceeded: true,
        unlockUntilMs: 2000,
        nowMs: 1000,
      ),
      LockDecision.none,
    );
    expect(
      lockDecision(
        hasPinLock: true,
        focusActive: true,
        limitExceeded: true,
        unlockUntilMs: 0,
        nowMs: 1000,
      ),
      LockDecision.focus,
    );
    expect(
      lockDecision(
        hasPinLock: true,
        focusActive: false,
        limitExceeded: true,
        unlockUntilMs: 0,
        nowMs: 1000,
      ),
      LockDecision.limit,
    );
    expect(
      lockDecision(
        hasPinLock: true,
        focusActive: false,
        limitExceeded: false,
        unlockUntilMs: 0,
        nowMs: 1000,
      ),
      LockDecision.pin,
    );
    expect(
      lockDecision(
        hasPinLock: false,
        focusActive: false,
        limitExceeded: false,
        unlockUntilMs: 0,
        nowMs: 1000,
      ),
      LockDecision.none,
    );
  });

  test('সাপ্তাহিক রিপোর্ট হিসাব', () {
    final nightStart = DateTime(2026, 12, 17, 23).millisecondsSinceEpoch;
    final report = weeklyReport(
      thisWeek: const [
        AppUsage(pkg: 'fb', totalTimeSec: 10000, lastTimeMs: 0),
        AppUsage(pkg: 'yt', totalTimeSec: 5000, lastTimeMs: 0),
      ],
      lastWeek: const [
        AppUsage(pkg: 'fb', totalTimeSec: 7000, lastTimeMs: 0),
        AppUsage(pkg: 'yt', totalTimeSec: 6000, lastTimeMs: 0),
      ],
      events: [
        PxEvent(id: 1, ts: nightStart, type: 'screen_on'),
        PxEvent(id: 2, ts: nightStart + 3600000, type: 'screen_off'),
        PxEvent(id: 3, ts: nightStart, type: 'unlock'),
        PxEvent(id: 4, ts: nightStart + 1000, type: 'unlock'),
      ],
    );
    expect(report.thisWeekSec, 15000);
    expect(report.changeSec, 2000);
    expect(report.topIncreasedPkg, 'fb');
    expect(report.topIncreaseSec, 3000);
    expect(report.nightSec, 3600);
    expect(report.unlocks, 2);
  });

  testWidgets('preview: PhoneX dashboard + App Lock তালিকা', (tester) async {
    tester.view.physicalSize = const Size(880, 920);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    Widget panel(String heading, Widget child) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              heading,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );

    final base = AppTheme.build(AppColors.obsidian);
    final theme = base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: 'HindSiliguri',
        fontFamilyFallback: const ['NotoColorEmoji'],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Scaffold(
          backgroundColor: const Color(0xFF0B1026),
          body: Row(
            children: [
              panel('PhoneX', const PhonexScreen()),
              panel('App Lock', const AppLockScreen()),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('PhoneX'), findsWidgets);
    expect(find.text('App Lock'), findsWidgets);
    expect(find.text('Facebook'), findsWidgets);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/phonex_preview.png'),
    );
  });
}

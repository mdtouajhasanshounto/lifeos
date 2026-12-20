import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/theme/lock_theme_bridge.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/widgets/splash_screen.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Box<dynamic> box;

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('splash_test');
    Hive.init(dir.path);
    box = await Hive.openBox<dynamic>('settings');
    await _loadFont('BalooDa2', ['assets/fonts/BalooDa2.ttf']);
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
  });

  setUp(() async => box.clear());

  group('SplashSettings', () {
    test('default Theme অনুযায়ী', () {
      expect(SplashSettings.read(box), SplashStyle.theme);
    });

    test('বেছে নিলে save হয় ও ফিরে পড়া যায়', () async {
      for (final style in SplashStyle.values) {
        await SplashSettings.save(box, style);
        expect(box.get(SplashSettings.key), style.name);
        expect(SplashSettings.read(box), style);
      }
    });

    test('অজানা মান থাকলে default', () async {
      await box.put(SplashSettings.key, 'অজানা');
      expect(SplashSettings.read(box), SplashStyle.theme);
    });

    test('Theme অনুযায়ী pack ধরে resolve হয়', () {
      expect(
        SplashSettings.resolve(SplashStyle.theme, DesignPack.glass),
        SplashStyle.glass,
      );
      expect(
        SplashSettings.resolve(SplashStyle.theme, DesignPack.notebook),
        SplashStyle.notebook,
      );
      // নির্দিষ্ট style বেছে নিলে pack যাই হোক সেটাই থাকে।
      expect(
        SplashSettings.resolve(SplashStyle.dark, DesignPack.notebook),
        SplashStyle.dark,
      );
      expect(
        SplashSettings.resolve(SplashStyle.notebook, DesignPack.glass),
        SplashStyle.notebook,
      );
    });
  });

  group('LockThemeBridge.styleFor', () {
    test('খাতা pack হলে খাতা ধাঁচ', () {
      expect(
        LockThemeBridge.styleFor(DesignPack.notebook, isLightTheme: true),
        'notebook',
      );
      expect(
        LockThemeBridge.styleFor(DesignPack.notebook, isLightTheme: false),
        'notebook',
      );
    });

    test('কালো বিন্দু pack হলে বিন্দু ধাঁচ (theme যাই হোক)', () {
      expect(
        LockThemeBridge.styleFor(DesignPack.dot, isLightTheme: true),
        'dot',
      );
      expect(
        LockThemeBridge.styleFor(DesignPack.dot, isLightTheme: false),
        'dot',
      );
    });

    test('Glass pack: হালকা theme-এ গ্লাস, গাঢ় theme-এ অ্যাপল গাঢ়', () {
      expect(
        LockThemeBridge.styleFor(DesignPack.glass, isLightTheme: true),
        'glass',
      );
      expect(
        LockThemeBridge.styleFor(DesignPack.glass, isLightTheme: false),
        'dark',
      );
    });
  });

  testWidgets('splash ৩ style preview', (tester) async {
    tester.view.physicalSize = const Size(1140, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const design = DesignSettings(
      pack: DesignPack.notebook,
      titleFontId: 'baloo',
      bodyFontId: 'hind',
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'HindSiliguri'),
        home: const Material(
          child: Row(
            children: [
              Expanded(
                child: SplashView(style: SplashStyle.dark, progress: 0.7),
              ),
              Expanded(
                child: SplashView(style: SplashStyle.glass, progress: 0.7),
              ),
              Expanded(
                child: SplashView(
                  style: SplashStyle.notebook,
                  design: design,
                  progress: 0.7,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Logo ছবিটা আসলেই load করে তারপর ছবি তোলা।
    await tester.runAsync(() async {
      final context = tester.element(find.byType(Row));
      await precacheImage(const AssetImage(SplashView.logoAsset), context);
    });
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('LifeOS'), findsNWidgets(3));
    expect(find.text(SplashView.tagline), findsNWidgets(3));
    await expectLater(
      find.byType(Row),
      matchesGoldenFile('goldens/splash_settings_preview.png'),
    );
  });

  testWidgets('SplashGate tap করলে সঙ্গে সঙ্গে সরে যায়', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SplashGate(child: Scaffold(body: Text('মূল পর্দা'))),
      ),
    );
    await tester.pump();
    expect(find.text('LifeOS'), findsOneWidget);

    await tester.tap(find.byType(SplashGate));
    await tester.pump();
    expect(find.text('LifeOS'), findsNothing);
    expect(find.text('মূল পর্দা'), findsOneWidget);
  });
}

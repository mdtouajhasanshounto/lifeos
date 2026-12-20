import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/phonex/cooldown.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/widgets/app_background.dart';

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
    textTheme: AppTheme.build(
      colors,
    ).textTheme.apply(fontFamily: 'HindSiliguri'),
  );
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    builder: (context, child) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'HindSiliguri'),
      child: child!,
    ),
    home: AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: CooldownGate(
            appName: 'Facebook',
            icon: Container(
              width: 76,
              height: 76,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFF1877F2),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Text(
                'f',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 52,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            usageLine: 'আজ ১ ঘণ্টা ২০ মিনিট · ২৩ বার খুলেছে',
            seconds: 5,
            onEnter: () {},
            onCancel: () {},
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('cooldown_preview');
    Hive.init(dir.path);
    await Hive.openBox('settings');
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  for (final (name, colors, pack) in [
    ('glass', AppColors.minimalWhite, 'glass'),
    ('dark', AppColors.obsidian, 'glass'),
    (
      'notebook',
      const DesignSettings(
        pack: DesignPack.notebook,
      ).effectiveColors(AppColors.obsidian),
      'notebook',
    ),
  ]) {
    testWidgets('cooldown preview render: $name', (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      Hive.box('settings').put('design_pack', pack);
      await tester.pumpWidget(_app(colors));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/cooldown_$name.png'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

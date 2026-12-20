import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/salah_settings_page.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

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
    await tester.runAsync(() async {
      await Hive.box('deen_settings').clear();
      await Hive.box('settings').put('design_pack', 'glass');
    });
    DeenStore.savePlaceName('মাগুরা');
  }


  for (final (name, colors, pack) in [
    ('glass', AppColors.minimalWhite, 'glass'),
    ('dark', AppColors.obsidian, 'glass'),
    (
      'notebook',
      const DesignSettings(pack: DesignPack.notebook)
          .effectiveColors(AppColors.obsidian),
      'notebook',
    ),
  ]) {
    testWidgets('preview render: $name', (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.runAsync(() async {
        await Hive.box('settings').put('design_pack', pack);
      });
      await tester.pumpWidget(_app(colors));
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/prayer_settings_$name.png'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

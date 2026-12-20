import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/qibla_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/qibla_service.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Widget _app(Widget home, {bool notebook = true}) {
  final colors = DesignSettings(
    pack: notebook ? DesignPack.notebook : DesignPack.glass,
  ).effectiveColors(AppColors.themes[0]);
  final base = AppTheme.build(colors);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: 'HindSiliguri'),
    ),
    builder: (context, child) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'HindSiliguri'),
      child: child!,
    ),
    home: Scaffold(body: home),
  );
}

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('qibla');
    Hive.init(dir.path);
    for (final box in ['settings', 'deen_settings', 'deen_meta']) {
      if (!Hive.isBoxOpen(box)) await Hive.openBox(box);
    }
    // মাগুরা — ব্যবহারকারীর অবস্থান।
    DeenStore.savePlaceName('মাগুরা, মাগুরা সদর');
    DeenStore.saveSettings(
      method: DeenStore.methodKey,
      asr: DeenStore.asrKey,
      highLat: DeenStore.highLatKey,
      lat: 23.4873,
      lng: 89.4198,
      tzMinutes: 360,
    );
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
  });

  test('bearing ও দূরত্ব: ঢাকা/মাগুরা থেকে প্রায় ২৭৭-২৭৮°', () {
    expect(QiblaService.bearingToKaaba(23.8103, 90.4125),
        closeTo(277.57, 0.1));
    expect(QiblaService.bearingToKaaba(23.4873, 89.4198),
        closeTo(277.59, 0.1));
    expect(QiblaService.distanceToKaabaKm(23.8103, 90.4125),
        closeTo(5172, 5));
    expect(QiblaService.distanceToKaabaKm(23.4873, 89.4198),
        closeTo(5076, 5));
    // কাবার ঠিক উত্তরে থাকলে দিক দক্ষিণ (১৮০°)।
    expect(QiblaService.bearingToKaaba(30, QiblaService.kaabaLng),
        closeTo(180, 0.01));
  });

  test('angleDiff ও smoothing ছোট পথে যায়', () {
    expect(QiblaService.angleDiff(350, 10), 20);
    expect(QiblaService.angleDiff(10, 350), -20);
    expect(QiblaService.angleDiff(277, 277), 0);
    // ৩৫৯ থেকে ১-এর দিকে এগোলে ০ পেরিয়ে যাবে, উল্টো ঘুরবে না।
    final next = QiblaService.smoothHeading(359, 1, 0.5);
    expect(next, closeTo(0, 0.01));
  });

  testWidgets('preview: কিবলা ঠিক দিকে (খাতা pack)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(const QiblaScreen(debugHeading: 277.6)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('ঠিক কিবলার দিকে'), findsOneWidget);
    await expectLater(
      find.byType(QiblaScreen),
      matchesGoldenFile('goldens/qibla_aligned.png'),
    );
  });

  testWidgets('preview: ঘুরতে হবে + sensor নেই (Glass pack)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(const QiblaScreen(debugHeading: 240), notebook: false),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('ডানদিকে ঘুরুন'), findsOneWidget);
    await expectLater(
      find.byType(QiblaScreen),
      matchesGoldenFile('goldens/qibla_turn.png'),
    );

    await tester.pumpWidget(
      _app(const QiblaScreen(key: ValueKey('nosensor'), debugNoSensor: true)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('sensor পাওয়া যায়নি'), findsOneWidget);
  });
}

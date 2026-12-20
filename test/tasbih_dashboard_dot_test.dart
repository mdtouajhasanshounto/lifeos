/// কালো বিন্দু pack-এ তাসবিহ ড্যাশবোর্ডের খোলা বিন্দু layout;
/// অন্য pack-এ আগের কার্ড layout হুবহু।
/// Preview: flutter test --update-goldens test/tasbih_dashboard_dot_test.dart
/// তারপর goldens/tasbih_dashboard_dot.png → your_files-এ কপি।
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/tasbih_dashboard_screen.dart';
import 'package:lifeos/services/tasbih_store.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/widgets/dot_matrix.dart';
import 'package:lifeos/widgets/glass_card.dart';

Widget _app(DesignPack pack) {
  final colors = DesignSettings(pack: pack).effectiveColors(AppColors.obsidian);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.build(
      colors,
      titleFont: 'HindSiliguri',
      bodyFont: 'HindSiliguri',
    ),
    home: const Scaffold(body: TasbihDashboardScreen()),
  );
}

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('tasbih_dash_dot');
    Hive.init(dir.path);
    await Hive.openBox('settings');
    await Hive.openBox('tasbih_session');
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);

    // আসল TasbihStore history আকারে বীজ: আজ ১৮০, ধারা ৩ দিন।
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    Map<String, dynamic> entry(int daysAgo, String name, int total) => {
      'date': TasbihStore.dayKey(today.subtract(Duration(days: daysAgo))),
      'counterId': 'c-$name',
      'name': name,
      'waqtTag': null,
      'total': total,
    };
    final box = Hive.box('tasbih_session');
    await box.clear();
    await box.put('migratedV2', true);
    await box.put('history', [
      entry(0, 'সুবহানাল্লাহ', 120),
      entry(0, 'আলহামদুলিল্লাহ', 60),
      entry(1, 'সুবহানাল্লাহ', 90),
      entry(2, 'ইস্তিগফার', 45),
      entry(5, 'সুবহানাল্লাহ', 200),
      entry(20, 'দরূদ শরীফ', 300),
      entry(100, 'সুবহানাল্লাহ', 500),
    ]);
  });

  bool hasDotNumber(WidgetTester tester, String text) => tester
      .widgetList<DotMatrixText>(find.byType(DotMatrixText))
      .any((w) => w.text == text);

  testWidgets('dot pack: খোলা বিন্দু dashboard, chip বদল, share', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(DesignPack.dot));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const Key('tasbih-dot-dashboard')), findsOneWidget);
    expect(find.byType(GlassCard), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('তাসবিহ ড্যাশবোর্ড'), findsOneWidget);
    for (final label in ['আজ', 'সপ্তাহ', 'মাস', 'বছর']) {
      expect(find.text(label), findsWidgets);
    }
    expect(find.textContaining('মোট জিকির'), findsOneWidget);
    expect(find.text('দৈনিক গড়'), findsOneWidget);
    expect(find.text('সর্বোচ্চ দিন'), findsOneWidget);
    expect(find.byKey(const Key('tasbih-dot-streak-ring')), findsOneWidget);
    expect(find.text('বর্তমান ধারা (দিন)'), findsOneWidget);
    expect(find.text('সেরা ধারা'), findsOneWidget);
    expect(find.text('সক্রিয় দিন'), findsOneWidget);
    expect(hasDotNumber(tester, '3'), isTrue); // বর্তমান ধারা
    expect(find.byType(DotDivider), findsWidgets);
    expect(tester.takeException(), isNull);

    // আজ chip: মোট ১৮০ বিন্দু সংখ্যায়, বিতরণ DotProgress সারিতে।
    await tester.tap(find.text('আজ').first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(hasDotNumber(tester, '180'), isTrue);
    await tester.scrollUntilVisible(
      find.byKey(const Key('tasbih-dot-chart')),
      200,
    );
    await tester.pump(const Duration(milliseconds: 300));
    final chart = tester.widget<DotColumnChart>(
      find.byKey(const Key('tasbih-dot-chart')),
    );
    expect(chart.values, [180]);
    expect(chart.highlightIndex, 0);
    await tester.scrollUntilVisible(find.text('জিকির বিতরণ'), 200);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('সুবহানাল্লাহ'), findsOneWidget);
    expect(find.text('১২০ · ৬৭%'), findsOneWidget);
    expect(find.byType(DotProgress), findsWidgets);

    // মাস/বছর: স্তম্ভ ঘন হলেও overflow নয়, বছর সাপ্তাহিক স্তম্ভ।
    await tester.drag(
      find.byKey(const Key('tasbih-dot-dashboard')),
      const Offset(0, 1200),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('বছর').first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('প্রতি স্তম্ভ এক সপ্তাহ'), findsOneWidget);
    final yearChart = tester.widget<DotColumnChart>(
      find.byKey(const Key('tasbih-dot-chart')),
    );
    expect(yearChart.values.length, inInclusiveRange(1, 54));
    expect(
      yearChart.values.fold<int>(0, (a, b) => a + b),
      TasbihStore.totalBetween(DateTime(DateTime.now().year), DateTime.now()),
    );
    expect(tester.takeException(), isNull);

    // Share আগের মতো summary copy করে।
    await tester.tap(find.byTooltip('শেয়ার'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('সারসংক্ষেপ কপি হয়েছে'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('dot pack 320dp: overflow নয়, মাস graph-সহ', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(DesignPack.dot));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('মাস').first);
    await tester.pump(const Duration(milliseconds: 300));
    final chart = tester.widget<DotColumnChart>(
      find.byKey(const Key('tasbih-dot-chart')),
    );
    expect(chart.values.length, DateTime.now().day);
    await tester.drag(
      find.byKey(const Key('tasbih-dot-dashboard')),
      const Offset(0, -900),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('জিকির বিতরণ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('glass pack: আগের কার্ড dashboard হুবহু', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(DesignPack.glass));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('📊 তাসবিহ ড্যাশবোর্ড'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(4));
    expect(find.byType(GlassCard), findsWidgets);
    expect(find.byKey(const Key('tasbih-dot-dashboard')), findsNothing);
    expect(find.byType(DotColumnChart), findsNothing);
    expect(find.byType(DotRing), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview golden (dot dashboard)', (tester) async {
    tester.view.physicalSize = const Size(390, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(DesignPack.dot));
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(
      find.byType(TasbihDashboardScreen),
      matchesGoldenFile('goldens/tasbih_dashboard_dot.png'),
    );
  });
}

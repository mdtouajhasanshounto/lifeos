/// কালো বিন্দু pack-এ তাসবিহ ঘড়ি-কাঁটা design; অন্য pack-এ আগেরটা।
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/tasbih_screen.dart';
import 'package:lifeos/services/tasbih_store.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/widgets/dot_matrix.dart';

Widget _app(DesignPack pack) {
  final colors = DesignSettings(pack: pack).effectiveColors(AppColors.obsidian);
  return MaterialApp(theme: AppTheme.build(colors), home: const TasbihScreen());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('tasbih_dot');
    Hive.init(dir.path);
    for (final box in [
      'settings',
      'tasbih_session',
      'deen_meta',
      'amal_log',
      'amal_routines',
    ]) {
      await Hive.openBox(box);
    }
  });

  var seeded = false;
  setUp(() async {
    if (seeded) return;
    seeded = true;
    await Hive.box('tasbih_session').clear();
    TasbihStore.counters(); // migration আগে শেষ হোক
    final counter = TasbihCounter(
      id: 'c-test',
      name: 'সুবহানাল্লাহ',
      arabic: 'سُبْحَانَ اللَّهِ',
      lapLimit: 100,
      count: 67,
      rounds: 1,
    );
    TasbihStore.saveCounters([counter]);
    TasbihStore.recordCount(counter, 5);
  });

  testWidgets('dot pack: clock design, tap counts, list has targets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(DesignPack.dot));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('শুরু'), findsOneWidget);
    expect(find.text('চাপ দিন'), findsOneWidget);
    expect(find.text('লক্ষ্য ১০০'), findsWidgets);
    expect(find.text('আর ৩৩ বাকি'), findsWidgets);
    expect(find.byType(DotMatrixText), findsWidgets);
    expect(tester.takeException(), isNull);

    // বড় চাপ বোতামে গণনা বাড়ে।
    await tester.tap(find.text('চাপ দিন'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('আর ৩২ বাকি'), findsWidgets);
    expect(TasbihStore.counters().first.count, 68);

    // তালিকায় লক্ষ্য chip ও চলছে pill।
    await tester.tap(find.byTooltip('Counter তালিকা'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('লক্ষ্য বাছাই'), findsOneWidget);
    expect(find.text('চলছে'), findsOneWidget);
    expect(find.text('নিজের যিকির যোগ করুন'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // লক্ষ্য ৫০০ বাছলে counter-এর lapLimit বদলায়।
    await tester.tap(find.text('৫০০'));
    await tester.pump();
    expect(TasbihStore.counters().first.lapLimit, 500);

    // 320dp ছোট পর্দায় overflow নয়।
    tester.view.physicalSize = const Size(320, 640);
    await tester.tap(find.byTooltip('গণনা'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('চাপ দিন'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });


  testWidgets('glass pack: আগের তাসবিহ, ঘড়ি design নয়', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(DesignPack.glass));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('চাপ দিন'), findsNothing);
    expect(find.text('শুরু'), findsNothing);
    expect(find.textContaining('রাউন্ড:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

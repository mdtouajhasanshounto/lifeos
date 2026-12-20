import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/nova/calculator_engine.dart';
import 'package:lifeos/nova/calculator_tab.dart';
import 'package:lifeos/nova/nova_ict_tabs.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('calculator_test');
    Hive.init(dir.path);
    await Hive.openBox('nova_history');
    await Hive.openBox('settings');
    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
      // বাংলা লেখা preview-তে দেখানোর জন্য fallback
      '/usr/share/fonts/truetype/noto/NotoSansBengali-Regular.ttf',
      '/usr/share/fonts/truetype/noto/NotoSansBengali-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('BalooDa2', ['assets/fonts/BalooDa2.ttf']);
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
  });

  group('হিসাব engine', () {
    double eval(String e, {bool degree = true}) {
      final r = CalculatorEngine.evaluate(e, degree: degree);
      expect(r.ok, isTrue, reason: '$e → ${r.error}');
      return r.value!;
    }

    test('যোগ-বিয়োগ-গুণ-ভাগ ও ক্রম', () {
      expect(eval('1250+340×2'), 1930);
      expect(eval('10-4-3'), 3);
      expect(eval('100÷4÷5'), 5);
      expect(eval('2+3×4'), 14);
      expect(eval('0.1+0.2'), closeTo(0.3, 1e-12));
    });

    test('বন্ধনী ও অন্তর্নিহিত গুণ', () {
      expect(eval('(25+15)×4'), 160);
      expect(eval('2(3+1)'), 8);
      expect(eval('((2+3))'), 5);
      expect(eval('2π'), closeTo(6.283185307, 1e-9));
    });

    test('শতাংশ', () {
      expect(eval('50%'), 0.5);
      expect(eval('200+10%'), 220);
      expect(eval('200-10%'), 180);
      expect(eval('200×10%'), 20);
    });

    test('বৈজ্ঞানিক', () {
      expect(eval('sin(30)'), closeTo(0.5, 1e-12));
      expect(eval('cos(60)'), closeTo(0.5, 1e-12));
      expect(eval('log(100)'), closeTo(2, 1e-12));
      expect(eval('√(25)'), 5);
      expect(eval('5²'), 25);
      expect(eval('2^10'), 1024);
      expect(eval('5!'), 120);
      expect(
        eval('sin(3.141592653589793/2)', degree: false),
        closeTo(1, 1e-12),
      );
    });

    test('বাংলা সংখ্যা ও ভুল ধরা', () {
      expect(eval('১২৫০+৩৪০'), 1590);
      expect(CalculatorEngine.evaluate('10÷0').ok, isFalse);
      expect(CalculatorEngine.evaluate('12+').ok, isFalse);
      expect(CalculatorEngine.evaluate('').ok, isFalse);
    });

    test('format: লাখ কমা ও বাংলা সংখ্যা', () {
      expect(calcFormat(1930), '1,930');
      expect(calcFormat(123456), '1,23,456');
      expect(calcFormat(1930, bengali: true), '১,৯৩০');
      expect(calcFormat(0.30000000000000004), '0.3');
    });
  });

  group('একক ও টাকা', () {
    test('দৈর্ঘ্য, ওজন, ক্ষেত্রফল, ডেটা', () {
      final length = calcUnitCategories[0];
      expect(
        calcConvertUnit(length, length.units[3], length.units[2], 1),
        1000,
      ); // km → m
      final weight = calcUnitCategories[1];
      expect(
        calcConvertUnit(weight, weight.units[1], weight.units[0], 1),
        1000,
      ); // kg → g
      final area = calcUnitCategories[3];
      expect(
        calcConvertUnit(area, area.units[6], area.units[0], 1),
        10000,
      ); // ha → m²
      final data = calcUnitCategories[4];
      expect(
        calcConvertUnit(data, data.units[2], data.units[1], 1),
        1024,
      ); // MB → KB
    });

    test('তাপমাত্রা', () {
      final temp = calcUnitCategories[2];
      expect(calcConvertUnit(temp, temp.units[0], temp.units[1], 100), 212);
      expect(calcConvertUnit(temp, temp.units[1], temp.units[0], 32), 0);
      expect(calcConvertUnit(temp, temp.units[0], temp.units[2], 0), 273.15);
    });

    test('টাকার ছাড়', () {
      final r = calcMoney(1000, 10);
      expect(r.percentAmount, 100);
      expect(r.afterDiscount, 900);
      expect(r.afterIncrease, 1100);
    });
  });

  group('Number System ও logic gate', () {
    test('base বদল', () {
      final r = calcNumberSystem('25', 10)!;
      expect(r.binary, '11001');
      expect(r.octal, '31');
      expect(r.hex, '19');
      expect(calcNumberSystem('FF', 16)!.decimal, 255);
      expect(calcNumberSystem('102', 2), isNull);
    });

    test('logic gate', () {
      expect(calcLogicGate('AND', true, false), isFalse);
      expect(calcLogicGate('OR', true, false), isTrue);
      expect(calcLogicGate('XOR', true, true), isFalse);
      expect(calcLogicGate('NAND', true, true), isFalse);
      expect(calcLogicGate('NOT', true, false), isFalse);
    });
  });

  testWidgets('বোতাম চাপলে live উত্তর ও ইতিহাসে save', (tester) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppColors.aurora),
        home: const Scaffold(body: CalculatorTab()),
      ),
    );
    for (final key in ['1', '2', '+', '3']) {
      await tester.tap(find.text(key).last);
      await tester.pump();
    }
    expect(find.text('= 15'), findsOneWidget);
    await tester.tap(find.text('='));
    await tester.pump();
    expect(find.text('15'), findsWidgets);
    final history = Hive.box('nova_history').values.toList();
    expect(history.any((e) => e is Map && e['expr'] == '12+3'), isTrue);
  });

  testWidgets('Number System পর্দা দেখায়', (tester) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppColors.aurora),
        home: const Scaffold(body: NumberSystemTab()),
      ),
    );
    expect(find.text('11001'), findsOneWidget);
    expect(find.text('Logic Gate'), findsOneWidget);
  });

  testWidgets('golden preview: glass + খাতা পাশাপাশি', (tester) async {
    tester.view.physicalSize = const Size(780, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const notebook = DesignSettings(pack: DesignPack.notebook);
    Widget pane(AppColors colors, String title, String? font) {
      return Expanded(
        child: Theme(
          data: AppTheme.build(colors, titleFont: font, bodyFont: font),
          child: Builder(
            builder: (context) {
              final c = AppTheme.of(context);
              return Container(
                color: c.notebook ? c.paperColor : c.gradientBottom,
                padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
                child: DefaultTextStyle(
                  style: TextStyle(fontFamily: font, color: c.textPrimary),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Expanded(
                        child: CalculatorTab(initialExpr: '1250+340×2'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Row(
            children: [
              pane(AppColors.aurora, 'Calculator', 'HindSiliguri'),
              pane(
                notebook.effectiveColors(AppColors.aurora),
                'হিসাবের খাতা',
                'BalooDa2',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/calculator_preview.png'),
    );
  });
}

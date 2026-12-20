import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/phonex/phonex_widget_data.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

const _barColors = [
  Color(0xFF1877F2),
  Color(0xFFE62117),
  Color(0xFF0E9F6E),
  Color(0xFFF2B01E),
];

Widget _panel(String style, bool large) {
  final colors = phonexWidgetColors(style);
  final data = PhonexWidgetData.fromUsage(
    {
      'com.facebook.katana': 80,
      'com.google.android.youtube': 55,
      'com.lifeos.lifeos': 40,
      'com.android.chrome': 25,
      'com.example.other': 75,
    },
    {
      'com.facebook.katana': 'Facebook',
      'com.google.android.youtube': 'YouTube',
      'com.lifeos.lifeos': 'LifeOS',
      'com.android.chrome': 'Chrome',
      'com.example.other': 'অন্যান্য',
    },
    screenOnMinutes: 340,
    yesterdayMinutes: 315,
  );
  final rows = data.visibleRows(large: large);
  final maxMin = rows.first.minutes;
  return Container(
    width: 360,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: colors.bg,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Stack(
      children: [
        if (style == 'notebook')
          Positioned.fill(
            child: CustomPaint(painter: _RuledPainter()),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  'আজ স্ক্রিন অন ছিল',
                  style: TextStyle(fontSize: 13, color: colors.sub),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E9F6E),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'PhoneX',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              data.totalText,
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w900,
                color: colors.text,
              ),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < rows.length; i++) ...[
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _barColors[i],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      rows[i].label.substring(0, 1),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                rows[i].label,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: colors.text,
                                ),
                              ),
                            ),
                            Text(
                              PhonexWidgetData.formatShort(rows[i].minutes),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: colors.sub,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: rows[i].minutes / maxMin,
                            minHeight: 6,
                            color: _barColors[i],
                            backgroundColor: colors.track,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (large && data.compareText != null)
              Text(
                data.compareText!,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0E9F6E),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class _RuledPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = const Color(0x8CABC3DC)
      ..strokeWidth = 1;
    for (var y = 30.0; y < size.height; y += 30) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    final margin = Paint()
      ..color = const Color(0xFFDC7878)
      ..strokeWidth = 1.6;
    canvas.drawLine(const Offset(14, 0), Offset(14, size.height), margin);
  }

  @override
  bool shouldRepaint(_RuledPainter old) => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
  });

  testWidgets('phonex widget preview render', (tester) async {
    tester.view.physicalSize = const Size(780, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'HindSiliguri'),
        home: Scaffold(
          backgroundColor: const Color(0xFF2E343B),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                _panel('glass', true),
                _panel('dark', true),
                _panel('glass', false),
                _panel('notebook', false),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/phonex_widget_preview.png'),
    );
  });
}

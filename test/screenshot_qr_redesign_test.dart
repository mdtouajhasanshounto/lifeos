import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/inbox_item.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/screens/qr_history_screen.dart';
import 'package:lifeos/screens/screenshot_inbox_screen.dart';
import 'package:lifeos/services/qr_types.dart';
import 'package:lifeos/services/screenshot_qr_logic.dart';
import 'package:lifeos/theme/app_theme.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent <= 0.01) return true;
    if (!result.passed) {
      throw FlutterError(await generateFailureOutput(result, golden, basedir));
    }
    return result.passed;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/screenshot_qr_redesign_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('shot_qr_test');
    Hive.init(dir.path);
    for (final reg in [
      () => Hive.registerAdapter(InboxItemAdapter()),
      () => Hive.registerAdapter(NoteAdapter()),
      () => Hive.registerAdapter(TaskAdapter()),
      () => Hive.registerAdapter(ExpenseAdapter()),
    ]) {
      try {
        reg();
      } catch (_) {}
    }
    await Hive.openBox<InboxItem>('inbox');
    await Hive.openBox<Note>('notes');
    await Hive.openBox<Task>('tasks');
    await Hive.openBox<Expense>('expenses');
    await Hive.openBox('clipboard');
    await Hive.openBox('qr_history');
    await Hive.openBox('settings');
    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('NotoSansBengali', [
      '/usr/share/fonts/truetype/noto/NotoSansBengali-Regular.ttf',
      '/usr/share/fonts/truetype/noto/NotoSansBengali-Bold.ttf',
    ]);
    await _loadFont('NotoColorEmoji', [
      '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf',
    ]);
  });

  group('screenshot ধরন চেনা', () {
    test('বিকাশ রসিদ থেকে টাকা ও ধরন', () {
      final info = ScreenshotClassify.of(
          'bKash\nSend Money Successful\nAmount 500.00 Taka\nTrxID ABC123');
      expect(info.kind, ShotKind.receipt);
      expect(info.amount, 500);
    });

    test('বাংলা সংখ্যার রসিদ', () {
      final info = ScreenshotClassify.of('নগদ পেমেন্ট\nমোট ১,২৫০ টাকা');
      expect(info.kind, ShotKind.receipt);
      expect(info.amount, 1250);
    });

    test('চ্যাট ও লেখা', () {
      expect(
          ScreenshotClassify.of('WhatsApp\nonline\nআসসালামু আলাইকুম\nকেমন আছো\n10:30 pm')
              .kind,
          ShotKind.chat);
      expect(
          ScreenshotClassify.of(
                  'এটি একটি লম্বা লেখা যেখানে অনেক কথা আছে এবং এটি পড়ার জন্য রাখা হয়েছে যাতে পরে কাজে লাগে।')
              .kind,
          ShotKind.text);
    });

    test('পুরনো পরিষ্কারের হিসাব', () {
      final now = DateTime(2026, 12, 18);
      expect(
          ScreenshotClassify.oldCount(
              [now, now.subtract(const Duration(days: 40))],
              now: now),
          1);
    });
  });

  group('QR ধরন ও বানানো round-trip', () {
    test('Wi-Fi বানিয়ে আবার পড়া', () {
      final payload =
          QrPayload.wifi(ssid: 'Basha WiFi', password: 'p@ss;word');
      final scan = QrScan.parse(payload);
      expect(scan.type, QrType.wifi);
      expect(scan.fields['SSID'], 'Basha WiFi');
    });

    test('লিংক ও নম্বর', () {
      expect(QrScan.parse(QrPayload.link('youtube.com/watch?v=x')).type,
          QrType.url);
      final phone = QrScan.parse(QrPayload.phone('01712-345678'));
      expect(phone.type, QrType.phone);
      expect(phone.fields['Number'], '01712345678');
    });

    test('বিকাশ/নগদ নম্বর চেনা', () {
      final bkash = QrScan.parse('bKash 01712345678');
      expect(bkash.type, QrType.payment);
      expect(bkash.fields['Service'], 'বিকাশ');
      expect(bkash.fields['Number'], '01712345678');
      final nagad = QrScan.parse('নগদ: +8801812345678');
      expect(nagad.fields['Service'], 'নগদ');
      expect(nagad.fields['Number'], '01812345678');
      final only = QrScan.parse('01912345678');
      expect(only.type, QrType.payment);
    });
  });

  testWidgets('preview golden: screenshot grid + QR ইতিহাস', (tester) async {
    await tester.runAsync(() async {
      final inbox = Hive.box<InboxItem>('inbox');
      await inbox.clear();
      final now = DateTime.now();
      await inbox.add(InboxItem(
        id: '1',
        receivedAt: now,
        ocrText: 'bKash\nSend Money\nAmount 500 Taka',
        processed: true,
      ));
      await inbox.add(InboxItem(
        id: '2',
        receivedAt: now.subtract(const Duration(hours: 2)),
        ocrText: 'WhatsApp\nonline\nআসসালামু আলাইকুম\nকেমন আছো\n10:30 pm',
        processed: true,
      ));
      await inbox.add(InboxItem(
        id: '3',
        receivedAt: now.subtract(const Duration(days: 1)),
        ocrText: 'আজকের পড়া: সূরা লুকমান আয়াত ১৭ থেকে গুরুত্বপূর্ণ শিক্ষা নেওয়া হয়েছে।',
        processed: true,
      ));
      final qr = Hive.box('qr_history');
      await qr.clear();
      await qr.add({
        'text': 'bKash 01712345678',
        'time': now.toIso8601String(),
        'pinned': true,
      });
      await qr.add({
        'text': 'WIFI:T:WPA;S:Basha WiFi;P:secret;;',
        'time': now.subtract(const Duration(hours: 1)).toIso8601String(),
        'pinned': false,
      });
      await qr.add({
        'text': 'https://youtube.com/watch?v=abc',
        'time': now.subtract(const Duration(hours: 3)).toIso8601String(),
        'pinned': false,
      });
    });

    tester.view.physicalSize = const Size(760, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(AppColors.obsidian).copyWith(
          textTheme: AppTheme.build(AppColors.obsidian).textTheme.apply(
            fontFamily: 'NotoSansBengali',
            fontFamilyFallback: const ['NotoColorEmoji', 'Roboto'],
          ),
        ),
        builder: (context, child) => DefaultTextStyle.merge(
          style: const TextStyle(
            fontFamily: 'NotoSansBengali',
            fontFamilyFallback: ['NotoColorEmoji', 'Roboto'],
          ),
          child: child!,
        ),
        home: const Scaffold(
          backgroundColor: Color(0xFF080B16),
          body: Row(
            children: [
              Expanded(child: ScreenshotInboxScreen()),
              Expanded(child: QrHistoryScreen()),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Screenshot Inbox'), findsOneWidget);
    expect(find.text('QR ইতিহাস'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/screenshot_qr_preview.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

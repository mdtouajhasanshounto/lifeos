import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/screens/clipboard_inbox_screen.dart';
import 'package:lifeos/services/clipboard_store.dart';
import 'package:lifeos/services/detect_text.dart';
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

/// কার্ডের নকশা আস্তে দোলে, তাই সামান্য pixel পার্থক্য মাফ।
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
    Uri.parse('test/clipboard_redesign_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('clipboard_test');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) {
      // Task adapter typeId প্রকল্পে নিবন্ধিত; দ্বিতীয়বার এড়ানো।
      try {
        Hive.registerAdapter(TaskAdapter());
      } catch (_) {}
    }
    await Hive.openBox<Task>('tasks');
    await Hive.openBox('clipboard');
    await Hive.openBox('settings');
    await Hive.openBox('ai_trees');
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

  setUp(() async {
    await Hive.box('clipboard').clear();
  });

  group('ধরন চেনা', () {
    test('link, phone, email, wifi, code, sensitive', () {
      expect(TextInsight.typeOf('https://youtube.com/watch?v=abc'), 'link');
      expect(TextInsight.typeOf('01712-345678'), 'phone');
      expect(TextInsight.typeOf('shanto@example.com'), 'email');
      expect(TextInsight.typeOf('WIFI:S:HomeNet;T:WPA;P:1234;;'), 'wifi');
      expect(TextInsight.typeOf('void main() { return; }'), 'code');
      expect(TextInsight.isSensitive('আপনার OTP কোড 482913'), isTrue);
      expect(TextInsight.isSensitive('password: abc123'), isTrue);
      expect(clipTypeLabel('link'), 'লিংক');
      expect(clipTypeLabel('text', sensitive: true), 'গোপন');
    });
  });

  group('store', () {
    test('add, dedupe উপরে ওঠে, পিন উপরে, খোঁজা ও filter', () {
      final t0 = DateTime(2026, 12, 18, 10);
      expect(ClipboardStore.add('https://example.com', now: t0), isTrue);
      expect(
        ClipboardStore.add(
          '01712-345678',
          now: t0.add(const Duration(minutes: 1)),
        ),
        isTrue,
      );
      // একই লেখা আবার — ডুপ্লিকেট নয়, সময় হালনাগাদ।
      expect(
        ClipboardStore.add(
          'https://example.com',
          now: t0.add(const Duration(minutes: 2)),
        ),
        isFalse,
      );
      expect(Hive.box('clipboard').length, 2);

      var items = ClipboardStore.visible();
      expect(items.first['type'], 'link'); // সবচেয়ে নতুন উপরে

      final phone = items.firstWhere((e) => e['type'] == 'phone');
      ClipboardStore.togglePin(phone['id'] as String);
      items = ClipboardStore.visible();
      expect(items.first['type'], 'phone'); // পিন উপরে

      expect(ClipboardStore.visible(filter: 'link').length, 1);
      expect(ClipboardStore.visible(filter: 'pinned').length, 1);
      expect(ClipboardStore.visible(query: '01712').length, 1);
      expect(ClipboardStore.visible(query: 'নেই').length, 0);
    });

    test('মুছা ও undo, পুরনো পরিষ্কার পিন রাখে', () {
      final old = DateTime(2026, 10, 1);
      ClipboardStore.add('পুরনো লেখা', now: old);
      ClipboardStore.add('পিন করা পুরনো', now: old);
      final pinned = ClipboardStore.visible().firstWhere(
        (e) => e['text'] == 'পিন করা পুরনো',
      );
      ClipboardStore.togglePin(pinned['id'] as String);
      ClipboardStore.prune(now: DateTime(2026, 12, 18));
      final texts = ClipboardStore.visible().map((e) => e['text']).toList();
      expect(texts, contains('পিন করা পুরনো'));
      expect(texts, isNot(contains('পুরনো লেখা')));

      final removed = ClipboardStore.remove(pinned['id'] as String);
      expect(removed, isNotNull);
      expect(ClipboardStore.visible(), isEmpty);
      ClipboardStore.restore(removed!);
      expect(ClipboardStore.visible().length, 1);
    });

    test('select করা অংশ সীমা মেনে কাটে', () {
      const text = 'আলহামদুলিল্লাহ, সব প্রশংসা আল্লাহর';
      expect(ClipboardStore.selectedPart(text, 0, 5), text.substring(0, 5));
      expect(ClipboardStore.selectedPart(text, -3, 999), text);
      expect(ClipboardStore.selectedPart(text, 10, 4), '');
    });
  });

  testWidgets('preview: তালিকা + details পাশাপাশি', (tester) async {
    // Native channel mock — না হলে _collect() ঝুলে থাকে।
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('lifeos/clipboard'),
      (call) async => switch (call.method) {
        'pollCaptured' => <String>[],
        'accessibilityEnabled' => true,
        _ => true,
      },
    );
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final now = DateTime.now();
    final longEntry = {
      'id': 'preview-long',
      'text':
          'সূরা লুকমানের ১৭ নম্বর আয়াতে লুকমান (আ.) তাঁর পুত্রকে উপদেশ দিয়েছেন: '
          'নামাজ কায়েম করো, সৎকাজের আদেশ দাও, অসৎকাজ থেকে নিষেধ করো এবং '
          'বিপদে ধৈর্য ধরো। নিশ্চয়ই এগুলো দৃঢ় সংকল্পের কাজ।',
      'type': 'text',
      'at': now.toIso8601String(),
      'sensitive': false,
      'pinned': true,
    };
    await tester.runAsync(() async {
      ClipboardStore.add(
        'https://youtube.com/watch?v=luqman17',
        now: now.subtract(const Duration(minutes: 2)),
      );
      ClipboardStore.add(
        '01712-345678',
        now: now.subtract(const Duration(hours: 1)),
      );
      ClipboardStore.add(
        'আপনার OTP কোড 482913 — কাউকে বলবেন না',
        now: now.subtract(const Duration(hours: 2)),
      );
      await Hive.box('clipboard').add(longEntry);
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
        home: Scaffold(
          backgroundColor: const Color(0xFF080B16),
          body: Row(
            children: [
              const Expanded(child: ClipboardInboxScreen()),
              Expanded(child: ClipDetailsScreen(entry: longEntry)),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Smart Clipboard'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/clipboard_preview.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

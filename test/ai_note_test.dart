/// নোট AI + AI পেজ: mock key/transport (আসল key/নেট নয়),
/// token হিসাব, backup-এ key না যাওয়া, ভুল/Banglish/সাজাও, পর্দা।
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/core/sync/auth/token_store.dart';
import 'package:lifeos/core/sync/serialization/backup_serializer.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/screens/ai_settings_screen.dart';
import 'package:lifeos/screens/notes_screen.dart';
import 'package:lifeos/services/ai_enhancer.dart';
import 'package:lifeos/services/ai_key_store.dart';
import 'package:lifeos/services/ai_settings.dart';
import 'package:lifeos/services/note_ai.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

class _MockBackend implements SecureStorageBackend {
  final map = <String, String>{};
  @override
  Future<String?> read(String key) async => map[key];
  @override
  Future<void> write(String key, String value) async => map[key] = value;
  @override
  Future<void> delete(String key) async => map.remove(key);
}

Future<void> _loadFonts() async {
  final loader = FontLoader('HindSiliguri');
  for (final path in [
    'assets/fonts/HindSiliguri-Regular.ttf',
    'assets/fonts/HindSiliguri-Bold.ttf',
  ]) {
    final file = File(path);
    if (file.existsSync()) {
      loader.addFont(
        Future.value(ByteData.sublistView(await file.readAsBytes())),
      );
    }
  }
  await loader.load();
  final icons = File(
    '${Platform.environment['HOME']}/workspace/flutter/bin/cache/'
    'artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(await icons.readAsBytes())));
    await iconLoader.load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _MockBackend backend;
  var mockStatus = 200;
  var mockBody = '';

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('ai_note');
    Hive.init(dir.path);
    for (final box in [
      'settings',
      'learned_fixes',
      'notes_media',
      'note_meta',
      'notes_versions',
      'ai_trees',
    ]) {
      await Hive.openBox(box);
    }
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(NoteAdapter());
    }
    await Hive.openBox<Note>('notes');
    await _loadFonts();
  });

  setUp(() async {
    await Hive.box('settings').clear();
    backend = _MockBackend();
    AiKeyStore.useBackendForTest(backend);
    mockStatus = 200;
    mockBody = jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': 'OK'},
            ],
          },
        },
      ],
      'usageMetadata': {
        'promptTokenCount': 10,
        'candidatesTokenCount': 5,
        'totalTokenCount': 15,
      },
    });
    AiTransport.overrideForTest = (uri, headers, body) async =>
        (mockStatus, mockBody);
  });

  tearDown(() => AiTransport.overrideForTest = null);

  test(
    'key সুরক্ষিত জায়গায়, backup serializer-এ key/usage যায় না',
    () async {
      await AiSettings.setOnlineEnabled(true);
      await AiSettings.setProvider(AiSettings.gemini);
      await AiKeyStore.save(AiSettings.gemini, 'mock-key-abcd1234');
      await AiUsageStore.record(
        AiUsageEntry(
          at: DateTime.now(),
          provider: 'gemini',
          task: 'নোট সাজানো',
          inputTokens: 10,
          outputTokens: 5,
          totalTokens: 15,
        ),
      );
      expect(await AiKeyStore.hasKey(AiSettings.gemini), isTrue);
      expect(AiKeyStore.masked('mock-key-abcd1234'), endsWith('1234'));
      expect(
        Hive.box('settings').values.toString(),
        isNot(contains('mock-key')),
      );

      final snapshot = BackupSerializer(deviceTag: 'test')
          .serialize(boxes: ['settings']);
      expect(snapshot.ok, isTrue);
      final encoded = snapshot.toCanonicalJson();
      expect(encoded, isNot(contains('mock-key')));
      // usage-এর সংখ্যা যায় না (শুধু বাদ-পড়ার issue-তে key-এর নাম থাকে)।
      expect(snapshot.recordCount, 2);
      expect(encoded, contains('ai_provider'));
    },
  );

  test('সংযোগ পরীক্ষা mock: ঠিক key চলবে, ভুল key বাংলায় জানাবে', () async {
    await AiKeyStore.save(AiSettings.gemini, 'mock-key');
    expect(await AiEnhancer.testConnection(AiSettings.gemini), isNull);
    // পরীক্ষার token-ও হিসাবে জমে।
    expect(AiUsageStore.summary('today').totalTokens, 15);
    expect(AiUsageStore.summary('today').byTask['সংযোগ পরীক্ষা'], 15);

    mockStatus = 400;
    mockBody = '{"error":"bad key"}';
    final error = await AiEnhancer.testConnection(AiSettings.gemini);
    expect(error, contains('key ঠিক মনে হচ্ছে না'));

    mockStatus = 429;
    expect(
      await AiEnhancer.testConnection(AiSettings.gemini),
      contains('সীমা শেষ'),
    );
  });

  test('ChatGPT mock: usage হিসাব কাজ অনুযায়ী', () async {
    await AiSettings.setOnlineEnabled(true);
    await AiSettings.setProvider(AiSettings.openai);
    await AiKeyStore.save(AiSettings.openai, 'mock-openai');
    mockBody = jsonEncode({
      'choices': [
        {
          'message': {'content': 'সারাংশ এখানে'},
        },
      ],
      'usage': {
        'prompt_tokens': 100,
        'completion_tokens': 40,
        'total_tokens': 140,
      },
    });
    final r = await AiEnhancer.completeText('s', 'p', task: 'সারাংশ');
    expect(r?.text, 'সারাংশ এখানে');
    final summary = AiUsageStore.summary('month');
    expect(summary.totalTokens, 140);
    expect(summary.byTask['সারাংশ'], 140);
    expect(summary.byProvider['openai'], 140);
  });

  test('key না থাকলে readiness noKey, online বন্ধ থাকলে onlineOff', () async {
    await AiSettings.setOnlineEnabled(true);
    expect(await AiEnhancer.readiness(), AiReadiness.noKey);
    await AiSettings.setOnlineEnabled(false);
    expect(await AiEnhancer.readiness(), AiReadiness.onlineOff);
    await AiSettings.setOnlineEnabled(true);
    await AiKeyStore.save(AiSettings.provider, 'mock');
    expect(await AiEnhancer.readiness(), AiReadiness.ready);
  });

  test('ভুল ধরা offline: বানান + বড় হাতের, বসালে শুধু ওই জায়গা বদলায়', () {
    const text = 'আজকে কুরআন তেলাওয়াত করলাম। shanto কাল যাবো।';
    final issues = NoteAi.checkOffline(text);
    final originals = issues.map((i) => i.original).toList();
    expect(originals, contains('তেলাওয়াত'));
    expect(originals, contains('shanto'));
    expect(originals, contains('যাবো'));
    final issue = issues.firstWhere((i) => i.original == 'তেলাওয়াত');
    expect(
      NoteAi.applyIssue(text, issue, 'তিলাওয়াত'),
      'আজকে কুরআন তিলাওয়াত করলাম। shanto কাল যাবো।',
    );
    // "থাক" বেছে নিলে বদলায় না।
    expect(NoteAi.applyIssue(text, issue, 'তেলাওয়াতই থাক'), text);
  });

  test('Banglish চেনা + offline সাজাও ধরন', () {
    expect(
      NoteAi.looksBanglish('ami kal sokale bazare jabo, tumi ki asba?'),
      isTrue,
    );
    expect(NoteAi.looksBanglish('আমি কাল সকালে বাজারে যাব'), isFalse);
    expect(
      NoteAi.arrangeOffline('চাল\nডাল\nতেল', NoteArrangeStyle.list),
      '- চাল\n- ডাল\n- তেল',
    );
    expect(
      NoteAi.arrangeOffline('বাজারের তালিকা\nচাল', NoteArrangeStyle.beautiful),
      '# বাজারের তালিকা\n- চাল',
    );
    expect(
      NoteAi.arrangeOffline(
        'প্রথম বাক্য। দ্বিতীয় বাক্য। তৃতীয়। চতুর্থ।',
        NoteArrangeStyle.summary,
      ),
      'প্রথম বাক্য। দ্বিতীয় বাক্য। তৃতীয়।',
    );
  });

  testWidgets('AI পর্দা 320dp overflow নয়, key gate বার্তা', (tester) async {
    await tester.runAsync(() async {
      await AiSettings.setOnlineEnabled(true);
      await AiKeyStore.save(AiSettings.gemini, 'mock-key-xyz9');
      await AiUsageStore.record(
        AiUsageEntry(
          at: DateTime.now(),
          provider: 'gemini',
          task: 'নোট সাজানো',
          inputTokens: 100,
          outputTokens: 50,
          totalTokens: 150,
        ),
      );
    });
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('AI সেটিংস'), findsOneWidget);
    expect(find.text('Gemini'), findsOneWidget);
    expect(find.text('ChatGPT'), findsOneWidget);
    expect(find.textContaining('xyz9'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('নোট editor: থামলে ভুলের কার্ড, ঠিক করলে বদলায়', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final colors = const DesignSettings(pack: DesignPack.dot)
        .effectiveColors(AppColors.obsidian);
    final base = AppTheme.build(colors);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: 'HindSiliguri'),
        ),
        home: Scaffold(
          backgroundColor: colors.background,
          body: Align(
            alignment: Alignment.bottomCenter,
            child: noteEditorForPreview(colors, null),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'আজকের নোট');
    await tester.enterText(
      fields.at(1),
      'আজকে সকালে নামাজ পড়ে কুরআন তেলাওয়াত করলাম। কাল বাজারে যাবো।',
    );
    // লেখা থামার পর যাচাই (900ms debounce)।
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.textContaining('ভুল পাওয়া গেছে'), findsOneWidget);
    expect(find.text('তিলাওয়াত'), findsOneWidget);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/note_ai_editor.png'),
    );
    await tester.tap(find.text('ঠিক করুন'));
    await tester.pump(const Duration(milliseconds: 500));
    final content = tester.widget<TextField>(fields.at(1)).controller!.text;
    expect(content, contains('তিলাওয়াত'));
    expect(content, isNot(contains('তেলাওয়াত')));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('golden preview: AI পেজ', (tester) async {
    await tester.runAsync(() async {
      await AiSettings.setOnlineEnabled(true);
      await AiSettings.setProvider(AiSettings.gemini);
      await AiKeyStore.save(AiSettings.gemini, 'mock-key-Ab3x');
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 800));
    await expectLater(
      find.byType(AiSettingsScreen),
      matchesGoldenFile('goldens/ai_settings.png'),
    );
  });
}

Widget _app() {
  final colors = const DesignSettings(pack: DesignPack.dot)
      .effectiveColors(AppColors.obsidian);
  final base = AppTheme.build(colors);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: 'HindSiliguri',
        fontFamilyFallback: const ['Roboto'],
      ),
    ),
    builder: (context, child) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'HindSiliguri'),
      child: child!,
    ),
    home: const AiSettingsScreen(),
  );
}

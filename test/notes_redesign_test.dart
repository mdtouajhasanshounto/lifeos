import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/screens/notes_screen.dart';
import 'package:lifeos/services/note_markup.dart';
import 'package:lifeos/services/note_meta.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/markup_text.dart';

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
    Uri.parse('test/notes_redesign_test.dart'),
  );
  group('markup logic', () {
    test('bold: selection wrap, আবার চাপলে খুলে যায়', () {
      var r = toggleWrap('আমি ভালো আছি', 4, 8, '**', '**');
      expect(r.text, 'আমি **ভালো** আছি');
      r = toggleWrap(r.text, r.start, r.end, '**', '**');
      expect(r.text, 'আমি ভালো আছি');
    });

    test('bold: খালি selection-এ কার্সর মাঝখানে, লিখলেই bold', () {
      const base = 'হ্যালো ';
      final r = toggleWrap(base, base.length, base.length, '**', '**');
      expect(r.text, 'হ্যালো ****');
      expect(r.start, base.length + 2);
      final typed = r.text.replaceRange(r.start, r.start, 'বিশ্ব');
      expect(typed, 'হ্যালো **বিশ্ব**');
      expect(stripMarkup(typed), 'হ্যালো বিশ্ব');
    });

    test('invalid selection (-1) crash করে না', () {
      final r = toggleWrap('abc', -1, -1, '**', '**');
      expect(r.text, 'abc****');
      final l = toggleLinePrefix('abc', -1, -1, LineKind.bullet);
      expect(l.text, '- abc');
    });

    test('bullet/numbered/checklist/heading toggle ও বদল', () {
      var r = toggleLinePrefix('দুধ\nডিম', 0, 7, LineKind.bullet);
      expect(r.text, '- দুধ\n- ডিম');
      r = toggleLinePrefix(r.text, 0, r.text.length, LineKind.numbered);
      expect(r.text, '1. দুধ\n2. ডিম');
      r = toggleLinePrefix(r.text, 0, r.text.length, LineKind.checklist);
      expect(r.text, '☐ দুধ\n☐ ডিম');
      r = toggleLinePrefix(r.text, 0, r.text.length, LineKind.checklist);
      expect(r.text, 'দুধ\nডিম');
      final h = toggleLinePrefix('শিরোনাম', 3, 3, LineKind.heading);
      expect(h.text, '# শিরোনাম');
    });

    test('checklist টিক ও অগ্রগতি', () {
      const text = '☐ দুধ\n☑ ডিম\n- [ ] চাল\n- [x] তেল';
      expect(checklistProgress(text), (total: 4, done: 2));
      expect(toggleCheckLine(text, 0), contains('☑ দুধ'));
      expect(toggleCheckLine(text, 2), contains('- [x] চাল'));
      expect(stripMarkup('- [ ] চাল'), 'চাল');
    });

    test('round-trip: লিখে আবার পড়লে একই', () {
      const text =
          '# বাজার\n**গুরুত্বপূর্ণ** আর *বাঁকা*\n- দুধ\n1. প্রথম\n☐ টিক দাও\n☑ হয়ে গেছে';
      expect(stripMarkup(text), contains('গুরুত্বপূর্ণ আর বাঁকা'));
      expect(checklistProgress(text), (total: 2, done: 1));
    });

    test('তারিখ ভাগ ও খোঁজা', () {
      final now = DateTime(2026, 12, 18, 10);
      expect(noteDayGroup(DateTime(2026, 12, 18, 9), now), 'আজ');
      expect(noteDayGroup(DateTime(2026, 12, 17, 23), now), 'গতকাল');
      expect(noteDayGroup(DateTime(2026, 12, 10), now), 'আগের');
      expect(
        noteMatchesQuery(
          title: 'বাজার',
          plainContent: 'দুধ ডিম',
          tags: ['খাবার'],
          folder: 'ঘর',
          query: 'খাবার',
        ),
        isTrue,
      );
      expect(
        noteMatchesQuery(
          title: 'বাজার',
          plainContent: 'দুধ',
          tags: const [],
          query: 'অন্য',
        ),
        isFalse,
      );
    });
  });

  group('widget', () {
    late Note pinned;
    late Note checklist;

    setUpAll(() async {
      final dir = await Directory.systemTemp.createTemp('notes_redesign');
      Hive.init(dir.path);
      if (!Hive.isAdapterRegistered(1)) {
        Hive.registerAdapter(NoteAdapter());
      }
      await Hive.openBox<Note>('notes');
      for (final box in [
        'notes_media',
        'note_meta',
        'notes_versions',
        'ai_trees',
        'settings',
        'market_items',
        'expenses',
        'debts',
      ]) {
        await Hive.openBox(box);
      }
      final now = DateTime.now();
      pinned = Note(
        id: 'n1',
        title: 'YouTube Shorts আইডিয়া',
        content: '**লুকমান ১৭**-এর পরের ভিডিও\n- স্ক্রিপ্ট\n- থাম্বনেইল',
        category: 'ভিডিও',
        createdAt: now,
        updatedAt: now,
        isPinned: true,
      );
      checklist = Note(
        id: 'n2',
        title: 'বাজারের তালিকা',
        content: '☑ চাল\n☐ ডিম\n☐ দুধ',
        createdAt: now,
        updatedAt: now,
      );
      await Hive.box<Note>('notes').addAll([
        pinned,
        checklist,
        Note(
          id: 'n5',
          title: 'সকালের পরিকল্পনা',
          content: 'ফজরের পর **কুরআন** পড়া\n☐ হাঁটা\n☑ পানি খাওয়া',
          createdAt: now,
          updatedAt: now,
        ),
        Note(
          id: 'n6',
          title: 'ভিডিও স্ক্রিপ্ট',
          content: 'শুরুতে হুক, মাঝে গল্প, শেষে উপদেশ',
          category: 'ভিডিও',
          createdAt: now,
          updatedAt: now,
        ),
        Note(
          id: 'n3',
          title: 'APK শেখা',
          content: 'jadx-এ **MainActivity** পড়া, smali patch',
          createdAt: now.subtract(const Duration(days: 1)),
          updatedAt: now.subtract(const Duration(days: 1)),
        ),
        Note(
          id: 'n4',
          title: 'পুরনো নোট',
          content: 'আগের লেখা',
          createdAt: now.subtract(const Duration(days: 9)),
          updatedAt: now.subtract(const Duration(days: 9)),
        ),
      ]);
      NoteMeta.setTags('n1', ['ভিডিও', 'আইডিয়া']);
      NoteMeta.setColor('n2', 0xFF7EE2B8);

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

    ThemeData theme() {
      final base = AppTheme.build(AppColors.obsidian);
      return base.copyWith(
        textTheme: base.textTheme.apply(
          fontFamily: 'NotoSansBengali',
          fontFamilyFallback: const ['NotoColorEmoji', 'Roboto'],
        ),
      );
    }

    testWidgets('preview: তালিকা + editor পাশাপাশি', (tester) async {
      tester.view.physicalSize = const Size(920, 940);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      Widget panel(String heading, Widget child) => Expanded(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                heading,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      );

      final editorNote = Note(
        id: 'n2',
        title: 'বাজারের তালিকা',
        content: '# আজকের বাজার\n**গুরুত্বপূর্ণ** জিনিস আগে\n- চাল\n- ডিম\n1. প্রথমে বাজার\n2. তারপর ওষুধ\n☑ চাল কেনা হয়েছে\n☐ ডিম বাকি',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme(),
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                panel('📝 নোট তালিকা', const NotesScreen()),
                panel(
                  '✍️ Editor (প্রিভিউ)',
                  Scaffold(
                    backgroundColor: Colors.transparent,
                    body: Align(
                      alignment: Alignment.bottomCenter,
                      child: noteEditorForPreview(
                        AppColors.obsidian,
                        editorNote,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));

      // Editor প্রিভিউতে যাও — bold/list/checklist টিকসহ দেখাবে।
      await tester.tap(find.byIcon(Icons.visibility_rounded));
      await tester.pump(const Duration(milliseconds: 400));

      await expectLater(
        find.byType(Scaffold).first,
        matchesGoldenFile('goldens/notes_preview.png'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('editor: toolbar bold সত্যিই কাজ করে, auto-save হয়', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: noteEditorForPreview(AppColors.obsidian, null),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'পরীক্ষা নোট');
      await tester.enterText(fields.at(1), 'গুরুত্বপূর্ণ কথা');
      await tester.pump();

      // লেখা select করে B চাপো।
      final contentField = tester.widget<TextField>(fields.at(1));
      contentField.controller!.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 10,
      );
      await tester.pump();
      await tester.tap(find.text('B'));
      await tester.pump();
      expect(contentField.controller!.text, contains('**'));

      // Checklist বোতাম।
      await tester.tap(find.byIcon(Icons.checklist_rounded));
      await tester.pump();
      expect(contentField.controller!.text, contains('☐'));

      // Auto-save (800ms) পরে Hive-এ থাকবে।
      await tester.pump(const Duration(milliseconds: 1000));
      final saved = Hive.box<Note>('notes').values
          .where((n) => n.title == 'পরীক্ষা নোট');
      expect(saved, isNotEmpty);
      expect(saved.first.content, contains('**'));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('তালিকা: পিন chip, খোঁজা, ঝটপট নোট', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: const Scaffold(body: NotesScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('YouTube Shorts আইডিয়া'), findsOneWidget);
      expect(find.text('পিন করা'), findsWidgets);

      await tester.tap(find.text('পিন করা').first);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('বাজারের তালিকা'), findsNothing);

      await tester.tap(find.text('সব'));
      await tester.pump(const Duration(milliseconds: 400));

      // ঝটপট নোট।
      final quick = find.byType(TextField).last;
      await tester.enterText(quick, 'ঝটপট আইডিয়া');
      await tester.tap(find.byIcon(Icons.add_rounded).last);
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        Hive.box<Note>('notes').values.any((n) => n.title == 'ঝটপট আইডিয়া'),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}

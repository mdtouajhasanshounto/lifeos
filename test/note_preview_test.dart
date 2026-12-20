import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/screens/notes_screen.dart';
import 'package:lifeos/services/note_meta.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';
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

Widget _app(AppColors colors, Widget home) {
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

AppColors _notebook() =>
    const DesignSettings(pack: DesignPack.notebook)
        .effectiveColors(AppColors.themes[0]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('note_preview');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(NoteAdapter());
    await Hive.openBox<Note>('notes');
    for (final box in [
      'settings',
      'notes_media',
      'note_meta',
      'notes_versions',
      'ai_trees',
      'market_items',
      'expenses',
      'debts',
    ]) {
      await Hive.openBox(box);
    }
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('BalooDa2', ['assets/fonts/BalooDa2.ttf']);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    // Fixture গুলো setUpAll-এ (আসল async) — testWidgets-এর fake-async
    // zone-এ Hive IO await করলে আটকে যায়।
    Future<void> fixture(
      String id,
      String title,
      String content, {
      String? category,
    }) async {
      final now = DateTime.now();
      await Hive.box<Note>('notes').add(
        Note(
          id: id,
          title: title,
          content: content,
          category: category,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }

    await fixture(
      'p1',
      'আগামী সপ্তাহের পরিকল্পনা',
      'শনিবার **বাজার** করা\n- স্ক্রিপ্ট শেষ করা\nযোগাযোগ: 01712345678\nhttps://example.com/page',
      category: 'পরিকল্পনা',
    );
    await fixture('p2', 'শিরোনাম', '☐ ডিম\n☑ চাল');
    await fixture('p3', 'বাজারের তালিকা', '☐ ডিম\n☑ চাল\n☐ দুধ\n☑ তেল');
    YoutubeScriptNotes.addScript(title: 'লুকমান ১৭', content: 'script লেখা');
    YoutubeScriptNotes.addScript(title: 'কাহফ ১০', content: 'আরেকটা');
    await fixture(
      'g1',
      'আগামী সপ্তাহের পরিকল্পনা',
      'শনিবার **বাজার** আর ওষুধ আনা।\n'
          '- স্ক্রিপ্ট শেষ করা\n'
          '- থাম্বনেইল বানানো\n'
          'যোগাযোগ: 01712345678\n'
          'লিংক: https://example.com/video',
      category: 'পরিকল্পনা',
    );
    NoteMeta.setTags('g1', ['কাজ']);
    await fixture(
      'g2',
      'বাজারের তালিকা',
      '☐ ডিম ১ ডজন\n☐ দুধ ১ লিটার\n☐ পেঁয়াজ ২ কেজি\n'
          '☐ আলু ৩ কেজি\n☐ মরিচ\n☑ চাল ৫ কেজি\n☑ তেল\n☑ লবণ',
    );
    await fixture(
      'g3',
      'লম্বা শিরোনামের নোট যাতে দুই লাইনে যায়',
      '☐ একটা লম্বা checklist item যাতে লেখা মুড়িয়ে পরের লাইনে যায়\n'
          '☑ শেষ item\nসাধারণ লেখা https://example.com/very/long/path',
      category: 'পরিকল্পনা',
    );
  });

  Note noteById(String id) =>
      Hive.box<Note>('notes').values.firstWhere((n) => n.id == id);

  Future<void> pumpPhone(WidgetTester tester, Widget app) async {
    tester.view.physicalSize = const Size(720, 1560);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app);
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Route/sheet transition এক pump-এ শেষ হয় না, কয়েক frame লাগে।
  Future<void> pumpFrames(WidgetTester tester) async {
    await pumpFrames(tester);
  }

  test('সব copy-র লেখা: markup বাদ, checklist চিহ্ন থাকে', () {
    final text = plainNoteText(
      'বাজারের তালিকা',
      '# আজ\n**গুরুত্বপূর্ণ** জিনিস\n☐ ডিম\n- [x] চাল\n- দুধ',
    );
    expect(text, contains('বাজারের তালিকা'));
    expect(text, contains('গুরুত্বপূর্ণ জিনিস'));
    expect(text, contains('☐ ডিম'));
    expect(text, contains('☑ চাল'));
    expect(text, contains('- দুধ'));
    expect(text, isNot(contains('**')));
  });

  testWidgets('তালিকা থেকে চাপ দিলে আগে preview, Edit সেখান থেকে', (
    tester,
  ) async {
    await pumpPhone(tester, _app(_notebook(), const NotesScreen()));
    final card = find
        .ancestor(
          of: find.text('আগামী সপ্তাহের পরিকল্পনা').first,
          matching: find.byType(Dismissible),
        )
        .first;
    final cardInk = find.descendant(of: card, matching: find.byType(InkWell));
    await tester.tap(cardInk.first);
    await pumpFrames(tester);

    expect(find.byType(NotePreviewPage), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('সব copy'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Pin'), findsOneWidget);
    // লেখা selectable (অংশ copy করা যায়)।
    expect(find.byType(SelectableText), findsWidgets);

    // Edit চাপলে editor sheet খোলে।
    await tester.tap(find.text('Edit'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(TextField), findsWidgets);
  });

  testWidgets('সব copy পুরো নোট clipboard-এ যায়', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final note = noteById('p2');
    await pumpPhone(
      tester,
      _app(_notebook(), NotePreviewPage(noteId: note.id)),
    );
    await tester.tap(find.text('সব copy'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(copied, contains('শিরোনাম'));
    expect(copied, contains('☐ ডিম'));
    expect(copied, contains('☑ চাল'));
    expect(find.text('পুরো নোট copy হয়েছে'), findsOneWidget);
  });

  testWidgets('checklist: tick নিচে যায়, uncheck ওপরে ফেরে, গোটানো যায়', (
    tester,
  ) async {
    final note = noteById('p3');
    await pumpPhone(
      tester,
      _app(_notebook(), NotePreviewPage(noteId: note.id)),
    );

    // অগ্রগতি কার্ড ও শেষ অংশ।
    expect(find.textContaining('শেষ হয়েছে · বাকি'), findsOneWidget);
    expect(find.textContaining('শেষ হয়েছে ('), findsOneWidget);
    // বাকি item ওপরে, শেষগুলো নিচে।
    final dimY = tester.getTopLeft(find.text('ডিম')).dy;
    final chalY = tester.getTopLeft(find.text('চাল')).dy;
    expect(dimY, lessThan(chalY));

    // ডিমে tick → নিচে শেষ অংশে, Hive-এ save।
    await tester.tap(find.byIcon(Icons.check_box_outline_blank_rounded).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(note.content, contains('☑ ডিম'));
    final saved = Hive.box<Note>('notes').values
        .firstWhere((n) => n.id == 'p3');
    expect(saved.content, contains('☑ ডিম'));
    expect(
      tester.getTopLeft(find.text('ডিম')).dy,
      greaterThan(tester.getTopLeft(find.textContaining('শেষ হয়েছে (')).dy),
    );

    // শেষ অংশ গোটালে item লুকায়, আবার খুললে দেখায়।
    await tester.tap(find.textContaining('শেষ হয়েছে ('));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ডিম'), findsNothing);
    await tester.tap(find.textContaining('শেষ হয়েছে ('));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ডিম'), findsOneWidget);

    // Uncheck → আবার ওপরে বাকি অংশে।
    final dimBox = find.ancestor(
      of: find.text('ডিম'),
      matching: find.byType(Row),
    );
    await tester.tap(
      find.descendant(
        of: dimBox.first,
        matching: find.byIcon(Icons.check_box_rounded),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(note.content, contains('☐ ডিম'));
    expect(
      tester.getTopLeft(find.text('ডিম')).dy,
      lessThan(tester.getTopLeft(find.textContaining('শেষ হয়েছে (')).dy),
    );
  });

  testWidgets('YouTube Script: preview খোলে, serial/tick আচরণ অক্ষত', (
    tester,
  ) async {
    final a = Hive.box<Note>('notes').values
        .firstWhere((n) => n.title == 'লুকমান ১৭');
    await pumpPhone(tester, _app(_notebook(), const NotesScreen()));
    await tester.tap(find.text('ফোল্ডার'));
    await tester.pump(const Duration(milliseconds: 400));
    final chip = find.text(YoutubeScriptNotes.folderName);
    await tester.ensureVisible(chip.first);
    await tester.tap(chip.first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('মোট'), findsWidgets);

    // Script-এ চাপ → preview, serial chip দেখায়।
    await tester.tap(find.text('লুকমান ১৭'));
    await pumpFrames(tester);
    expect(find.byType(NotePreviewPage), findsOneWidget);
    expect(find.textContaining('Serial'), findsOneWidget);
    expect(YoutubeScriptNotes.serialOf(a.id), 1);
    expect(YoutubeScriptNotes.isDone(a.id), isFalse);

    // ফিরে গিয়ে tick দিলে আগের মতোই শেষ চিহ্ন, serial জায়গা বদলায় না।
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await pumpFrames(tester);
    await tester.tap(find.byTooltip('শেষ — tick দাও').first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(YoutubeScriptNotes.isDone(a.id), isTrue);
    expect(
      tester.getTopLeft(find.text('লুকমান ১৭')).dy,
      lessThan(tester.getTopLeft(find.text('কাহফ ১০')).dy),
    );
  });

  testWidgets('preview: নোট পেজ (খাতা pack)', (tester) async {
    final note = noteById('g1');
    Hive.box('settings').put('design_pack', 'notebook');
    await pumpPhone(
      tester,
      _app(_notebook(), NotePreviewPage(noteId: note.id)),
    );
    await expectLater(
      find.byType(NotePreviewPage),
      matchesGoldenFile('goldens/note_preview_page.png'),
    );
  });

  testWidgets('preview: checklist পেজ (Glass pack)', (tester) async {
    final note = noteById('g2');
    Hive.box('settings').put('design_pack', 'glass');
    await pumpPhone(
      tester,
      _app(AppColors.themes[0], NotePreviewPage(noteId: note.id)),
    );
    await expectLater(
      find.byType(NotePreviewPage),
      matchesGoldenFile('goldens/note_preview_checklist.png'),
    );
  });

  testWidgets('ছোট পর্দায় overflow নয়', (tester) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final note = noteById('g3');
    await tester.pumpWidget(
      _app(_notebook(), NotePreviewPage(noteId: note.id)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  });
}

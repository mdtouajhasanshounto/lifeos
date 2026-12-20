import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/screens/deen/salah_screen.dart';
import 'package:lifeos/screens/deen/tasbih_screen.dart';
import 'package:lifeos/screens/notes_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/note_meta.dart';
import 'package:lifeos/services/tasbih_store.dart';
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

AppColors _notebook() => const DesignSettings(
  pack: DesignPack.notebook,
).effectiveColors(AppColors.themes[0]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('fix_dec19');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(NoteAdapter());
    await Hive.openBox<Note>('notes');
    for (final box in [
      'settings',
      'deen_settings',
      'salah_log',
      'amal_log',
      'tasbih_session',
      'deen_meta',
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
    DeenStore.savePlaceName('মাগুরা');
    await Hive.box('settings').put('design_pack', 'notebook');
    TasbihStore.saveSettings({'theme': 3});
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('BalooDa2', ['assets/fonts/BalooDa2.ttf']);
  });

  test('YouTube Script: serial, tick, সাজানো', () async {
    await Hive.box<Note>('notes').clear();
    await Hive.box('note_meta').clear();
    final a = YoutubeScriptNotes.addScript(title: 'কাহফ ১০', content: 'script ১');
    final b = YoutubeScriptNotes.addScript(title: 'লুকমান ১৭', content: 'script ২');
    expect(YoutubeScriptNotes.serialOf(a.id), 1);
    expect(YoutubeScriptNotes.serialOf(b.id), 2);
    expect(a.category, YoutubeScriptNotes.folderName);
    YoutubeScriptNotes.setDone(a.id, true);
    expect(YoutubeScriptNotes.isDone(a.id), isTrue);
    YoutubeScriptNotes.setDone(a.id, false);
    expect(YoutubeScriptNotes.isDone(a.id), isFalse);
    YoutubeScriptNotes.setDone(a.id, true);
    final sorted = YoutubeScriptNotes.sorted(Hive.box<Note>('notes').values);
    expect(sorted.map((n) => n.title), ['কাহফ ১০', 'লুকমান ১৭']);
    // হাতে লেখা note folder-এ এলে পরের serial পায়।
    final manual = Note(
      id: 'manual-1',
      title: 'হাতে লেখা',
      content: 'x',
      category: YoutubeScriptNotes.folderName,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await Hive.box<Note>('notes').add(manual);
    YoutubeScriptNotes.ensureSerial(manual);
    expect(YoutubeScriptNotes.serialOf(manual.id), 3);
  });

  test('খাতা pack accent কাগজে পড়া যায় এমন গাঢ়', () {
    final c = _notebook();
    expect(c.glow.computeLuminance(), lessThan(0.35));
    expect(c.textPrimary.computeLuminance(), lessThan(0.1));
  });

  Future<void> pumpPhone(WidgetTester tester, Widget app) async {
    tester.view.physicalSize = const Size(720, 1560);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app);
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('preview: তাসবিহ তালিকা খাতা pack', (tester) async {
    await pumpPhone(tester, _app(_notebook(), const TasbihScreen()));
    await tester.tap(find.byIcon(Icons.list_rounded));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('আলহামদুলিল্লাহ'), findsWidgets);
    await expectLater(
      find.byType(TasbihScreen),
      matchesGoldenFile('goldens/fix_dec19_tasbih_notebook.png'),
    );
  });

  testWidgets('preview: তাসবিহ গণনা Glass pack', (tester) async {
    await pumpPhone(
      tester,
      _app(AppColors.themes[0], const TasbihScreen()),
    );
    await expectLater(
      find.byType(TasbihScreen),
      matchesGoldenFile('goldens/fix_dec19_tasbih_glass.png'),
    );
  });

  testWidgets('preview: নামাজ arc খাতা pack', (tester) async {
    await pumpPhone(tester, _app(_notebook(), const SalahScreen()));
    final arc = tester.getRect(find.byKey(const Key('prayer-arc')));
    expect(arc.width, arc.height);
    await expectLater(
      find.byType(SalahScreen),
      matchesGoldenFile('goldens/fix_dec19_salah_notebook.png'),
    );
  });

  testWidgets('preview: YouTube Script folder', (tester) async {
    await pumpPhone(tester, _app(_notebook(), const NotesScreen()));
    await tester.tap(find.text('ফোল্ডার'));
    await tester.pump(const Duration(milliseconds: 400));
    final chip = find.text(YoutubeScriptNotes.folderName);
    await tester.ensureVisible(chip.first);
    await tester.tap(chip.first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('মোট'), findsWidgets);
    expect(find.text('কাহফ ১০'), findsWidgets);
    await expectLater(
      find.byType(NotesScreen),
      matchesGoldenFile('goldens/fix_dec19_youtube_script.png'),
    );
  });
}

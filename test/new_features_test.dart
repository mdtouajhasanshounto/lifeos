import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/serialization/modules/life_tools.dart';
import 'package:lifeos/features/life_tools/global_search.dart';
import 'package:lifeos/features/life_tools/life_tools_hub.dart';
import 'package:lifeos/features/life_tools/life_tools_screens.dart';
import 'package:lifeos/features/life_tools/life_tools_screens2.dart';
import 'package:lifeos/features/life_tools/life_tools_store.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/theme/app_theme.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// Countdown-এর মিনিট প্রতি রানে বদলায়, তাই সামান্য pixel পার্থক্য মাফ।
class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent <= 0.02) return true;
    if (!result.passed) {
      throw FlutterError(await generateFailureOutput(result, golden, basedir));
    }
    return result.passed;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/new_features_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('new_features');
    Hive.init(dir.path);
    Hive.registerAdapter(TaskAdapter());
    Hive.registerAdapter(NoteAdapter());
    Hive.registerAdapter(ExpenseAdapter());
    await Hive.openBox<Task>('tasks');
    await Hive.openBox<Note>('notes');
    await Hive.openBox<Expense>('expenses');
    for (final box in [
      'settings',
      'deen_settings',
      'salah_log',
      'amal_log',
      'amal_routines',
      'tasbih_session',
      'deen_meta',
      'clipboard',
      'collection_items',
      LifeTools.boxName,
    ]) {
      await Hive.openBox(box);
    }
    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
  });

  test('সঞ্চয় হিসাব: অগ্রগতি ও প্রতিদিন কত লাগবে', () {
    expect(SavingsMath.progress(250, 1000), 0.25);
    expect(SavingsMath.progress(2000, 1000), 1);
    final need = SavingsMath.needed(
      saved: 400,
      target: 1000,
      deadline: DateTime(2026, 1, 31),
      now: DateTime(2026, 1, 1),
    );
    expect(need.daysLeft, 30);
    expect(need.perDay, closeTo(20, 0.001));
    expect(need.perMonth, closeTo(600, 0.001));
    // মেয়াদ পেরিয়ে গেলে বাকি পুরোটাই এখন লাগবে।
    final late = SavingsMath.needed(
      saved: 0,
      target: 500,
      deadline: DateTime(2025, 12, 1),
      now: DateTime(2026, 1, 1),
    );
    expect(late.perDay, 500);
  });

  test('কাজা হিসাব: মোট ও শেষ হতে কত দিন', () {
    final counts = {'fajr': 10, 'dhuhr': 10, 'asr': 5, 'witr': 10};
    expect(QazaMath.total(counts), 35);
    expect(QazaMath.daysToFinish(35, 5), 7);
    expect(QazaMath.daysToFinish(0, 5), 0);
    expect(QazaMath.total({'fajr': -3}), 0);
  });

  test('reminder সময়: পরের দৈনিক, জন্মদিন, নবায়ন, ওষুধ', () {
    final now = DateTime(2026, 12, 18, 10, 30);
    expect(ReminderMath.nextDaily(9, 0, now: now), DateTime(2026, 12, 19, 9));
    expect(ReminderMath.nextDaily(21, 0, now: now), DateTime(2026, 12, 18, 21));
    final birthday = ReminderMath.nextBirthday(12, 25, now: now);
    expect(birthday.daysLeft, 7);
    final passed = ReminderMath.nextBirthday(1, 5, now: now);
    expect(passed.date, DateTime(2027, 1, 5));
    // অধিবর্ষের ২৯ ফেব্রুয়ারি সাধারণ বছরে ২৮-এ।
    final leap = ReminderMath.nextBirthday(2, 29, now: DateTime(2026, 1, 1));
    expect(leap.date, DateTime(2026, 2, 28));

    expect(
      ReminderMath.nextRenewal(DateTime(2026, 11, 20), 'monthly', now: now),
      DateTime(2026, 12, 20),
    );
    expect(
      ReminderMath.nextRenewal(DateTime(2025, 12, 1), 'yearly', now: now),
      DateTime(2027, 12, 1),
    );
    expect(ReminderMath.monthlyCost(1200, 'yearly'), 100);
    expect(
      ReminderMath.nextMedicineTime(['08:00', '21:00'], now: now),
      DateTime(2026, 12, 18, 21),
    );
  });

  test('PIN hash ও lockout', () {
    final salt = PinHash.makeSalt();
    final hash = PinHash.hash('1234', salt);
    expect(hash, isNot(contains('1234')));
    expect(PinHash.verify('1234', salt, hash), isTrue);
    expect(PinHash.verify('9999', salt, hash), isFalse);
    expect(PinHash.lockoutSeconds(2), 0);
    expect(PinHash.lockoutSeconds(3), 15);
    expect(PinHash.lockoutSeconds(10), 300);
  });

  test('global search: নোট, কাজ, হিসাব, collection একসঙ্গে', () async {
    await Hive.box<Note>('notes').clear();
    await Hive.box<Task>('tasks').clear();
    await Hive.box<Expense>('expenses').clear();
    await Hive.box('collection_items').clear();
    final now = DateTime.now();
    await Hive.box<Note>('notes').add(
      Note(
        id: 'n1',
        title: 'বাজারের তালিকা',
        content: 'চাল, ডিম, দুধ',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await Hive.box<Task>('tasks')
        .add(Task(id: 't1', title: 'বাজার করা', createdAt: now));
    await Hive.box<Expense>('expenses').add(
      Expense(
        id: 'e1',
        title: 'বাজার খরচ',
        amount: 500,
        category: 'food',
        date: now,
      ),
    );
    await Hive.box('collection_items')
        .add({'id': 'c1', 'title': 'বাজার নিয়ে বই', 'subtitle': 'বই'});

    final hits = GlobalSearch.searchLocal('বাজার');
    expect(hits.map((h) => h.kind).toSet(), {
      SearchKind.note,
      SearchKind.task,
      SearchKind.expense,
      SearchKind.collection,
    });
    // title-এর শুরুতে মিল সবার আগে।
    expect(hits.first.score, 100);
    expect(GlobalSearch.searchLocal('কিছুইনেই'), isEmpty);
    expect(GlobalSearch.scoreOf('তালিকা বাজার', 'বাজারের তালিকা'), 30);
  });

  test('sync allowlist: গোপন জিনিস যায় না, বাকি যায়', () {
    final spec = lifeToolsSpecs.single;
    expect(ModuleRegistry.specOf('life_tools'), isNotNull);
    for (final secret in [
      'vault_docs',
      'vault_lock',
      'emergency',
      'app_lock',
    ]) {
      final outcome = spec.encoder(secret, [
        {'title': 'গোপন'},
      ]);
      expect(outcome, isA<RecordExcluded>(), reason: secret);
    }
    final ok = spec.encoder('savings_goals', [
      {'name': 'ফোন', 'target': 1000},
    ]);
    expect(ok, isA<RecordDraft>());
  });

  testWidgets('preview: জীবনের tools + সঞ্চয় + কাজা', (tester) async {
    await tester.runAsync(() async {
      await LifeTools.saveList('medicines', [
        {
          'id': 'm1',
          'name': 'নাপা',
          'dose': '১টা, খাবারের পর',
          'times': ['08:00', '21:00'],
          'enabled': true,
          'taken': <String, dynamic>{},
        },
      ]);
      await LifeTools.saveMap('water', {
        'goal': 8,
        'reminder': true,
        'log': {LifeTools.dayKey(DateTime.now()): 5},
      });
      await LifeTools.saveList('savings_goals', [
        {
          'id': 'g1',
          'name': 'নতুন ফোন',
          'target': 30000,
          'saved': 12000,
          'deadline': DateTime.now()
              .add(const Duration(days: 90))
              .toIso8601String(),
          'deposits': <dynamic>[],
        },
      ]);
      await LifeTools.saveMap('qaza', {
        'fajr': 12,
        'dhuhr': 12,
        'asr': 8,
        'maghrib': 5,
        'isha': 12,
        'witr': 12,
      });
      await LifeTools.saveList('subscriptions', [
        {
          'id': 's1',
          'name': 'YouTube Premium',
          'amount': 239,
          'cycle': 'monthly',
          'lastRenewal': DateTime.now().toIso8601String(),
          'enabled': true,
        },
      ]);
    });

    tester.view.physicalSize = const Size(1320, 920);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final theme = AppTheme.build(
      AppColors.obsidian,
      titleFont: 'HindSiliguri',
      bodyFont: 'HindSiliguri',
    );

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
                borderRadius: BorderRadius.circular(12),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Scaffold(
          backgroundColor: const Color(0xFF20242E),
          body: Row(
            children: [
              panel('জীবনের tools', const LifeToolsHubScreen()),
              panel('সঞ্চয়ের লক্ষ্য', const SavingsScreen()),
              panel('কাজা নামাজ', const QazaScreen()),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));
    await expectLater(
      find.byType(Scaffold).first,
      matchesGoldenFile('goldens/new_features_preview.png'),
    );
  });
}

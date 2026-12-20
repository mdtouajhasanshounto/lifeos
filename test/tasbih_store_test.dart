import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/tasbih_store.dart';

void main() {
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('tasbih_test');
    Hive.init(dir.path);
    await Hive.openBox('tasbih_session');
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() async {
    await Hive.box('tasbih_session').clear();
  });

  test('migration keeps old current and runs', () {
    final box = Hive.box('tasbih_session');
    box.put('current', {
      'name': 'ইস্তিগফার',
      'arabic': 'أَسْتَغْفِرُ اللَّهَ',
      'target': 100,
      'count': 42,
    });
    box.put('runs', [
      {
        'name': 'সুবহানাল্লাহ',
        'count': 33,
        'target': 33,
        'ts': DateTime.now().toIso8601String(),
      },
    ]);
    final counters = TasbihStore.counters();
    expect(counters.first.name, 'ইস্তিগফার');
    expect(counters.first.count, 42);
    expect(counters.length, greaterThanOrEqualTo(5));
    expect(TasbihStore.history().single.total, 33);
    // Idempotent.
    expect(TasbihStore.counters().length, counters.length);
  });

  test('recordCount feeds analytics and waqt tag', () {
    final counter = TasbihStore.counters().first..waqtTag = 'ফজর';
    TasbihStore.recordCount(counter, 33);
    TasbihStore.recordCount(counter, -1);
    final now = DateTime.now();
    expect(TasbihStore.totalBetween(now, now), 32);
    expect(TasbihStore.byName(now, now)[counter.name], 32);
    expect(TasbihStore.history().single.waqtTag, 'ফজর');
    expect(TasbihStore.streaks().current, 1);
  });

  test('settings round-trip', () {
    TasbihStore.saveSettings({'layout': 'beads', 'theme': 3});
    expect(TasbihStore.layout, 'beads');
    expect(TasbihStore.themeIndex, 3);
  });
}

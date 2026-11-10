import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/collection_studio/screens/collection_studio_screen.dart';

import 'collection_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Collection Studio opens without lifecycle setState errors', (
    tester,
  ) async {
    final harness = CollectionTestHarness();
    addTearDown(harness.tearDown);
    debugPrint('harness: setUp start');
    await harness.setUp();
    debugPrint('harness: setUp done');

    await tester.pumpWidget(
      const MaterialApp(home: CollectionStudioScreen()),
    );
    debugPrint('pumpWidget done');
    await tester.pump();
    debugPrint('first pump done');

    // The store future touches Hive's real I/O, so give the event loop a
    // window outside the fake-async frame pump.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }

    // A Future-returning setState callback would surface here as a
    // framework exception while the store future resolves.
    expect(tester.takeException(), isNull);
    expect(find.byType(CollectionStudioScreen), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}

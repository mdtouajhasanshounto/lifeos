import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/conflict/conflict_resolver.dart';
import 'package:lifeos/core/sync/ui/conflict_center_screen.dart';
import 'package:lifeos/theme/app_theme.dart';

class FakeConflictPort implements ConflictActionPort {
  final List<({String id, ConflictAction action})> calls =
      <({String id, ConflictAction action})>[];

  @override
  Future<void> submit(String conflictId, ConflictAction action) async {
    calls.add((id: conflictId, action: action));
  }
}

ConflictCenterItem item({
  String id = 'conflict-1',
  String reason = 'same-field',
  String state = 'open',
  bool requiresDetach = false,
  String? copyId,
}) => ConflictCenterItem(
  conflictId: id,
  box: 'notes',
  module: 'notes',
  canonicalId: 'rec-1',
  reason: reason,
  state: state,
  localHash: 'sha-local',
  remoteHash: 'sha-remote',
  baseHash: 'sha-base',
  localDeviceTag: 'A',
  remoteDeviceTag: 'B',
  createdAt: '2026-11-30T09:40:00.000Z',
  changedFields: const <String>['title', 'tags'],
  copyId: copyId,
  requiresDetach: requiresDetach,
);

Widget _app(Widget home) =>
    MaterialApp(theme: AppTheme.build(AppColors.glass), home: home);

void main() {
  testWidgets('renders typed conflict data and routes actions to the port', (
    tester,
  ) async {
    final port = FakeConflictPort();

    await tester.pumpWidget(
      _app(
        ConflictCenterScreen(
          items: <ConflictCenterItem>[item(copyId: 'copy-1')],
          port: port,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('দ্বন্দ্ব কেন্দ্র'), findsOneWidget);
    expect(find.textContaining('notes · same-field'), findsOneWidget);
    expect(find.text('অবস্থা'), findsOneWidget);
    expect(find.text('open'), findsOneWidget);
    expect(find.text('বদলানো ক্ষেত্র'), findsOneWidget);
    expect(find.text('title, tags'), findsOneWidget);
    expect(find.text('এই ফোনেরটা রাখুন'), findsOneWidget);
    expect(find.text('ব্যাকআপেরটা রাখুন'), findsOneWidget);
    expect(find.text('দুটোই রাখুন'), findsOneWidget);
    expect(find.text('সম্পাদনা করে সংরক্ষণ'), findsOneWidget);

    await tester.ensureVisible(find.text('দুটোই রাখুন'));
    await tester.tap(find.text('দুটোই রাখুন'));
    await tester.pumpAndSettle();
    expect(port.calls, hasLength(1));
    expect(port.calls.single.id, 'conflict-1');
    expect(port.calls.single.action, ConflictAction.keepBoth);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detach-only conflicts expose no resolution shortcuts', (
    tester,
  ) async {
    final port = FakeConflictPort();

    await tester.pumpWidget(
      _app(
        ConflictCenterScreen(
          items: <ConflictCenterItem>[
            item(
              id: 'conflict-2',
              state: 'merge_pending',
              requiresDetach: true,
            ),
          ],
          port: port,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('আলাদা করুন'), findsOneWidget);
    expect(find.text('এই ফোনেরটা রাখুন'), findsNothing);
    expect(find.textContaining('১টি আলাদা করা দরকার'), findsOneWidget);

    await tester.tap(find.text('আলাদা করুন'));
    await tester.pumpAndSettle();
    expect(port.calls.single.action, ConflictAction.detach);
  });

  testWidgets('empty state is safe and secret-free', (tester) async {
    await tester.pumpWidget(
      _app(
        ConflictCenterScreen(
          items: const <ConflictCenterItem>[],
          port: FakeConflictPort(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('কোনো খোলা দ্বন্দ্ব নেই।'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_button.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_tokens.dart';
import 'package:lifeos/core/sync/ui/sync_setup_screen.dart';
import 'package:lifeos/core/sync/wiring/sync_setup_controller.dart';

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

final NebulaPerfConfig _testConfig = const NebulaPerfConfig.lowEnd().copyWith(
  enableHaptics: false,
);

/// Invokes the button callback directly so the test does not depend on a
/// scroll position inside the NEBULA page shell.
Future<void> invokeButton(WidgetTester tester, Finder finder) async {
  final button = tester.widget<NebulaMagneticButton>(finder);
  button.onPressed?.call();
  await tester.pumpAndSettle();
}

Future<void> toggleCheckbox(WidgetTester tester, Finder finder) async {
  final tile = tester.widget<CheckboxListTile>(finder);
  tile.onChanged?.call(true);
  await tester.pumpAndSettle();
}

Widget _wrap({
  required Future<void> Function(SyncSetupInput input) onSubmit,
  required VoidCallback onPreview,
}) => MaterialApp(
  home: SyncSetupScreen(
    onSubmit: onSubmit,
    onPreview: onPreview,
    config: _testConfig,
  ),
);

void main() {
  testWidgets('renders onboarding fields and routes preview separately', (
    tester,
  ) async {
    var previewCalls = 0;
    await tester.pumpWidget(
      _wrap(onSubmit: (_) async {}, onPreview: () => previewCalls++),
    );

    expect(find.text('Set up Backup & Sync'), findsOneWidget);
    expect(_field('Owner'), findsOneWidget);
    expect(_field('Repository'), findsOneWidget);
    expect(_field('Passphrase'), findsOneWidget);
    expect(_field('Confirm passphrase'), findsOneWidget);
    expect(_field('Personal access token'), findsOneWidget);

    await invokeButton(
      tester,
      find.widgetWithText(NebulaMagneticButton, 'Preview instead'),
    );
    await tester.pump();
    expect(previewCalls, 1);
  });

  testWidgets('missing repo or acknowledgement shows safe error codes', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(onSubmit: (_) async {}, onPreview: () {}));

    await invokeButton(
      tester,
      find.widgetWithText(NebulaMagneticButton, 'Set up & enable'),
    );
    await tester.pump();
    expect(find.text('setup_repo_required'), findsOneWidget);

    await tester.enterText(_field('Owner'), 'lifeos-user');
    await tester.enterText(_field('Repository'), 'lifeos-backup');
    await invokeButton(
      tester,
      find.widgetWithText(NebulaMagneticButton, 'Set up & enable'),
    );
    await tester.pump();
    expect(find.text('setup_confirmation_required'), findsOneWidget);
  });

  testWidgets('submits typed values and clears secret buffers', (tester) async {
    SyncSetupInput? captured;
    await tester.pumpWidget(
      _wrap(
        onSubmit: (input) async {
          captured = input;
        },
        onPreview: () {},
      ),
    );

    await tester.enterText(_field('Owner'), 'lifeos-user');
    await tester.enterText(_field('Repository'), 'lifeos-backup');
    await tester.enterText(_field('Branch'), 'main');
    await tester.enterText(
      _field('Passphrase'),
      'correct horse battery staple',
    );
    await tester.enterText(
      _field('Confirm passphrase'),
      'correct horse battery staple',
    );
    await tester.enterText(
      _field('Personal access token'),
      'fixture_pat_value',
    );
    await toggleCheckbox(tester, find.byType(CheckboxListTile));
    await tester.pump();
    await invokeButton(
      tester,
      find.widgetWithText(NebulaMagneticButton, 'Set up & enable'),
    );
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.owner, 'lifeos-user');
    expect(captured!.repo, 'lifeos-backup');
    expect(captured!.branch, 'main');
    expect(captured!.passphrase, 'correct horse battery staple');
    expect(captured!.pat, 'fixture_pat_value');
    expect(captured!.toString(), isNot(contains('fixture_pat_value')));

    final passField = tester.widget<TextField>(_field('Passphrase'));
    final patField = tester.widget<TextField>(_field('Personal access token'));
    expect(passField.controller!.text, isEmpty);
    expect(patField.controller!.text, isEmpty);
  });

  testWidgets('shows only the typed error code, never a raw exception', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        onSubmit: (_) async => throw const SyncException(
          'setup_keyring_rejected',
          'a secret-bearing message that must not be rendered',
        ),
        onPreview: () {},
      ),
    );

    await tester.enterText(_field('Owner'), 'lifeos-user');
    await tester.enterText(_field('Repository'), 'lifeos-backup');
    await toggleCheckbox(tester, find.byType(CheckboxListTile));
    await tester.pump();
    await invokeButton(
      tester,
      find.widgetWithText(NebulaMagneticButton, 'Set up & enable'),
    );
    await tester.pumpAndSettle();

    expect(find.text('setup_keyring_rejected'), findsOneWidget);
    expect(
      find.text('a secret-bearing message that must not be rendered'),
      findsNothing,
    );
  });
}

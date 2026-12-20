import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/security/kdf_profiles.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/ui/sync_setup_screen.dart';
import 'package:lifeos/core/sync/ui/sync_theme_ui.dart';
import 'package:lifeos/core/sync/wiring/sync_messages_bn.dart';
import 'package:lifeos/core/sync/wiring/sync_setup_controller.dart';
import 'package:lifeos/theme/app_theme.dart';

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

/// Invokes the button callback directly so the test does not depend on a
/// scroll position inside the page shell.
Future<void> invokeButton(WidgetTester tester, Finder finder) async {
  final button = tester.widget<SyncButton>(finder);
  button.onPressed?.call();
  await tester.pumpAndSettle();
}

Future<void> toggleCheckbox(WidgetTester tester, Finder finder) async {
  final row = tester.widget<SyncCheckRow>(finder);
  row.onChanged?.call(true);
  await tester.pumpAndSettle();
}

Future<void> toggleSwitch(WidgetTester tester, Finder finder) async {
  final row = tester.widget<SyncSwitchRow>(finder);
  row.onChanged?.call(false);
  await tester.pumpAndSettle();
}

Widget _wrap({
  required Future<void> Function(SyncSetupInput input) onSubmit,
  required VoidCallback onPreview,
}) => MaterialApp(
  theme: AppTheme.build(AppColors.glass),
  home: SyncSetupScreen(
    onSubmit: onSubmit,
    onPreview: onPreview,
    onTestConnection:
        ({
          required String owner,
          required String repo,
          required String branch,
          required String pat,
        }) async =>
            const ConnectionTestResult(ok: true, messageBn: 'ঠিক আছে'),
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

    expect(find.text('Backup & Sync চালু করুন'), findsOneWidget);
    expect(find.textContaining('এনক্রিপ্ট করা backup'), findsOneWidget);
    expect(find.textContaining('NEBULA'), findsNothing);
    expect(_field('GitHub username (owner)'), findsOneWidget);
    expect(_field('Repository-র নাম'), findsOneWidget);
    expect(_field('Passphrase'), findsOneWidget);
    expect(_field('Passphrase আবার লিখুন'), findsOneWidget);
    expect(_field('GitHub token (PAT)'), findsOneWidget);

    await invokeButton(
      tester,
      find.widgetWithText(SyncButton, 'Preview দেখুন'),
    );
    await tester.pump();
    expect(previewCalls, 1);
  });

  testWidgets('missing repo or acknowledgement shows Bangla reasons', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(onSubmit: (_) async {}, onPreview: () {}));

    await invokeButton(
      tester,
      find.widgetWithText(SyncButton, 'চালু করুন'),
    );
    await tester.pump();
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -1600),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('GitHub username'), findsWidgets);

    await tester.enterText(_field('GitHub username (owner)'), 'lifeos-user');
    await tester.enterText(_field('Repository-র নাম'), 'lifeos-backup');
    await tester.enterText(
      _field('GitHub token (PAT)'),
      'fixture_pat_value',
    );
    await tester.enterText(
      _field('Passphrase'),
      'correct horse battery staple',
    );
    await tester.enterText(
      _field('Passphrase আবার লিখুন'),
      'correct horse battery staple',
    );
    await invokeButton(
      tester,
      find.widgetWithText(SyncButton, 'চালু করুন'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('সম্মতির ঘরে টিক'), findsOneWidget);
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

    await tester.enterText(_field('GitHub username (owner)'), 'lifeos-user');
    await tester.enterText(_field('Repository-র নাম'), 'lifeos-backup');
    await tester.enterText(_field('Branch'), 'main');
    await tester.enterText(
      _field('Passphrase'),
      'correct horse battery staple',
    );
    await tester.enterText(
      _field('Passphrase আবার লিখুন'),
      'correct horse battery staple',
    );
    await tester.enterText(
      _field('GitHub token (PAT)'),
      'fixture_pat_value',
    );
    await toggleCheckbox(tester, find.byType(SyncCheckRow));
    await toggleSwitch(tester, find.byType(SyncSwitchRow).first);
    final dropdown = tester.widget<DropdownButtonFormField<KdfProfile>>(
      find.byType(DropdownButtonFormField<KdfProfile>),
    );
    dropdown.onChanged?.call(KdfProfile.lowRam);
    await tester.pumpAndSettle();
    await invokeButton(
      tester,
      find.widgetWithText(SyncButton, 'চালু করুন'),
    );
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.owner, 'lifeos-user');
    expect(captured!.repo, 'lifeos-backup');
    expect(captured!.branch, 'main');
    expect(captured!.passphrase, 'correct horse battery staple');
    expect(captured!.pat, 'fixture_pat_value');
    expect(captured!.privateRepo, isFalse);
    expect(captured!.kdfProfile.id, KdfProfile.lowRam.id);
    expect(captured!.toString(), isNot(contains('fixture_pat_value')));

    final passField = tester.widget<TextField>(_field('Passphrase'));
    final patField = tester.widget<TextField>(_field('GitHub token (PAT)'));
    expect(passField.controller!.text, isEmpty);
    expect(patField.controller!.text, isEmpty);
  });

  testWidgets('shows a Bangla reason, never a raw exception', (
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

    await tester.enterText(_field('GitHub username (owner)'), 'lifeos-user');
    await tester.enterText(_field('Repository-র নাম'), 'lifeos-backup');
    await tester.enterText(
      _field('GitHub token (PAT)'),
      'fixture_pat_value',
    );
    await tester.enterText(
      _field('Passphrase'),
      'correct horse battery staple',
    );
    await tester.enterText(
      _field('Passphrase আবার লিখুন'),
      'correct horse battery staple',
    );
    await toggleCheckbox(tester, find.byType(SyncCheckRow));
    await tester.pump();
    await invokeButton(
      tester,
      find.widgetWithText(SyncButton, 'চালু করুন'),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -1600),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('কিছু একটা আটকে গেছে'), findsOneWidget);
    expect(
      find.text('a secret-bearing message that must not be rendered'),
      findsNothing,
    );
  });
}

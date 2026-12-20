
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/phonex/cooldown.dart';
import 'package:lifeos/theme/app_theme.dart';

void main() {
  group('সচেতন প্রবেশের হিসাব', () {
    const cfg = CooldownConfig(
      enabled: true,
      seconds: 5,
      apps: {'com.facebook.katana': 0, 'com.google.android.youtube': 10},
    );

    test('শুধু বেছে নেওয়া অ্যাপেই আসে', () {
      final now = DateTime(2026, 12, 18, 12);
      expect(cfg.shouldTrigger('com.facebook.katana', now, null), isTrue);
      expect(cfg.shouldTrigger('com.example.other', now, null), isFalse);
    });

    test('ফোন/মেসেজ/system/LifeOS বাদ', () {
      final all = cfg.copyWith(allApps: true);
      final now = DateTime(2026, 12, 18, 12);
      for (final pkg in [
        'com.lifeos.lifeos',
        'com.android.dialer',
        'com.google.android.apps.messaging',
        'com.android.settings',
        'com.android.systemui',
        'com.miui.home.launcher',
      ]) {
        expect(all.shouldTrigger(pkg, now, null), isFalse, reason: pkg);
      }
      expect(all.shouldTrigger('com.facebook.katana', now, null), isTrue);
    });

    test('ছাড়ের সময়ে cooldown আসে না', () {
      final now = DateTime(2026, 12, 18, 12);
      final justEntered = now.subtract(const Duration(minutes: 3));
      final longAgo = now.subtract(const Duration(minutes: 30));
      expect(cfg.shouldTrigger('com.facebook.katana', now, justEntered), isFalse);
      expect(cfg.shouldTrigger('com.facebook.katana', now, longAgo), isTrue);
      final noGrace = cfg.copyWith(graceMinutes: 0);
      expect(noGrace.shouldTrigger('com.facebook.katana', now, justEntered), isTrue);
    });

    test('নিজের সময় ও বারবার ঢুকলে বাড়া, সর্বোচ্চ সীমাসহ', () {
      expect(cfg.effectiveSeconds('com.google.android.youtube', 0), 10);
      expect(cfg.effectiveSeconds('com.facebook.katana', 0), 5);
      final esc = cfg.copyWith(escalate: true, maxSeconds: 15);
      expect(esc.effectiveSeconds('com.facebook.katana', 4), 5);
      expect(esc.effectiveSeconds('com.facebook.katana', 5), 7);
      expect(esc.effectiveSeconds('com.facebook.katana', 100), 15);
    });

    test('config save/load round-trip', () {
      final back = CooldownConfig.fromSettings(cfg.toSettings());
      expect(back.enabled, isTrue);
      expect(back.seconds, 5);
      expect(back.apps['com.google.android.youtube'], 10);
      expect(back.graceMinutes, 5);
    });
  });

  testWidgets('countdown শেষের আগে ঢোকা যায় না, বাতিলে ফেরে', (tester) async {
    var entered = false;
    var cancelled = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppColors.minimalWhite),
        home: Scaffold(
          body: CooldownGate(
            appName: 'Facebook',
            usageLine: 'আজ ১ ঘণ্টা ২০ মিনিট · ২৩ বার খুলেছে',
            seconds: 3,
            onEnter: () => entered = true,
            onCancel: () => cancelled = true,
          ),
        ),
      ),
    );
    final enter = find.byKey(const Key('cooldown-enter'));
    expect(tester.widget<FilledButton>(enter).onPressed, isNull);
    await tester.tap(enter);
    expect(entered, isFalse);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.widget<FilledButton>(enter).onPressed, isNotNull);
    await tester.tap(enter);
    expect(entered, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppColors.minimalWhite),
        home: Scaffold(
          body: CooldownGate(
            appName: 'Facebook',
            seconds: 5,
            onEnter: () {},
            onCancel: () => cancelled = true,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('cooldown-cancel')));
    expect(cancelled, isTrue);
  });
}

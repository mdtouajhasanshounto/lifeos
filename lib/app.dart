import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/app_nav.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/friday_theme.dart';
import 'package:lifeos/theme/ramadan_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/theme/lock_theme_bridge.dart';
import 'package:lifeos/screens/main_screen.dart';
import 'package:lifeos/screens/onboarding_screen.dart';
import 'package:lifeos/features/life_tools/app_lock_gate.dart';
import 'package:lifeos/widgets/splash_screen.dart';
import 'package:lifeos/widgets/update_prompt.dart';

class LifeOSApp extends StatefulWidget {
  const LifeOSApp({super.key});

  @override
  State<LifeOSApp> createState() => _LifeOSAppState();
}

class _LifeOSAppState extends State<LifeOSApp> {
  late final ValueNotifier<int> _themeIndex;

  /// জুমুআ theme-এর জানালা (বৃহস্পতি মাগরিব–শুক্র মাগরিব) পার হলেই
  /// নিজে চালু/বন্ধ হবে — প্রতি মিনিটে যাচাই।
  Timer? _fridayTimer;
  bool _fridayActive = false;
  bool _ramadanActive = false;

  @override
  void initState() {
    super.initState();
    final saved = Hive.box('settings').get('theme_index', defaultValue: 0);
    _themeIndex = ValueNotifier(saved is int ? saved : 0);
    _themeIndex.addListener(_persistTheme);
    _fridayActive = FridayTheme.activeNow(Hive.box('settings'));
    _ramadanActive = RamadanTheme.activeNow(Hive.box('settings'));
    _fridayTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      final active = FridayTheme.activeNow(Hive.box('settings'));
      final ramadan = RamadanTheme.activeNow(Hive.box('settings'));
      if ((active != _fridayActive || ramadan != _ramadanActive) && mounted) {
        setState(() {
          _fridayActive = active;
          _ramadanActive = ramadan;
        });
      }
    });
  }

  void _persistTheme() {
    if (Hive.isBoxOpen('settings')) {
      Hive.box('settings').put('theme_index', _themeIndex.value);
    }
  }

  @override
  void dispose() {
    _fridayTimer?.cancel();
    _themeIndex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _themeIndex,
      builder: (context, index, _) {
        // Design pack / রং / font বদলালেই পুরো অ্যাপ মসৃণভাবে বদলায়।
        return ValueListenableBuilder(
          valueListenable: Hive.box('settings').listenable(
            keys: [
              ...DesignSettings.keys,
              ...FridayTheme.keys,
              ...RamadanTheme.keys,
            ],
          ),
          builder: (context, Box settings, _) {
            final design = DesignSettings.read(settings);
            // জুমুআর জানালায় থাকলে unique Friday theme পুরো অ্যাপে;
            // switch/রং বদলালেও সঙ্গে সঙ্গে প্রতিফলিত হয়।
            final friday = FridayTheme.activeNow(settings);
            // রমজানের শুক্রবারে রমজান theme-ই প্রাধান্য পায়
            // (মাসজুড়ে ধারাবাহিক); জুমুআ কার্ড তবু দেখা যায়।
            final ramadan = RamadanTheme.activeNow(settings);
            final colors = ramadan
                ? RamadanTheme.colors(
                    AppColors.themes[index],
                    RamadanTheme.pair(settings),
                  )
                : friday
                ? FridayTheme.colors(
                    AppColors.themes[index],
                    FridayTheme.pair(settings),
                  )
                : design.effectiveColors(AppColors.themes[index]);
            // App Lock PIN পর্দাও এই theme-এর ধাঁচে হবে — native-এ জানাও।
            LockThemeBridge.push(design, isLightTheme: colors.isLight);
            return MaterialApp(
              title: 'LifeOS',
              debugShowCheckedModeBanner: false,
              navigatorKey: AppNav.key,
              theme: AppTheme.build(
                colors,
                // জুমুআ theme-এর নিজস্ব font জুটি।
                titleFont: (friday || ramadan)
                    ? 'NotoSerifBengali'
                    : design.titleFamily,
                bodyFont: (friday || ramadan)
                    ? 'HindSiliguri'
                    : design.bodyFamily,
              ),
              themeAnimationDuration: const Duration(milliseconds: 700),
              themeAnimationCurve: Curves.easeInOut,
              // Splash শুধু দেখানোর স্তর; নিচে অ্যাপ আগের মতোই তৈরি হয়।
              home: SplashGate(
                child: AppLockGate(
                  child: OnboardingGate(
                    child: UpdatePromptGate(
                      child: MainScreen(themeIndex: _themeIndex),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

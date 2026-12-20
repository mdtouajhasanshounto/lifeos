import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';

/// প্রথমবারের পরিচিতি — ৪ পর্দায় অ্যাপটা কী, কোথায় কী আছে।
///
/// শুধু একদম নতুন install-এ আসে। আগের ব্যবহারকারীর settings-এ
/// পুরোনো চিহ্ন থাকলে পরিচিতি না দেখিয়ে চুপচাপ শেষ ধরে নেয়,
/// যাতে update-এর পর হঠাৎ পরিচিতি না আসে।
/// About থেকে "পরিচিতি আবার দেখুন"-এ আবার খোলা যায়।
class Onboarding {
  Onboarding._();

  static const String doneKey = 'onboarding_done';

  /// পুরোনো install চেনার চিহ্ন — এগুলোর যেকোনো একটা থাকলেই
  /// বোঝা যায় অ্যাপটা আগেও চলেছে।
  static const List<String> _existingMarks = [
    'theme_index',
    'user_name',
    'shibir_enabled',
    'bg_preset',
    'app_language',
  ];

  static bool shouldShow(Box<dynamic> settings) {
    if (settings.get(doneKey) == true) return false;
    for (final key in _existingMarks) {
      if (settings.containsKey(key)) return false;
    }
    return true;
  }

  static Future<void> markDone(Box<dynamic> settings) =>
      settings.put(doneKey, true);
}

/// পরিচিতি দরকার হলে আগে সেটা, তারপর ভেতরের অ্যাপ।
class OnboardingGate extends StatefulWidget {
  final Widget child;
  const OnboardingGate({super.key, required this.child});

  @override
  State<OnboardingGate> createState() => _OnboardingGateState();
}

class _OnboardingGateState extends State<OnboardingGate> {
  late bool _show;

  @override
  void initState() {
    super.initState();
    final settings = Hive.box('settings');
    _show = Onboarding.shouldShow(settings);
    if (!_show && settings.get(Onboarding.doneKey) != true) {
      // পুরোনো install — পরে আর যাচাইয়ের দরকার নেই।
      Onboarding.markDone(settings);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return widget.child;
    return OnboardingScreen(
      onDone: () async {
        await Onboarding.markDone(Hive.box('settings'));
        if (mounted) setState(() => _show = false);
      },
    );
  }
}

class _Page {
  final IconData icon;
  final String title;
  final String body;
  final List<(IconData, String)> points;
  const _Page(this.icon, this.title, this.body, this.points);
}

const List<_Page> _pages = [
  _Page(
    Icons.auto_awesome_rounded,
    'LifeOS-এ স্বাগতম',
    'এক অ্যাপে দ্বীন, কাজ, অর্থ আর নোট — সব offline, '
        'internet ছাড়াই চলে।',
    [
      (Icons.home_rounded, 'Home-এ আজকের নামাজ, কাজ আর অগ্রগতি'),
      (Icons.grid_view_rounded, 'Workspace-এ সব tools এক জায়গায়'),
      (Icons.palette_rounded, 'Theme বদলালে পুরো অ্যাপের design বদলায়'),
    ],
  ),
  _Page(
    Icons.mosque_rounded,
    'দ্বীন',
    'নামাজের সময় ও alarm, কুরআন, হাদিস, দোয়া, তসবিহ — '
        'পড়লে অগ্রগতি নিজে হিসাব থাকে।',
    [
      (Icons.menu_book_rounded, 'কুরআন: পুরো সূরা তিলাওয়াত, offline download'),
      (Icons.book_rounded, 'হাদিস: অধ্যায় ধরে, যেখানে থেমেছিলেন সেখান থেকে'),
      (Icons.alarm_rounded, 'স্মার্ট অ্যালার্ম: ফজরের আগে মনে করিয়ে দেয়'),
    ],
  ),
  _Page(
    Icons.checklist_rounded,
    'কাজ, অর্থ, নোট',
    'দিনের কাজ, খরচের হিসাব, বাজারের তালিকা আর নোট — '
        'AI দিয়ে নোট সাজানোও যায় নিজের key দিয়ে।',
    [
      (Icons.task_alt_rounded, 'কাজ: আজকের তালিকা, মনে করানো'),
      (Icons.account_balance_wallet_rounded, 'অর্থ: খরচ, দেনা-পাওনা, বাজার'),
      (Icons.note_alt_rounded, 'নোট: ব্যক্তিগত নোটে PIN/fingerprint lock'),
    ],
  ),
  _Page(
    Icons.shield_rounded,
    'আপনার data আপনারই',
    'সব data ফোনেই থাকে। চাইলে নিজের GitHub-এ encrypted '
        'backup রাখা যায় — অন্য কারো server-এ কিছু যায় না।',
    [
      (Icons.lock_rounded, 'Backup encrypted, চাবি শুধু আপনার কাছে'),
      (Icons.key_rounded, 'AI key নিজের, অ্যাপে বসানো যায়'),
      (Icons.settings_rounded, 'Settings থেকে সব বদলানো যায়'),
    ],
  ),
];

class OnboardingScreen extends StatefulWidget {
  final VoidCallback onDone;
  const OnboardingScreen({super.key, required this.onDone});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _controller = PageController();
  int _index = 0;

  bool get _last => _index == _pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_last) {
      widget.onDone();
    } else {
      _controller.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: widget.onDone,
                  child: Text(
                    'বাদ দিন',
                    style: TextStyle(color: c.textSecondary),
                  ),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _pages.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (context, i) => _pageView(context, _pages[i]),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _pages.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _index ? 22 : 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: i == _index
                            ? c.glow
                            : c.textSecondary.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _next,
                    style: FilledButton.styleFrom(
                      backgroundColor: c.glow,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(_last ? 'শুরু করুন' : 'পরের'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pageView(BuildContext context, _Page page) {
    final c = AppTheme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 24),
          Center(
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: c.cardColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.glow.withValues(alpha: 0.45)),
              ),
              child: Icon(page.icon, size: 42, color: c.glow),
            ),
          ),
          const SizedBox(height: 22),
          Text(
            page.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            page.body,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.55,
              color: c.textSecondary,
            ),
          ),
          const SizedBox(height: 24),
          for (final (icon, text) in page.points)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: c.cardColor,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: c.textSecondary.withValues(alpha: 0.18),
                ),
              ),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: c.glow),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

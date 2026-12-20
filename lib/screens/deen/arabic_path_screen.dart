import 'dart:math';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/arabic_alphabet_screen.dart';
import 'package:lifeos/screens/deen/arabic_harakat_screen.dart';
import 'package:lifeos/screens/deen/arabic_journey_screen.dart';
import 'package:lifeos/screens/deen/arabic_teacher_screen.dart';
import 'package:lifeos/screens/deen/arabic_words_screen.dart';
import 'package:lifeos/screens/deen/content_store_screen.dart';
import 'package:lifeos/screens/deen/grammar_screen.dart';
import 'package:lifeos/screens/deen/harakat_drill_screen.dart';
import 'package:lifeos/screens/deen/hard_words_screen.dart';
import 'package:lifeos/screens/deen/join_lab_screen.dart';
import 'package:lifeos/screens/deen/quran_reading_levels_screen.dart';
import 'package:lifeos/screens/deen/quran_words_screen.dart';
import 'package:lifeos/screens/deen/root_words_screen.dart';
import 'package:lifeos/screens/deen/speak_drill_screen.dart';
import 'package:lifeos/screens/deen/vocabulary_screen.dart';
import 'package:lifeos/services/arabic_path.dart';
import 'package:lifeos/services/arabic_seed.dart';
import 'package:lifeos/services/arabic_tts.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/quran_studio_service.dart';
import 'package:lifeos/services/voice_recorder.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/entrance_item.dart';
import 'package:lifeos/widgets/moon_background.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';

String _bn(Object n) => QuranStudio.bnNum(n);

Widget _header(BuildContext context, String title, String subtitle) {
  final c = AppTheme.of(context);
  return Row(
    children: [
      IconButton(
        onPressed: () => Navigator.of(context).pop(),
        icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                color: c.textPrimary,
              ),
            ),
            Text(
              subtitle,
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
          ],
        ),
      ),
    ],
  );
}

/// আরবি শেখার পথ — আজকের lesson, অগ্রগতি, ৬ ধাপের সিঁড়ি, দুর্বল জায়গা।
class ArabicPathScreen extends StatefulWidget {
  const ArabicPathScreen({super.key});
  @override
  State<ArabicPathScreen> createState() => _ArabicPathScreenState();
}

class _ArabicPathScreenState extends State<ArabicPathScreen> {
  List<PathLesson>? _lessons;
  int _words = 0;

  @override
  void initState() {
    super.initState();
    ArabicPath.lessons().then((l) {
      if (mounted) setState(() => _lessons = l);
    });
    ArabicSeed.words().then((w) {
      if (mounted) setState(() => _words = w.length);
    });
  }

  Future<void> _openLesson(PathLesson lesson) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ArabicLessonScreen(lesson: lesson)),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final lessons = _lessons;
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: lessons == null
                ? const Center(
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
                    children: [
                      _header(
                        context,
                        'আরবি শেখার পথ',
                        'অক্ষর থেকে সূরা পড়া — ধাপে ধাপে',
                      ),
                      const SizedBox(height: 12),
                      _todayCard(c, lessons),
                      const SizedBox(height: 12),
                      _progressRow(c, lessons),
                      const SizedBox(height: 12),
                      for (final stage in kPathStages) ...[
                        _stageCard(c, lessons, stage),
                        const SizedBox(height: 10),
                      ],
                      _weakCard(c),
                      const SizedBox(height: 10),
                      GlassCard(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const TajweedScreen(),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.record_voice_over_rounded,
                              color: c.glow,
                              size: 22,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'তাজবীদ নিয়ম',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    'নূন সাকিন · মাদ্দ · কালকালা · ওয়াকফ',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: c.textSecondary,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      // কঠিন শব্দের সংখ্যা live থাকুক।
                      ListenableBuilder(
                        listenable: Hive.box('deen_arabic').listenable(),
                        builder: (context, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: _practiceSection(c),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _todayCard(AppColors c, List<PathLesson> lessons) {
    final today = ArabicPath.todaysLesson(lessons);
    return GlassCard(
      accent: c.glow,
      child: Row(
        children: [
          Icon(Icons.play_circle_fill_rounded, color: c.glow, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  today == null
                      ? 'সব lesson শেষ 🎉'
                      : 'আজকের lesson: ধাপ ${_bn(today.stage)} · ${today.title}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  today == null
                      ? 'এবার সূরা পড়া চালিয়ে যান'
                      : '${today.subtitle} · প্রায় ১০ মিনিট',
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
          if (today != null)
            FilledButton(
              onPressed: () => _openLesson(today),
              child: const Text('শুরু করুন'),
            ),
        ],
      ),
    );
  }

  Widget _progressRow(AppColors c, List<PathLesson> lessons) {
    final known = DeenStore.arabicKnown();
    final letters = known.where((k) => k.startsWith('letter:')).length;
    final words = known.where((k) => k.startsWith('word:')).length;
    final cells = <(String, String)>[
      ('ধাপ', '${_bn(ArabicPath.currentStage(lessons))}/৬'),
      ('শেখা অক্ষর', _bn(letters)),
      ('শেখা শব্দ', _bn(words)),
      ('টানা দিন', _bn(ArabicPath.streakDays())),
    ];
    return Row(
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: GlassCard(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              child: Column(
                children: [
                  Text(
                    cells[i].$2,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    cells[i].$1,
                    style: TextStyle(fontSize: 10, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _stageCard(AppColors c, List<PathLesson> lessons, PathStage stage) {
    final stageLessons = lessons.where((l) => l.stage == stage.n).toList();
    final done = ArabicPath.doneLessons();
    final doneCount = stageLessons.where((l) => done.contains(l.id)).length;
    final unlocked = ArabicPath.stageUnlocked(stage.n, lessons);
    final finished =
        stageLessons.isNotEmpty && doneCount == stageLessons.length;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: finished
                    ? c.glow
                    : unlocked
                    ? c.secondary
                    : c.textSecondary.withValues(alpha: 0.3),
                child: Icon(
                  finished
                      ? Icons.check_rounded
                      : unlocked
                      ? Icons.play_arrow_rounded
                      : Icons.lock_rounded,
                  size: 16,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ধাপ ${_bn(stage.n)} · ${stage.title}',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: c.textPrimary,
                      ),
                    ),
                    Text(
                      stage.subtitle,
                      style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              Text(
                '${_bn(doneCount)}/${_bn(stageLessons.length)}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
          if (unlocked) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final l in stageLessons)
                  ActionChip(
                    avatar: Icon(
                      done.contains(l.id)
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      size: 16,
                      color: done.contains(l.id) ? c.glow : c.textSecondary,
                    ),
                    label: Text(l.title),
                    onPressed: () => _openLesson(l),
                  ),
              ],
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => ArabicPath.unlockStage(stage.n)),
                icon: const Icon(Icons.lock_open_rounded, size: 16),
                label: const Text('আগের ধাপ না করেই এই ধাপ খুলুন'),
              ),
            ),
        ],
      ),
    );
  }

  /// পুরোনো আরবি পর্দাগুলো — আগে আলাদা home থেকে খুলত, এখন
  /// path-এর ভেতর থেকেই (একটাই প্রবেশদ্বার, audit ধাপ ৩)।
  List<Widget> _practiceSection(AppColors c) {
    void go(Widget page) async {
      await Navigator.of(context).push(FadeRoute(page));
      if (mounted) setState(() {});
    }

    final hard = DeenStore.arabicHard().length;
    final entries = <(IconData, String, String, Color, Widget)>[
      (
        Icons.insights_rounded,
        'আমার যাত্রা',
        'অক্ষর/জোড়া/হরকত/শব্দ/কুরআন — কতটুকু জানা, কোনটা কঠিন',
        c.glow,
        const ArabicJourneyScreen(),
      ),
      (
        Icons.text_fields_rounded,
        'অক্ষর (২৮টি)',
        'নাম, উচ্চারণ, যোগের রূপ, উদাহরণ',
        c.glow,
        const AlphabetScreen(),
      ),
      (
        Icons.link_rounded,
        'Joining Lab',
        'অক্ষর জোড়া ও শব্দ-জোড়া — যুক্ত রূপ দেখে "জানি ✓" দাও',
        c.secondary,
        const JoinLabScreen(),
      ),
      (
        Icons.auto_fix_high_rounded,
        'হরকত (স্বরচিহ্ন)',
        'ফতহা, কাসরা, দাম্মা, সুকুন, শাদ্দা…',
        c.secondary,
        const ArabicHarakatScreen(),
      ),
      (
        Icons.science_rounded,
        'হরকত ড্রিল',
        'চিহ্ন → নাম, নাম → চিহ্ন — বারবার অনুশীলন',
        c.secondary,
        const HarakatDrillScreen(),
      ),
      (
        Icons.menu_book_rounded,
        _words > 0 ? 'শব্দ পড়া (${_bn(_words)})' : 'শব্দ পড়া',
        'ছোট শব্দ পড়ে "জানি ✓" চিহ্ন দাও',
        c.primary,
        const ArabicWordsScreen(),
      ),
      (
        Icons.stairs_rounded,
        'কুরআন পড়ার ধাপ',
        'শব্দ → বাক্যাংশ → আয়াত — ১০টি ছোট সূরা ধাপে ধাপে',
        c.lowPriority,
        const QuranReadingLevelsScreen(),
      ),
      (
        Icons.star_rounded,
        'কুরআনের শব্দ',
        'সূরা আল-ফাতিহা — শব্দ ধরে ধরে পড়া ও অর্থ',
        c.highPriority,
        const QuranWordsScreen(),
      ),
      (
        Icons.library_books_rounded,
        'শব্দভাণ্ডার — কুরআন থেকে',
        'অর্থ, মূলধাতু, আর "কোথায় কোথায় এসেছে"',
        c.mediumPriority,
        const VocabularyScreen(),
      ),
      (
        Icons.eco_rounded,
        'মূলধাতু (Root Words)',
        'এক শিকড় থেকে কেমন বড় হয় নানা শব্দ',
        c.secondary,
        const RootWordsScreen(),
      ),
      (
        Icons.school_rounded,
        'ব্যাকরণ — ছোট পাঠ',
        'নাম, আল, নাম-বাক্য, ক্রিয়া — কুরআন দিয়েই',
        c.lowPriority,
        const GrammarScreen(),
      ),
      (
        Icons.support_agent_rounded,
        'আরবি শিক্ষক',
        'যেকোনো প্রশ্ন — সেভ করা তথ্য থেকে উত্তর, Gemini চালু থাকলে আরও',
        c.glow,
        const ArabicTeacherScreen(),
      ),
      (
        Icons.healing_rounded,
        'কঠিন শব্দ — আরও মুখস্থ',
        hard > 0
            ? '${_bn(hard)}টি কঠিন চিহ্নিত — এখানে এসে বারবার দেখো'
            : 'পড়ার সময় কোনো শব্দ আটকালে ⚠️ (কঠিন) চিহ্ন দাও',
        c.highPriority,
        const HardWordsScreen(),
      ),
      (
        Icons.record_voice_over_rounded,
        'বলে পড়ো — নিজে পড়ো',
        'আরবি দেখে নিজে পড়ে বলো, তারপর পড়া/অর্থ খুলে দেখো (self-check)',
        c.primary,
        const SpeakDrillScreen(),
      ),
      (
        Icons.inventory_2_rounded,
        'কনটেন্ট-স্টোর',
        'কোন কোন শিখা-সম্পদ আছে, ভার্সন কত — সব বান্ডলে',
        c.textSecondary,
        const ContentStoreScreen(),
      ),
    ];
    return [
      Text(
        'আরও অনুশীলন',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.6,
          color: c.textSecondary,
        ),
      ),
      const SizedBox(height: 10),
      ListenableBuilder(
        listenable: Hive.box('deen_arabic').listenable(),
        builder: (context, _) => Column(
          children: [
            for (var i = 0; i < entries.length; i++) ...[
              SlimGlassCard(
                icon: entries[i].$1,
                title: entries[i].$2,
                subtitle: entries[i].$3,
                accent: entries[i].$4,
                decor: CardDecor.values[i % CardDecor.values.length],
                order: i % 6,
                onTap: () => go(entries[i].$5),
              ),
              if (i != entries.length - 1) const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _weakCard(AppColors c) {
    final n = ArabicPath.weakCount();
    return GlassCard(
      child: Row(
        children: [
          Icon(
            Icons.fitness_center_rounded,
            color: n > 0 ? c.highPriority : c.glow,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'দুর্বল জায়গা',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  n == 0
                      ? 'এখনো কোনো দুর্বল জায়গা নেই'
                      : '${_bn(n)}টা জিনিসে ভুল হয়েছে — পরের lesson-এ আবার আসবে',
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lesson পর্দা: বড় আরবি, মাখরাজ, শুনুন/বলুন, শেষে quiz।
class ArabicLessonScreen extends StatefulWidget {
  final PathLesson lesson;
  const ArabicLessonScreen({super.key, required this.lesson});
  @override
  State<ArabicLessonScreen> createState() => _ArabicLessonScreenState();
}

class _ArabicLessonScreenState extends State<ArabicLessonScreen> {
  int _index = 0;
  bool _recording = false;
  bool _hasRecord = false;
  bool _quizMode = false;
  int _quizIndex = 0;
  int _quizRight = 0;
  String? _picked;
  late final List<PathItem> _items;
  late final List<List<PathItem>> _quizOptions;

  @override
  void initState() {
    super.initState();
    // দুর্বল জিনিস এই lesson-এ থাকলে আগে আসবে (spaced repetition)।
    final weak = ArabicPath.weakItems();
    _items = [...widget.lesson.items]
      ..sort(
        (a, b) =>
            (weak.containsKey(b.id) ? 1 : 0) - (weak.containsKey(a.id) ? 1 : 0),
      );
    final rnd = Random(widget.lesson.id.hashCode);
    _quizOptions = [
      for (final item in _items)
        () {
          final others = _items.where((x) => x.id != item.id).toList()
            ..shuffle(rnd);
          return [item, ...others.take(3)]..shuffle(rnd);
        }(),
    ];
  }

  Future<void> _toggleRecord() async {
    if (_recording) {
      final ok = await VoiceRecorder.stop();
      if (mounted) {
        setState(() {
          _recording = false;
          _hasRecord = ok;
        });
      }
    } else {
      final ok = await VoiceRecorder.start();
      if (!mounted) return;
      if (ok) {
        setState(() => _recording = true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('মাইক্রোফোনের অনুমতি লাগবে — Settings থেকে দিন'),
          ),
        );
      }
    }
  }

  void _finish() {
    ArabicPath.markLessonDone(widget.lesson.id);
    for (final item in _items) {
      DeenStore.arabicMark(item.id);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
              children: [
                _header(
                  context,
                  widget.lesson.title,
                  'ধাপ ${_bn(widget.lesson.stage)} · ${widget.lesson.subtitle}',
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: _quizMode ? 1 : (_index + 1) / (_items.length + 1),
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  color: c.glow,
                  backgroundColor: c.textSecondary.withValues(alpha: 0.2),
                ),
                const SizedBox(height: 14),
                if (!_quizMode) _itemCard(c) else _quizCard(c),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemCard(AppColors c) {
    final item = _items[_index];
    final makhraj = item.letter == null ? null : kMakhraj[item.letter];
    return Column(
      children: [
        GlassCard(
          child: Column(
            children: [
              Text(
                item.arabic,
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: kArabicFont,
                  fontSize: item.arabic.length > 14 ? 34 : 64,
                  height: 1.6,
                  color: c.textPrimary,
                ),
              ),
              if (item.reading.isNotEmpty)
                Text(
                  item.reading,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.glow,
                  ),
                ),
              if (item.bangla.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    item.bangla,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                ),
            ],
          ),
        ),
        if (makhraj != null) ...[
          const SizedBox(height: 10),
          GlassCard(
            accent: c.mediumPriority,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.record_voice_over_rounded,
                  color: c.mediumPriority,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'মাখরাজ — কোথা থেকে বের হয়',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: c.textPrimary,
                        ),
                      ),
                      Text(
                        makhraj,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () =>
                    speakArabic(item.arabic, fallback: item.reading),
                icon: const Icon(Icons.volume_up_rounded),
                label: const Text('শুনুন'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _toggleRecord,
                icon: Icon(
                  _recording ? Icons.stop_circle_rounded : Icons.mic_rounded,
                ),
                label: Text(_recording ? 'থামান' : 'নিজে বলুন'),
              ),
            ),
          ],
        ),
        if (_hasRecord) ...[
          const SizedBox(height: 10),
          GlassCard(
            child: Row(
              children: [
                Icon(Icons.compare_arrows_rounded, color: c.glow),
                const SizedBox(width: 10),
                const Expanded(child: Text('দুটো শুনে মেলান')),
                TextButton.icon(
                  onPressed: () =>
                      speakArabic(item.arabic, fallback: item.reading),
                  icon: const Icon(Icons.volume_up_rounded, size: 18),
                  label: const Text('আসলটা'),
                ),
                TextButton.icon(
                  onPressed: VoiceRecorder.play,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('আমারটা'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            if (_index > 0)
              TextButton(
                onPressed: () => setState(() {
                  _index--;
                  _hasRecord = false;
                }),
                child: const Text('আগেরটা'),
              ),
            const Spacer(),
            Text(
              '${_bn(_index + 1)}/${_bn(_items.length)}',
              style: TextStyle(color: c.textSecondary),
            ),
            const Spacer(),
            FilledButton(
              onPressed: () => setState(() {
                _hasRecord = false;
                if (_index + 1 < _items.length) {
                  _index++;
                } else {
                  _quizMode = true;
                }
              }),
              child: Text(_index + 1 < _items.length ? 'পরেরটা' : 'Quiz শুরু'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _quizCard(AppColors c) {
    if (_quizIndex >= _items.length) {
      return GlassCard(
        child: Column(
          children: [
            Icon(Icons.emoji_events_rounded, color: c.glow, size: 44),
            const SizedBox(height: 8),
            Text(
              'Quiz শেষ: ${_bn(_quizRight)}/${_bn(_items.length)} সঠিক',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'ভুলগুলো দুর্বল তালিকায় গেছে, পরের lesson-এ আবার আসবে।',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _finish,
              child: const Text('Lesson শেষ করুন'),
            ),
          ],
        ),
      );
    }
    final item = _items[_quizIndex];
    final options = _quizOptions[_quizIndex];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassCard(
          child: Column(
            children: [
              Text(
                'শুনে সঠিকটা বাছুন',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () =>
                    speakArabic(item.arabic, fallback: item.reading),
                icon: const Icon(Icons.volume_up_rounded),
                label: const Text('শুনুন'),
              ),
              if (item.bangla.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'ইঙ্গিত: ${item.bangla}',
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final opt in options) ...[
          GlassCard(
            accent: _picked == null
                ? null
                : opt.id == item.id
                ? c.glow
                : opt.id == _picked
                ? c.highPriority
                : null,
            onTap: _picked != null
                ? null
                : () {
                    setState(() => _picked = opt.id);
                    if (opt.id == item.id) {
                      _quizRight++;
                      ArabicPath.markRight(item.id);
                    } else {
                      ArabicPath.markWrong(item.id);
                    }
                  },
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    opt.arabic,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontFamily: kArabicFont,
                      fontSize: 30,
                      height: 1.5,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                if (_picked != null && opt.id == item.id)
                  Icon(Icons.check_circle_rounded, color: c.glow),
                if (_picked == opt.id && opt.id != item.id)
                  Icon(Icons.cancel_rounded, color: c.highPriority),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (_picked != null)
          FilledButton(
            onPressed: () => setState(() {
              _picked = null;
              _quizIndex++;
            }),
            child: const Text('পরের প্রশ্ন'),
          ),
      ],
    );
  }
}

/// তাজবীদ পর্দা — নিয়ম, রঙিন উদাহরণ, শুনুন/বলুন/quiz-এর পথ।
class TajweedScreen extends StatefulWidget {
  const TajweedScreen({super.key});
  @override
  State<TajweedScreen> createState() => _TajweedScreenState();
}

class _TajweedScreenState extends State<TajweedScreen> {
  bool _recording = false;
  bool _hasRecord = false;
  String? _activeRule;

  Future<void> _toggleRecord(String ruleId) async {
    if (_recording) {
      final ok = await VoiceRecorder.stop();
      if (mounted) {
        setState(() {
          _recording = false;
          _hasRecord = ok;
          _activeRule = ruleId;
        });
      }
    } else {
      final ok = await VoiceRecorder.start();
      if (mounted && ok) setState(() => _recording = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
              children: [
                _header(
                  context,
                  'তাজবীদ নিয়ম',
                  'সহীহ পড়ার মূল নিয়ম, উদাহরণসহ',
                ),
                const SizedBox(height: 12),
                for (final rule in kTajweedRules) ...[
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.menu_book_rounded,
                              color: c.glow,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                rule.title,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: c.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Center(
                          child: RichText(
                            textDirection: TextDirection.rtl,
                            text: TextSpan(
                              style: TextStyle(
                                fontFamily: kArabicFont,
                                fontSize: 32,
                                height: 1.7,
                                color: c.textPrimary,
                              ),
                              children: [
                                TextSpan(text: rule.exampleBefore),
                                TextSpan(
                                  text: rule.exampleMark,
                                  style: TextStyle(
                                    color: c.highPriority,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                TextSpan(text: rule.exampleAfter),
                              ],
                            ),
                          ),
                        ),
                        Center(
                          child: Text(
                            '${rule.exampleRef} · ${rule.exampleReading}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          rule.explain,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.6,
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () => speakArabic(
                                  rule.example,
                                  fallback: rule.exampleReading,
                                ),
                                icon: const Icon(
                                  Icons.volume_up_rounded,
                                  size: 18,
                                ),
                                label: const Text('উদাহরণ শুনুন'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () => _toggleRecord(rule.id),
                                icon: Icon(
                                  _recording
                                      ? Icons.stop_circle_rounded
                                      : Icons.mic_rounded,
                                  size: 18,
                                ),
                                label: Text(_recording ? 'থামান' : 'নিজে বলুন'),
                              ),
                            ),
                          ],
                        ),
                        if (_hasRecord && _activeRule == rule.id)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: TextButton.icon(
                              onPressed: VoiceRecorder.play,
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('আমার পড়া শুনুন, মেলান'),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                GlassCard(
                  child: Row(
                    children: [
                      Icon(Icons.quiz_rounded, color: c.glow),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'নিয়মগুলো lesson-এর quiz-এও আসবে — ভুল হলে দুর্বল তালিকায় জমবে।',
                        ),
                      ),
                    ],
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

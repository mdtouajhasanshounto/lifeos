import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/surah_reader_screen.dart';
import 'package:lifeos/screens/deen/tasbih_screen.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/jumua_amal.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/tasbih_store.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/entrance_item.dart';
import 'package:lifeos/widgets/friday_arch_card.dart';

const _bn = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
String _bnNum(Object v) => v
    .toString()
    .split('')
    .map((ch) => int.tryParse(ch) == null ? ch : _bn[int.parse(ch)])
    .join();

String _bnTime(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return _bnNum('$h:${t.minute.toString().padLeft(2, '0')}');
}

/// জুমুআর আলাদা main page — আমল checklist, কাহফ, দরুদ counter,
/// দুআ কবুলের সময় countdown, জুমুআর গুরুত্ব।
class JumuaScreen extends StatefulWidget {
  const JumuaScreen({super.key});

  @override
  State<JumuaScreen> createState() => _JumuaScreenState();
}

class _JumuaScreenState extends State<JumuaScreen> {
  Timer? _timer;
  TasbihCounter? _dorud;

  Box<dynamic> get _meta => Hive.box('deen_meta');
  DateTime get _friday => JumuaAmal.fridayOf(DateTime.now());

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    _loadDorud();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _loadDorud() {
    try {
      final list = TasbihStore.counters();
      _dorud =
          list.where((c) => c.id == 'jumua-dorud').firstOrNull ??
          TasbihCounter(
            id: 'jumua-dorud',
            name: 'দরূদ শরীফ',
            arabic: 'اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ',
            lapLimit: 100,
          );
    } catch (_) {
      _dorud = null;
    }
  }

  void _tapDorud() {
    final d = _dorud;
    if (d == null) return;
    HapticFeedback.lightImpact();
    d.count++;
    if (d.count >= d.lapLimit) {
      d.count = 0;
      d.rounds++;
    }
    TasbihStore.saveCounter(d);
    TasbihStore.recordCount(d, 1);
    setState(() {});
  }

  Future<void> _openKahf() async {
    final surahs = await DeenSeed.surahs();
    final kahf = surahs.where((s) => s.index == 18).firstOrNull;
    if (!mounted) return;
    if (kahf == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'কুরআনের data এখনো download হয়নি — দ্বীন থেকে নামিয়ে নিন',
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push(FadeRoute(SurahReaderScreen(surah: kahf)));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final now = DateTime.now();
    final done = JumuaAmal.doneFor(_meta, _friday);
    final total = JumuaAmal.items.length;
    final streak = JumuaAmal.streak(_meta, now);
    final times = PrayerDayService.timesFor(_friday);
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          iconTheme: IconThemeData(color: c.textPrimary),
          title: Text(
            'জুমুআর আমল',
            style: TextStyle(
              color: c.textPrimary,
              fontFamily: 'NotoSerifBengali',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
          children: [
            FridayArchCard(
              archHeight: 34,
              padding: const EdgeInsets.fromLTRB(16, 26, 16, 16),
              child: Column(
                children: [
                  Text(
                    'يَوْمُ الْجُمُعَةِ',
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontFamily: 'ScheherazadeNew',
                      fontSize: 30,
                      height: 1.3,
                      color: c.friday ? c.secondary : c.textPrimary,
                    ),
                  ),
                  Text(
                    'জুমুআ মোবারক',
                    style: TextStyle(
                      fontFamily: 'NotoSerifBengali',
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'আজকের আমল ${_bnNum(done.length)}/${_bnNum(total)} শেষ'
                    '${streak > 1 ? ' · টানা ${_bnNum(streak)} জুমুআ' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  FridayProgressBar(
                    fraction: total == 0 ? 0 : done.length / total,
                    color: c.friday ? c.secondary : c.primary,
                    track: c.textPrimary.withValues(alpha: 0.14),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            for (final item in JumuaAmal.items) ...[
              _amalRow(c, item, done.contains(item.id)),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: FridayArchCard(
                    onTap: _openKahf,
                    padding: const EdgeInsets.fromLTRB(12, 20, 12, 14),
                    child: Column(
                      children: [
                        const Text('📖', style: TextStyle(fontSize: 24)),
                        const SizedBox(height: 4),
                        Text(
                          'সূরা কাহফ পড়ুন',
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          '১১০ আয়াত',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FridayArchCard(
                    onTap: _tapDorud,
                    padding: const EdgeInsets.fromLTRB(12, 20, 12, 14),
                    child: Column(
                      children: [
                        Text(
                          _dorud == null ? '—' : _bnNum(_dorud!.total),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: c.friday ? c.secondary : c.primary,
                          ),
                        ),
                        Text(
                          'দরুদ counter — চাপ দিন',
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        GestureDetector(
                          onTap: () async {
                            await Navigator.of(context)
                                .push(FadeRoute(const TasbihScreen()));
                            if (mounted) {
                              _loadDorud();
                              setState(() {});
                            }
                          },
                          child: Text(
                            'স্মার্ট তাসবিহ খুলুন ›',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _duaTimeCard(c, now, times.asr, times.maghrib),
            const SizedBox(height: 12),
            FridayArchCard(
              padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'জুমুআর গুরুত্ব',
                    style: TextStyle(
                      fontFamily: 'NotoSerifBengali',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'خَيْرُ يَوْمٍ طَلَعَتْ عَلَيْهِ الشَّمْسُ يَوْمُ الْجُمُعَةِ',
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'ScheherazadeNew',
                      fontSize: 20,
                      height: 1.6,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '“সূর্য উদিত হয়েছে এমন দিনগুলোর মধ্যে জুমুআর দিনই সর্বোত্তম।”',
                    style: TextStyle(fontSize: 13, color: c.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '— সহীহ মুসলিম ৮৫৪',
                    style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _amalRow(AppColors c, JumuaAmalItem item, bool done) {
    return FridayArchCard(
      archHeight: 14,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      onTap: () async {
        await JumuaAmal.toggle(_meta, _friday, item.id);
        if (mounted) setState(() {});
      },
      child: Row(
        children: [
          Text(item.emoji, style: const TextStyle(fontSize: 20)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                    decoration: done ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(
                  item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done
                  ? (c.friday ? c.secondary : c.primary)
                  : Colors.transparent,
              border: Border.all(
                color: done
                    ? (c.friday ? c.secondary : c.primary)
                    : c.textSecondary.withValues(alpha: 0.5),
                width: 1.4,
              ),
            ),
            child: done
                ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                : null,
          ),
        ],
      ),
    );
  }

  Widget _duaTimeCard(
    AppColors c,
    DateTime now,
    DateTime asr,
    DateTime maghrib,
  ) {
    final String line;
    if (now.isBefore(asr)) {
      final d = asr.difference(now);
      line =
          'দুআ কবুলের সময় শুরু হতে বাকি '
          '${_bnNum(d.inHours)} ঘণ্টা ${_bnNum(d.inMinutes % 60)} মিনিট';
    } else if (now.isBefore(maghrib)) {
      final d = maghrib.difference(now);
      line =
          'এখন দুআ কবুলের সময় — মাগরিবের বাকি '
          '${_bnNum(d.inHours)} ঘণ্টা ${_bnNum(d.inMinutes % 60)} মিনিট';
    } else {
      line = 'আজকের দুআ কবুলের সময় শেষ — আগামী জুমুআয় আবার';
    }
    return FridayArchCard(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
      child: Row(
        children: [
          const Text('🌇', style: TextStyle(fontSize: 22)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'দুআ কবুলের সময়',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  'আসর ${_bnTime(asr)} — মাগরিব ${_bnTime(maghrib)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
                Text(
                  line,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: c.textPrimary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/services.dart';

import 'alarm_center.dart';
import 'deen_store.dart';
import 'ramadan.dart';
import 'prayer_day_service.dart';

/// Schedules the native full-screen prayer alarm (and auto-silent) for
/// waqt starts, forbidden-time starts, and — in Ramadan — sehri end and
/// iftar. All events share one native receiver/activity, so Ramadan
/// needs no separate machinery.
///
/// Settings live in [DeenStore]: style (full-screen vs heads-up),
/// per-event toggles, auto-silent mode and duration.
abstract final class PrayerAlarmService {
  static const _channel = MethodChannel('lifeos/alarm');

  // ID ranges, clear of prayer notifications (200000+) and task
  // reminders (300000+).
  static const _waqtBase = 400000;
  static const _forbiddenBase = 410000;
  static const _ramadanBase = 420000;
  static const _ramadanBeforeBase = 425000;
  static const _moonEveId = 426000;
  static const _silentBase = 430000;
  static const _days = 7;

  static Future<void> _schedule({
    required int id,
    required DateTime when,
    required String title,
    required String body,
    required String kind,
  }) async {
    if (!when.isAfter(DateTime.now())) return;
    try {
      await _channel.invokeMethod('schedule', {
        'id': id,
        'epochMillis': when.millisecondsSinceEpoch,
        'title': title,
        'body': body,
        'fullScreen': DeenStore.alarmFullScreen,
        'kind': kind,
      });
    } on PlatformException {
      // Alarm is best-effort; never break the app.
    } on MissingPluginException {
      // Non-Android / tests.
    }
  }

  static Future<void> _cancel(int id) async {
    try {
      await _channel.invokeMethod('cancel', {'id': id});
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  static Future<bool> dndGranted() async {
    try {
      return await _channel.invokeMethod<bool>('dndGranted') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> openDndSettings() async {
    try {
      await _channel.invokeMethod('openDndSettings');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  static Future<bool> fullScreenAllowed() async {
    try {
      return await _channel.invokeMethod<bool>('fullScreenAllowed') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> openFullScreenSettings() async {
    try {
      await _channel.invokeMethod('openFullScreenSettings');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  /// Rebuilds the next [_days] days of alarms from current settings.
  /// Called on app start and whenever settings/location change.
  ///
  /// প্রতি id-র cancel→schedule ক্রম ঠিক রেখে সব কাজ Future.wait দিয়ে
  /// সমান্তরালে চলে (আগে শতাধিক platform call একটার পর একটা await
  /// হতো)। ID গুলো আলাদা, তাই আচরণ বদলায় না — শুধু দ্রুত হয়।
  static Future<void> rescheduleAll() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final silentMode = DeenStore.autoSilentMode; // off|vibrate|silent
    final silentMinutes = DeenStore.autoSilentMinutes; // 0 = whole waqt
    final notifEnabled = DeenStore.notifEnabled;
    final jobs = <Future<void>>[];

    for (var day = 0; day < _days; day++) {
      final date = today.add(Duration(days: day));
      final windows = PrayerDayService.windowsFor(date);
      final forbidden = PrayerDayService.forbiddenFor(date);

      for (var i = 0; i < windows.length; i++) {
        final window = windows[i];
        final waqtId = _waqtBase + day * 10 + i;
        final silentId = _silentBase + day * 20 + i * 2;
        final waqtOn =
            notifEnabled &&
            DeenStore.waqtEnabled(window.kind.name) &&
            DeenStore.alarmWaqt;
        final silentOn =
            silentMode != 'off' && DeenStore.waqtEnabled(window.kind.name);
        jobs.add(() async {
          await Future.wait([
            _cancel(waqtId),
            _cancel(silentId),
            _cancel(silentId + 1),
          ]);
          await Future.wait([
            if (waqtOn)
              _schedule(
                id: waqtId,
                when: window.start,
                title: '${window.name}ের সময় হয়েছে',
                body: 'এখন ${window.name}ের নামাজ আদায়ের সময়।',
                kind: 'waqt',
              ),
            if (silentOn) ...[
              // Title carries the mode for silentStart (native reads it).
              _schedule(
                id: silentId,
                when: window.start,
                title: silentMode,
                body: '',
                kind: 'silentStart',
              ),
              _schedule(
                id: silentId + 1,
                when: () {
                  final end = silentMinutes > 0
                      ? window.start.add(Duration(minutes: silentMinutes))
                      : window.end;
                  return end.isAfter(window.end) ? window.end : end;
                }(),
                title: '',
                body: '',
                kind: 'silentEnd',
              ),
            ],
          ]);
        }());
      }

      for (var i = 0; i < forbidden.length; i++) {
        final window = forbidden[i];
        final id = _forbiddenBase + day * 10 + i;
        final on = notifEnabled && DeenStore.alarmForbidden;
        jobs.add(() async {
          await _cancel(id);
          if (!on) return;
          await _schedule(
            id: id,
            when: window.start,
            title: 'নিষিদ্ধ সময়',
            body:
                '${window.name} — এ সময়ে সালাত আদায় নিষিদ্ধ '
                '(আজকের আসর ব্যতীত)।',
            kind: 'forbidden',
          );
        }());
      }
    }

    // Ramadan: sehri end + iftar (চাঁদ-সমন্বিত তালিকা), তার আগে
    // মনে করানো (settings-এ মিনিট/বন্ধ), আর শুরুর আগের সন্ধ্যায়
    // চাঁদ দেখার মনে করানো — সবই একই full-screen alarm ব্যবস্থায়।
    final ramadan = PrayerDayService.ramadanSchedule(now: now);
    for (var i = 0; i < ramadan.length; i++) {
      final day = ramadan[i];
      final sehriId = _ramadanBase + i * 2;
      final beforeId = _ramadanBeforeBase + i * 2;
      final on = notifEnabled && DeenStore.alarmRamadan;
      jobs.add(() async {
        await Future.wait([
          _cancel(sehriId),
          _cancel(sehriId + 1),
          _cancel(beforeId),
          _cancel(beforeId + 1),
        ]);
        if (!on) return;
        await Future.wait([
          _schedule(
            id: sehriId,
            when: day.sehriEnd,
            title: 'সেহরির সময় শেষ',
            body: 'আজ ${day.day} রমজান — এখন ফজরের সময়।',
            kind: 'sehri',
          ),
          _schedule(
            id: sehriId + 1,
            when: day.iftar,
            title: 'ইফতারের সময় হয়েছে',
            body: 'আজ ${day.day} রমজান — মাগরিবের আজান হয়েছে।',
            kind: 'iftar',
          ),
          if (Ramadan.sehriBeforeOn)
            _schedule(
              id: beforeId,
              when: day.sehriEnd.subtract(
                Duration(minutes: Ramadan.sehriBeforeMin),
              ),
              title: 'সেহরির সময় শেষ হতে চলেছে',
              body:
                  'আর ${Ramadan.sehriBeforeMin} মিনিট — '
                  '${day.day} রমজানের সেহরি শেষ করুন।',
              kind: 'sehriBefore',
            ),
          if (Ramadan.iftarBeforeOn)
            _schedule(
              id: beforeId + 1,
              when: day.iftar.subtract(
                Duration(minutes: Ramadan.iftarBeforeMin),
              ),
              title: 'ইফতারের সময় ঘনিয়ে এসেছে',
              body:
                  'আর ${Ramadan.iftarBeforeMin} মিনিট — '
                  '${day.day} রমজানের ইফতার ও দুআর প্রস্তুতি নিন।',
              kind: 'iftarBefore',
            ),
        ]);
      }());
    }
    // চাঁদ দেখার সন্ধ্যা: রমজান শুরুর আগের দিন মাগরিবে মনে করানো।
    jobs.add(() async {
      await _cancel(_moonEveId);
      if (!(notifEnabled && DeenStore.alarmRamadan)) return;
      final year = Ramadan.yearFor(now);
      final eve = Ramadan.startOf(year).subtract(const Duration(days: 1));
      await _schedule(
        id: _moonEveId,
        when: PrayerDayService.timesFor(eve).maghrib,
        title: '🌙 রমজানের চাঁদ দেখুন',
        body:
            'আজ সন্ধ্যায় চাঁদ দেখা গেলে কাল থেকে রমজান। '
            'তারিখ বদলালে অ্যাপে ±১ দিন ঠিক করে নিন।',
        kind: 'moonEve',
      );
    }());

    await Future.wait(jobs);
    // ওয়াক্ত-আগে/তাহাজ্জুদ/নিজের অ্যালার্ম একই সঙ্গে হালনাগাদ।
    await AlarmCenter.reschedule();
  }
}

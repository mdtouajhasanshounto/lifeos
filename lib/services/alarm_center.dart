/// স্মার্ট অ্যালার্ম কেন্দ্র: ওয়াক্তের আগে মনে করানো, তাহাজ্জুদ, নিজের
/// অ্যালার্ম, wake-up mission পছন্দ ও ঘুমের হিসাব।
///
/// বাজানোর কাজ বিদ্যমান native ব্যবস্থাই করে (`lifeos/alarm` channel,
/// PrayerAlarm.kt) — এখানে শুধু সময় হিসাব ও schedule। ওয়াক্ত শুরুর
/// অ্যালার্ম ও রমজানের সেহরি/ইফতার আগের মতোই PrayerAlarmService-এর;
/// এখানে সেগুলোর দ্বিগুণ schedule হয় না (সেহরির toggle একই
/// Ramadan settings-এ লেখে)।
library;

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

import 'deen_store.dart';
import 'prayer_day_service.dart';

/// নিজের বসানো একটা অ্যালার্ম।
class CustomAlarm {
  final String id;
  final String label;
  final int hour;
  final int minute;

  /// সপ্তাহের দিন (DateTime.weekday: 1=সোম … 7=রবি); খালি = প্রতিদিন।
  final List<int> days;
  final bool on;

  const CustomAlarm({
    required this.id,
    required this.label,
    required this.hour,
    required this.minute,
    this.days = const [],
    this.on = true,
  });

  Map<String, Object?> toMap() => {
    'id': id,
    'label': label,
    'hour': hour,
    'minute': minute,
    'days': days,
    'on': on,
  };

  factory CustomAlarm.fromMap(Map<dynamic, dynamic> m) => CustomAlarm(
    id: '${m['id'] ?? ''}',
    label: '${m['label'] ?? 'অ্যালার্ম'}',
    hour: ((m['hour'] as num?)?.toInt() ?? 5).clamp(0, 23),
    minute: ((m['minute'] as num?)?.toInt() ?? 0).clamp(0, 59),
    days: [
      for (final d in (m['days'] as List? ?? const []))
        if (d is num) d.toInt().clamp(1, 7),
    ],
    on: m['on'] != false,
  );

  CustomAlarm copyWith({
    String? label,
    int? hour,
    int? minute,
    List<int>? days,
    bool? on,
  }) => CustomAlarm(
    id: id,
    label: label ?? this.label,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    days: days ?? this.days,
    on: on ?? this.on,
  );

  /// [from]-এর পরের প্রথম বাজার সময়; বন্ধ থাকলে null।
  DateTime? nextFrom(DateTime from) {
    if (!on) return null;
    for (var i = 0; i < 8; i++) {
      final d = DateTime(from.year, from.month, from.day + i, hour, minute);
      if (!d.isAfter(from)) continue;
      if (days.isNotEmpty && !days.contains(d.weekday)) continue;
      return d;
    }
    return null;
  }
}

/// এক রাতের ঘুমের লেখা। [source] 'manual' = নিজে লিখেছেন,
/// 'estimate' = অ্যাপের অনুমান (সৎভাবে আলাদা করে দেখানো হয়)।
class SleepEntry {
  final int minutes;
  final String source;
  const SleepEntry(this.minutes, this.source);
}

abstract final class AlarmCenter {
  static const _channel = MethodChannel('lifeos/alarm');
  static const _key = 'alarm_center';

  // ID পরিসর: ওয়াক্ত 400000+, নিষিদ্ধ 410000+, রমজান 420000+,
  // auto-silent 430000+ — এখানে 440000 থেকে।
  static const _waqtBeforeBase = 440000;
  static const _tahajjudBase = 450000;
  static const _customBase = 460000;
  static const _testId = 469999;
  static const _days = 7;

  static const waqtKeys = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];
  static const waqtNames = {
    'fajr': 'ফজর',
    'dhuhr': 'যোহর',
    'asr': 'আসর',
    'maghrib': 'মাগরিব',
    'isha': 'ইশা',
  };

  static Box get _box => Hive.box('deen_settings');

  static Map<String, Object?> _load() {
    final raw = _box.get(_key);
    if (raw is Map) return raw.map((k, v) => MapEntry('$k', v));
    return {};
  }

  static Future<void> _save(Map<String, Object?> data) =>
      _box.put(_key, data);

  // ─── ওয়াক্তের আগে ──────────────────────────────────────────────────
  static ({bool on, int minutes}) waqtBefore(String waqt) {
    final all = _load()['waqtBefore'];
    if (all is Map && all[waqt] is Map) {
      final m = all[waqt] as Map;
      return (
        on: m['on'] == true,
        minutes: ((m['min'] as num?)?.toInt() ?? 10).clamp(1, 120),
      );
    }
    // ফজরে আগে থেকে মনে করানো চালু থাকে, বাকি বন্ধ।
    return (on: waqt == 'fajr', minutes: 10);
  }

  static Future<void> setWaqtBefore(
    String waqt, {
    bool? on,
    int? minutes,
  }) async {
    final data = _load();
    final all = data['waqtBefore'] is Map
        ? (data['waqtBefore'] as Map).map((k, v) => MapEntry('$k', v))
        : <String, Object?>{};
    final cur = waqtBefore(waqt);
    all[waqt] = {
      'on': on ?? cur.on,
      'min': (minutes ?? cur.minutes).clamp(1, 120),
    };
    data['waqtBefore'] = all;
    await _save(data);
  }

  // ─── তাহাজ্জুদ ──────────────────────────────────────────────────────
  static bool get tahajjudOn => _load()['tahajjudOn'] == true;
  static int get tahajjudMinutes =>
      ((_load()['tahajjudMin'] as num?)?.toInt() ?? 60).clamp(15, 240);

  static Future<void> setTahajjud({bool? on, int? minutes}) async {
    final data = _load();
    if (on != null) data['tahajjudOn'] = on;
    if (minutes != null) data['tahajjudMin'] = minutes.clamp(15, 240);
    await _save(data);
  }

  // ─── Mission / snooze / শব্দ ───────────────────────────────────────
  /// 'zikr' | 'math' | 'ayah' | 'none'
  static String get mission => '${_load()['mission'] ?? 'zikr'}';
  static int get snoozeMinutes =>
      ((_load()['snoozeMin'] as num?)?.toInt() ?? 5).clamp(1, 30);
  static bool get escalate => _load()['escalate'] != false;

  static Future<void> setMissionPrefs({
    String? mission,
    int? snoozeMinutes,
    bool? escalate,
  }) async {
    final data = _load();
    if (mission != null) data['mission'] = mission;
    if (snoozeMinutes != null) {
      data['snoozeMin'] = snoozeMinutes.clamp(1, 30);
    }
    if (escalate != null) data['escalate'] = escalate;
    await _save(data);
  }

  // ─── নিজের অ্যালার্ম ────────────────────────────────────────────────
  static List<CustomAlarm> get customAlarms {
    final raw = _load()['custom'];
    if (raw is! List) return const [];
    return [
      for (final e in raw)
        if (e is Map) CustomAlarm.fromMap(e),
    ];
  }

  static Future<void> saveCustomAlarms(List<CustomAlarm> alarms) async {
    final data = _load();
    data['custom'] = [for (final a in alarms) a.toMap()];
    await _save(data);
  }

  // ─── ঘুমের হিসাব ───────────────────────────────────────────────────
  static int get sleepGoalMinutes =>
      ((_load()['sleepGoalMin'] as num?)?.toInt() ?? 420).clamp(240, 600);

  static Future<void> setSleepGoal(int minutes) async {
    final data = _load();
    data['sleepGoalMin'] = minutes.clamp(240, 600);
    await _save(data);
  }

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// [date] রাতে শেষ হওয়া ঘুম (অর্থাৎ ওই তারিখ সকালে ওঠা পর্যন্ত)।
  static SleepEntry? sleepOn(DateTime date) {
    final log = _load()['sleepLog'];
    if (log is! Map) return null;
    final e = log[_dateKey(date)];
    if (e is! Map) return null;
    return SleepEntry(
      ((e['min'] as num?)?.toInt() ?? 0),
      '${e['source'] ?? 'manual'}',
    );
  }

  static Future<void> logSleep(
    DateTime wakeDate, {
    required int minutes,
    String source = 'manual',
  }) async {
    final data = _load();
    final log = data['sleepLog'] is Map
        ? (data['sleepLog'] as Map).map((k, v) => MapEntry('$k', v))
        : <String, Object?>{};
    log[_dateKey(wakeDate)] = {
      'min': minutes.clamp(0, 1440),
      'source': source,
    };
    // শেষ ৯০ দিনের বেশি রাখা হয় না।
    if (log.length > 90) {
      final keys = log.keys.toList()..sort();
      for (final k in keys.take(log.length - 90)) {
        log.remove(k);
      }
    }
    data['sleepLog'] = log;
    await _save(data);
  }

  /// ঘুমানোর ও ওঠার সময় থেকে মিনিট (মাঝরাত পেরোলেও ঠিক)।
  static int sleepMinutesBetween({
    required int bedHour,
    required int bedMinute,
    required int wakeHour,
    required int wakeMinute,
  }) {
    var bed = bedHour * 60 + bedMinute;
    var wake = wakeHour * 60 + wakeMinute;
    if (wake <= bed) wake += 1440;
    return wake - bed;
  }

  /// শেষ ৭ দিনের ঘুম (আজসহ), পুরোনো থেকে নতুন; না লেখা দিনে null।
  static List<({DateTime date, SleepEntry? entry})> lastWeek(
    DateTime today,
  ) => [
    for (var i = 6; i >= 0; i--)
      (
        date: DateTime(today.year, today.month, today.day - i),
        entry: sleepOn(DateTime(today.year, today.month, today.day - i)),
      ),
  ];

  /// আজ রাতে [bedTime]-এ ঘুমালে আগামী ফজরের আগে কত মিনিট ঘুম হবে।
  static int sleepBeforeFajr(DateTime bedTime) {
    final tomorrow = bedTime.add(const Duration(days: 1));
    final fajr = PrayerDayService.windowsFor(tomorrow).first.start;
    final diff = fajr.difference(bedTime).inMinutes;
    return diff < 0 ? 0 : diff;
  }

  // ─── Permission (সৎ বার্তার জন্য আসল অবস্থা) ───────────────────────
  static Future<bool> exactAlarmAllowed() async {
    try {
      return await _channel.invokeMethod<bool>('exactAlarmAllowed') ?? true;
    } on PlatformException {
      return true;
    } on MissingPluginException {
      return true;
    }
  }

  static Future<void> openExactAlarmSettings() async {
    try {
      await _channel.invokeMethod('openExactAlarmSettings');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  /// true হলে ব্যাটারি সাশ্রয় অ্যাপকে আটকে রাখতে পারে।
  static Future<bool> batteryOptimized() async {
    try {
      return await _channel.invokeMethod<bool>('batteryOptimized') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> openBatterySettings() async {
    try {
      await _channel.invokeMethod('openBatterySettings');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  // ─── Schedule ──────────────────────────────────────────────────────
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
        'mission': mission,
        'snoozeMin': snoozeMinutes,
        'escalate': escalate,
      });
    } on PlatformException {
      // best-effort
    } on MissingPluginException {
      // tests / non-Android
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

  /// পরের অ্যালার্ম (পর্দায় দেখানোর জন্য): সময় + নাম।
  static ({DateTime when, String label})? nextAlarm(DateTime now) {
    final candidates = <({DateTime when, String label})>[];
    for (var day = 0; day < 2; day++) {
      final date = DateTime(now.year, now.month, now.day + day);
      for (final w in PrayerDayService.windowsFor(date)) {
        final pref = waqtBefore(w.kind.name);
        if (!pref.on) continue;
        final when = w.start.subtract(Duration(minutes: pref.minutes));
        if (when.isAfter(now)) {
          candidates.add((when: when, label: '${w.name}ের আগে'));
        }
      }
      if (tahajjudOn) {
        final fajr = PrayerDayService.windowsFor(date).first.start;
        final when = fajr.subtract(Duration(minutes: tahajjudMinutes));
        if (when.isAfter(now)) {
          candidates.add((when: when, label: 'তাহাজ্জুদ'));
        }
      }
    }
    for (final a in customAlarms) {
      final next = a.nextFrom(now);
      if (next != null) candidates.add((when: next, label: a.label));
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => a.when.compareTo(b.when));
    return candidates.first;
  }

  /// আগামী ৭ দিনের ওয়াক্ত-আগে/তাহাজ্জুদ/নিজের অ্যালার্ম আবার বসায়।
  /// PrayerAlarmService.rescheduleAll-এর শেষে ডাকা হয়, যাতে সব
  /// পথে (app start, settings বদল) একসঙ্গে হালনাগাদ থাকে।
  static Future<void> reschedule() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final jobs = <Future<void>>[];

    for (var day = 0; day < _days; day++) {
      final date = today.add(Duration(days: day));
      final windows = PrayerDayService.windowsFor(date);
      for (var i = 0; i < windows.length; i++) {
        final w = windows[i];
        final id = _waqtBeforeBase + day * 10 + i;
        final pref = waqtBefore(w.kind.name);
        jobs.add(() async {
          await _cancel(id);
          if (!pref.on || !DeenStore.notifEnabled) return;
          await _schedule(
            id: id,
            when: w.start.subtract(Duration(minutes: pref.minutes)),
            title: '${w.name}ের আর ${pref.minutes} মিনিট',
            body: '${w.name}ের নামাজের প্রস্তুতি নিন।',
            kind: 'waqtBefore',
          );
        }());
      }
      final tahajjudId = _tahajjudBase + day;
      jobs.add(() async {
        await _cancel(tahajjudId);
        if (!tahajjudOn || !DeenStore.notifEnabled) return;
        final fajr = windows.first.start;
        await _schedule(
          id: tahajjudId,
          when: fajr.subtract(Duration(minutes: tahajjudMinutes)),
          title: 'তাহাজ্জুদের সময়',
          body: 'ফজরের আর $tahajjudMinutes মিনিট — রাতের নামাজের সময়।',
          kind: 'tahajjud',
        );
      }());
    }

    final alarms = customAlarms;
    // পুরোনো custom schedule মুছে নতুন করে (সর্বোচ্চ ২০টা ধরে)।
    for (var slot = 0; slot < 20; slot++) {
      for (var day = 0; day < _days; day++) {
        final id = _customBase + slot * 10 + day;
        final alarm = slot < alarms.length ? alarms[slot] : null;
        jobs.add(() async {
          await _cancel(id);
          if (alarm == null || !alarm.on) return;
          final date = today.add(Duration(days: day));
          if (alarm.days.isNotEmpty && !alarm.days.contains(date.weekday)) {
            return;
          }
          await _schedule(
            id: id,
            when: DateTime(
              date.year,
              date.month,
              date.day,
              alarm.hour,
              alarm.minute,
            ),
            title: alarm.label,
            body: 'আপনার বসানো অ্যালার্ম বাজছে।',
            kind: 'custom',
          );
        }());
      }
    }

    await Future.wait(jobs);
  }

  /// Mission পরীক্ষা: ৫ সেকেন্ড পরে একটা অ্যালার্ম বাজায়।
  static Future<void> testAlarm() => _schedule(
    id: _testId,
    when: DateTime.now().add(const Duration(seconds: 5)),
    title: 'পরীক্ষামূলক অ্যালার্ম',
    body: 'Mission শেষ করে বন্ধ করুন।',
    kind: 'custom',
  );
}

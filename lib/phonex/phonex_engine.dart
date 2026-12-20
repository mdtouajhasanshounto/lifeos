import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

class PxEvent {
  final int id;
  final int ts;
  final String type;
  final String? pkg;
  final String? extra;

  const PxEvent({
    required this.id,
    required this.ts,
    required this.type,
    this.pkg,
    this.extra,
  });

  factory PxEvent.fromMap(Map<String, dynamic> m) => PxEvent(
    id: (m['id'] as int?) ?? 0,
    ts: (m['ts'] as num?)?.toInt() ?? 0,
    type: (m['type'] as String?) ?? '',
    pkg: m['pkg'] as String?,
    extra: m['extra'] as String?,
  );
}

class ChargeSession {
  final int startTs;
  final int endTs;
  final int? startPercent;
  final int? endPercent;

  const ChargeSession({
    required this.startTs,
    required this.endTs,
    this.startPercent,
    this.endPercent,
  });

  int get durationSec => max(0, (endTs - startTs) ~/ 1000);
}

class ScreenSession {
  final int startTs;
  final int endTs;

  const ScreenSession({required this.startTs, required this.endTs});

  int get durationSec => max(0, (endTs - startTs) ~/ 1000);
}

class BatteryPoint {
  final int ts;
  final int percent;
  final double tempC;
  final bool charging;

  const BatteryPoint({
    required this.ts,
    required this.percent,
    required this.tempC,
    required this.charging,
  });
}

class CallEntry {
  final String number;
  final int type; // 1 incoming, 2 outgoing, 3 missed, 4 voicemail, 5 rejected
  final int durationSec;
  final int date;

  const CallEntry({
    required this.number,
    required this.type,
    required this.durationSec,
    required this.date,
  });

  factory CallEntry.fromMap(Map<String, dynamic> m) => CallEntry(
    number: (m['number'] as String?) ?? '',
    type: (m['type'] as num?)?.toInt() ?? 0,
    durationSec: (m['duration'] as num?)?.toInt() ?? 0,
    date: (m['date'] as num?)?.toInt() ?? 0,
  );
}

class AppUsage {
  final String pkg;
  final int totalTimeSec;
  final int lastTimeMs;

  const AppUsage({
    required this.pkg,
    required this.totalTimeSec,
    required this.lastTimeMs,
  });

  factory AppUsage.fromMap(Map<String, dynamic> m) => AppUsage(
    pkg: (m['pkg'] as String?) ?? '',
    totalTimeSec: ((m['totalTime'] as num?)?.toInt() ?? 0) ~/ 1000,
    lastTimeMs: (m['lastTime'] as num?)?.toInt() ?? 0,
  );
}

class InstalledApp {
  final String pkg;
  final String label;

  /// PackageManager থেকে আসা আসল icon (PNG bytes), না পেলে null।
  final Uint8List? iconPng;

  const InstalledApp({required this.pkg, required this.label, this.iconPng});

  factory InstalledApp.fromMap(Map<String, dynamic> m) => InstalledApp(
    pkg: (m['pkg'] as String?) ?? '',
    label: (m['label'] as String?) ?? '',
    iconPng: decodeIconPng(m['iconPng']),
  );
}

Uint8List? decodeIconPng(dynamic v) {
  if (v is! String || v.isEmpty) return null;
  try {
    return base64Decode(v);
  } catch (_) {
    return null;
  }
}

class AppLimit {
  final String pkg;
  final int minutes;
  final String action; // warn | lock
  const AppLimit({
    required this.pkg,
    required this.minutes,
    this.action = 'warn',
  });
  factory AppLimit.fromMap(Map<String, dynamic> m) => AppLimit(
    pkg: (m['pkg'] as String?) ?? '',
    minutes: (m['minutes'] as num?)?.toInt() ?? 0,
    action: (m['action'] as String?) ?? 'warn',
  );
}

class FocusRule {
  final int id;
  final String pkg;
  final int startMin;
  final int endMin;
  final int daysMask; // bit 0 = রবিবার
  final bool enabled;
  final String? label;
  const FocusRule({
    required this.id,
    required this.pkg,
    required this.startMin,
    required this.endMin,
    this.daysMask = 127,
    this.enabled = true,
    this.label,
  });
  factory FocusRule.fromMap(Map<String, dynamic> m) => FocusRule(
    id: (m['id'] as num?)?.toInt() ?? 0,
    pkg: (m['pkg'] as String?) ?? '',
    startMin: (m['startMin'] as num?)?.toInt() ?? 0,
    endMin: (m['endMin'] as num?)?.toInt() ?? 0,
    daysMask: (m['daysMask'] as num?)?.toInt() ?? 127,
    enabled: m['enabled'] == true,
    label: m['label'] as String?,
  );

  bool activeAt(DateTime now) {
    if (!enabled) return false;
    // Dart weekday: সোম=1..রবি=7 → bit 0=রবি
    final dayBit = 1 << (now.weekday % 7);
    if (daysMask & dayBit == 0) return false;
    final minute = now.hour * 60 + now.minute;
    if (startMin == endMin) return true;
    if (startMin < endMin) return minute >= startMin && minute < endMin;
    return minute >= startMin || minute < endMin;
  }
}

enum LockDecision { none, pin, focus, limit }

/// Lock হবে কিনা তার বিশুদ্ধ logic — native AppLockService একই নিয়ম মানে।
LockDecision lockDecision({
  required bool hasPinLock,
  required bool focusActive,
  required bool limitExceeded,
  required int unlockUntilMs,
  required int nowMs,
}) {
  if (unlockUntilMs > nowMs) return LockDecision.none;
  if (focusActive) return LockDecision.focus;
  if (limitExceeded) return LockDecision.limit;
  if (hasPinLock) return LockDecision.pin;
  return LockDecision.none;
}

class LimitState {
  final int usedSec;
  final int limitSec;
  const LimitState({required this.usedSec, required this.limitSec});
  double get fraction => limitSec <= 0 ? 0 : (usedSec / limitSec).clamp(0, 1);
  bool get exceeded => limitSec > 0 && usedSec >= limitSec;
  bool get nearLimit => limitSec > 0 && !exceeded && fraction >= 0.8;
  int get remainingSec => max(0, limitSec - usedSec);
}

LimitState limitStateFor(AppUsage? usage, AppLimit? limit) => LimitState(
  usedSec: usage?.totalTimeSec ?? 0,
  limitSec: (limit?.minutes ?? 0) * 60,
);

class WeeklyReport {
  final int thisWeekSec;
  final int lastWeekSec;
  final String? topIncreasedPkg;
  final int topIncreaseSec;
  final int nightSec;
  final int unlocks;
  const WeeklyReport({
    required this.thisWeekSec,
    required this.lastWeekSec,
    this.topIncreasedPkg,
    this.topIncreaseSec = 0,
    this.nightSec = 0,
    this.unlocks = 0,
  });
  int get changeSec => thisWeekSec - lastWeekSec;
}

WeeklyReport weeklyReport({
  required List<AppUsage> thisWeek,
  required List<AppUsage> lastWeek,
  required List<PxEvent> events,
}) {
  final thisMap = {for (final u in thisWeek) u.pkg: u.totalTimeSec};
  final lastMap = {for (final u in lastWeek) u.pkg: u.totalTimeSec};
  String? topPkg;
  var topInc = 0;
  for (final e in thisMap.entries) {
    final inc = e.value - (lastMap[e.key] ?? 0);
    if (inc > topInc) {
      topInc = inc;
      topPkg = e.key;
    }
  }
  // ঘুমের আগে/রাতে (২২টা–৫টা) screen session-এর সময়।
  var night = 0;
  for (final s in screenSessions(events)) {
    var t = s.startTs;
    while (t < s.endTs) {
      final d = DateTime.fromMillisecondsSinceEpoch(t);
      final nextHour = DateTime(
        d.year,
        d.month,
        d.day,
        d.hour + 1,
      ).millisecondsSinceEpoch;
      final chunkEnd = min(s.endTs, nextHour);
      if (d.hour >= 22 || d.hour < 5) night += (chunkEnd - t) ~/ 1000;
      t = chunkEnd;
    }
  }
  return WeeklyReport(
    thisWeekSec: thisMap.values.fold(0, (a, b) => a + b),
    lastWeekSec: lastMap.values.fold(0, (a, b) => a + b),
    topIncreasedPkg: topPkg,
    topIncreaseSec: topInc,
    nightSec: night,
    unlocks: events.where((e) => e.type == 'unlock').length,
  );
}

String fmtBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String fmtClockMin(int minute) {
  final h = (minute ~/ 60) % 24;
  final m = minute % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

// ─── Parsing helpers ────────────────────────────────────────────────────────

List<BatteryPoint> batterySeries(List<PxEvent> evs) {
  final out = <BatteryPoint>[];
  for (final e in evs) {
    if (e.type != 'battery' || e.extra == null) continue;
    final parts = e.extra!.split(':');
    if (parts.length < 4) continue;
    final level = int.tryParse(parts[0]);
    final scale = int.tryParse(parts[1]);
    final temp = double.tryParse(parts[2]) ?? 0;
    final charging = parts[3] == '1';
    if (level == null || scale == null || scale <= 0) continue;
    out.add(
      BatteryPoint(
        ts: e.ts,
        percent: (level * 100 / scale).round().clamp(0, 100),
        tempC: temp,
        charging: charging,
      ),
    );
  }
  return out;
}

int? nearestPercent(List<BatteryPoint> series, int ts) {
  BatteryPoint? best;
  for (final p in series) {
    if (p.ts > ts) break;
    best = p;
  }
  if (best == null && series.isNotEmpty) best = series.first;
  return best?.percent;
}

int nearestPercentAtOrBefore(List<BatteryPoint> series, int ts) {
  BatteryPoint? best;
  for (final p in series) {
    if (p.ts > ts) break;
    best = p;
  }
  if (best == null && series.isNotEmpty) best = series.first;
  return best?.percent ?? -1;
}

List<ChargeSession> chargeSessions(
  List<PxEvent> evs,
  List<BatteryPoint> series,
) {
  final out = <ChargeSession>[];
  PxEvent? on;
  for (final e in evs) {
    if (e.type == 'charge_on') {
      on = e;
    } else if (e.type == 'charge_off' && on != null) {
      out.add(
        ChargeSession(
          startTs: on.ts,
          endTs: e.ts,
          startPercent: nearestPercent(series, on.ts),
          endPercent: nearestPercent(series, e.ts),
        ),
      );
      on = null;
    }
  }
  return out;
}

List<ScreenSession> screenSessions(List<PxEvent> evs) {
  final out = <ScreenSession>[];
  PxEvent? open;
  for (final e in evs) {
    if (e.type == 'screen_on') {
      open = e;
    } else if (e.type == 'screen_off' && open != null) {
      out.add(ScreenSession(startTs: open.ts, endTs: e.ts));
      open = null;
    }
  }
  if (open != null) {
    out.add(
      ScreenSession(
        startTs: open.ts,
        endTs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }
  return out;
}

Map<String, int> notifCounts(List<PxEvent> evs) {
  final m = <String, int>{};
  for (final e in evs) {
    if (e.type == 'notif' && e.pkg != null) {
      final pkg = e.pkg!;
      m[pkg] = (m[pkg] ?? 0) + 1;
    }
  }
  return m;
}

List<int> notifByHour(List<PxEvent> evs) {
  final hours = List<int>.filled(24, 0);
  for (final e in evs) {
    if (e.type != 'notif') continue;
    final h = DateTime.fromMillisecondsSinceEpoch(e.ts).hour;
    hours[h]++;
  }
  return hours;
}

List<MapEntry<int, String>> networkTimeline(List<PxEvent> evs) {
  final out = <MapEntry<int, String>>[];
  for (final e in evs) {
    if (e.type == 'network' && e.extra != null) {
      out.add(MapEntry(e.ts, e.extra!));
    }
  }
  return out;
}

// ─── Formatting helpers ──────────────────────────────────────────────────────

String fmtShortTime(int ts) {
  final t = DateTime.fromMillisecondsSinceEpoch(ts);
  final h = t.hour.toString().padLeft(2, '0');
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

String fmtDur(int sec) {
  if (sec < 60) return '${sec}s';
  final h = sec ~/ 3600;
  final m = (sec % 3600) ~/ 60;
  if (h > 0) return '${h}h ${m}m';
  return '${m}m';
}

String fmtDurShort(int sec) {
  if (sec < 3600) {
    final m = (sec / 60).round();
    return '${m}m';
  }
  final h = sec / 3600;
  return '${h.toStringAsFixed(1)}h';
}

String limitName(String name, [int len = 16]) {
  if (name.length <= len) return name;
  return '${name.substring(0, len - 1)}…';
}

String medianLabel(String pkg) {
  final parts = pkg.split('.');
  final last = parts.isNotEmpty ? parts.last : pkg;
  const skip = {'app', 'android', 'com', 'lifeos'};
  if (skip.contains(last.toLowerCase())) return pkg;
  final parts2 = last.split(RegExp(r'[ _]'));
  return parts2.isNotEmpty ? parts2.first : pkg;
}

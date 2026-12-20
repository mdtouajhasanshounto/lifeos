import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:lifeos/features/life_tools/life_tools_store.dart';
import 'package:lifeos/services/deen_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// ওষুধ / পানি / জন্মদিন / subscription / document মেয়াদের reminder —
/// নামাজের plugin-ই ভাগ করে ব্যবহার করে (DeenNotifications.init আগে
/// চলতে হবে; main-এর deferred service সেটা করে, তারপর এখানকার
/// [rescheduleAll] ডাকা হয়)।
///
/// Notification id পরিসর 500000+ (নামাজ 200000+, কাজ 300000+,
/// alarm 400000+, তাসবিহ 440000 — সংঘর্ষ নেই)।
abstract final class LifeToolsNotifications {
  static final _p = FlutterLocalNotificationsPlugin();
  static const _base = 500000;
  static const _maxIds = 400;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'life_tools_reminders_v1',
      'জীবনের reminder',
      channelDescription: 'ওষুধ, পানি, জন্মদিন ও নবায়নের স্মরণ',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
    ),
    iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
  );

  static Future<void> _schedule(
    int id,
    String title,
    String body,
    DateTime when, {
    bool daily = false,
  }) async {
    if (!when.isAfter(DateTime.now())) return;
    try {
      await _p.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tz.TZDateTime.from(when.toUtc(), tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: daily ? DateTimeComponents.time : null,
        payload: 'lifetools|reminder',
      );
    } catch (_) {
      // Permission/plugin প্রস্তুত না থাকলে চুপচাপ বাদ — পরের reschedule-এ হবে।
    }
  }

  /// সব reminder নতুন করে সাজায়। পুরনোগুলো আগে cancel।
  static Future<void> rescheduleAll() async {
    await DeenNotifications.init();
    for (var i = 0; i < _maxIds; i++) {
      try {
        await _p.cancel(id: _base + i);
      } catch (_) {}
    }
    var id = _base;
    int nextId() => id++;

    // ওষুধ — প্রতিদিনের সময়গুলো।
    for (final med in LifeTools.listOf('medicines')) {
      if (med['enabled'] == false) continue;
      final name = (med['name'] as String? ?? 'ওষুধ').trim();
      final dose = (med['dose'] as String? ?? '').trim();
      for (final t in (med['times'] as List? ?? const [])) {
        final parts = '$t'.split(':');
        if (parts.length != 2) continue;
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h == null || m == null) continue;
        await _schedule(
          nextId(),
          '💊 ওষুধের সময় — $name',
          dose.isEmpty ? 'ওষুধটা খেয়ে টিক দাও।' : '$dose খেয়ে টিক দাও।',
          ReminderMath.nextDaily(h, m),
          daily: true,
        );
      }
    }

    // পানি — দিনে কয়েকবার।
    final water = LifeTools.mapOf('water');
    if (water['reminder'] == true) {
      final times =
          (water['times'] as List? ??
                  const ['09:00', '13:00', '17:00', '21:00'])
              .map((e) => '$e')
              .toList();
      for (final t in times) {
        final parts = t.split(':');
        if (parts.length != 2) continue;
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h == null || m == null) continue;
        await _schedule(
          nextId(),
          '💧 পানি খাও',
          'এক গ্লাস পানি খেয়ে LifeOS-এ টিক দাও।',
          ReminderMath.nextDaily(h, m),
          daily: true,
        );
      }
    }

    // জন্মদিন / বিশেষ দিন — আগাম জানানো + সেদিন সকালে।
    for (final b in LifeTools.listOf('birthdays')) {
      final month = (b['month'] as num?)?.toInt();
      final day = (b['day'] as num?)?.toInt();
      if (month == null || day == null) continue;
      final name = (b['name'] as String? ?? 'বিশেষ দিন').trim();
      final advance = (b['advanceDays'] as num?)?.toInt() ?? 3;
      final next = ReminderMath.nextBirthday(month, day);
      final morning = DateTime(
        next.date.year,
        next.date.month,
        next.date.day,
        9,
      );
      await _schedule(
        nextId(),
        '🎂 আজ $name',
        'শুভেচ্ছা জানাতে ভুলো না।',
        morning,
      );
      if (advance > 0) {
        await _schedule(
          nextId(),
          '🎂 $name আসছে',
          '${LifeTools.bnNum(advance)} দিন পর — প্রস্তুতি নাও।',
          morning.subtract(Duration(days: advance)),
        );
      }
    }

    // Subscription নবায়ন — ৩ দিন আগে ও সেদিন।
    for (final s in LifeTools.listOf('subscriptions')) {
      if (s['enabled'] == false) continue;
      final last = DateTime.tryParse('${s['lastRenewal'] ?? ''}');
      if (last == null) continue;
      final name = (s['name'] as String? ?? 'Subscription').trim();
      final amount = (s['amount'] as num?)?.toDouble() ?? 0;
      final renewal = ReminderMath.nextRenewal(
        last,
        '${s['cycle'] ?? 'monthly'}',
      );
      final morning = DateTime(renewal.year, renewal.month, renewal.day, 9);
      await _schedule(
        nextId(),
        '🔁 $name নবায়ন আজ',
        '${LifeTools.bnNum(amount.toStringAsFixed(0))} টাকা কাটতে পারে।',
        morning,
      );
      await _schedule(
        nextId(),
        '🔁 $name নবায়ন আসছে',
        '৩ দিন পর ${LifeTools.bnNum(amount.toStringAsFixed(0))} টাকা নবায়ন হবে।',
        morning.subtract(const Duration(days: 3)),
      );
    }

    // Document মেয়াদ — ৩০ ও ৭ দিন আগে।
    for (final d in LifeTools.listOf('vault_docs')) {
      final expiry = DateTime.tryParse('${d['expiry'] ?? ''}');
      if (expiry == null) continue;
      final title = (d['title'] as String? ?? 'Document').trim();
      for (final days in [30, 7]) {
        await _schedule(
          nextId(),
          '🗂️ $title-এর মেয়াদ শেষ হচ্ছে',
          '${LifeTools.bnNum(days)} দিন পর মেয়াদ শেষ — নবায়নের ব্যবস্থা করো।',
          DateTime(
            expiry.year,
            expiry.month,
            expiry.day,
            9,
          ).subtract(Duration(days: days)),
        );
      }
    }
  }
}

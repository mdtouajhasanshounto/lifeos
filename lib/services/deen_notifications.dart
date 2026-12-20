import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:lifeos/features/task_manager/screens/task_details_screen.dart';
import 'package:lifeos/features/task_manager/services/task_reminder_service.dart';
import 'package:lifeos/screens/deen/adhkar_screen.dart';
import 'package:lifeos/screens/deen/salah_screen.dart';
import 'package:lifeos/screens/deen/shibir_report_screen.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/shibir_report.dart';
import 'package:lifeos/screens/deen/calendar_screen.dart';
import 'package:lifeos/screens/deen/zakat_screen.dart';
import 'package:lifeos/services/adhkar_progress.dart';
import 'package:lifeos/services/app_nav.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/hadith_library.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/prayer_alarm_service.dart';
import 'package:lifeos/services/pray_times.dart';
import 'package:lifeos/services/special_days.dart';
import 'package:lifeos/services/zakat.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// নামাজের সময় স্মরণ — offline engine থেকে শিডিউল, ট্যাপে deep link।
/// Guilt-message নেই, কোনোরকম assumption নেই।
class DeenNotifications {
  DeenNotifications._();

  static final FlutterLocalNotificationsPlugin _p =
      FlutterLocalNotificationsPlugin();

  /// Payload থেকে ধরা নামাজ — SalahScreen হাইলাইট করে দেখাবে।
  static String? pendingPrayer;

  static const _scheduleDays = 21;
  static const _idBase = 200000;
  static bool _initialized = false;

  static const _names = <String, String>{
    'fajr': 'ফজর',
    'dhuhr': 'যোহর',
    'asr': 'আসর',
    'maghrib': 'মাগরিব',
    'isha': 'ইশা',
  };

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.UTC);

    const init = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await _p.initialize(
      settings: init,
      onDidReceiveNotificationResponse: _onResponse,
    );

    final launch = await _p.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      _applyPayload(launch?.notificationResponse);
    }

    await _requestPermission();
    await _requestExactAlarms();
  }

  static Future<void> _requestPermission() async {
    final android = _p
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.requestNotificationsPermission();
  }

  /// Android 12+ এ exact alarm না থাকলে নামাজের সময় ± কয়েক মিনিট হোঁচট করে।
  /// তাই না থাকলে সিস্টেম ডায়ালগ দেখাই — চাওয়া না হলে inexact-এ নামে।
  static Future<void> _requestExactAlarms() async {
    final android = _p
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return;
    if (await android.canScheduleExactNotifications() ?? false) return;
    await android.requestExactAlarmsPermission();
  }

  static Future<bool> notificationsEnabled() async {
    final android = _p
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.areNotificationsEnabled() ?? false;
  }

  static Future<bool> exactAllowed() async {
    final android = _p
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.canScheduleExactNotifications() ?? false;
  }

  /// setting বদলালে / অ্যাপ খুললে আবার চালাও — timings হালনাগাদ হয়।
  ///
  /// ২১ দিন × ৫ ওয়াক্তের cancel+schedule আগে একটার পর একটা await হতো
  /// (settings save আটকে থাকত)। এখন প্রতি id-র ভেতরে cancel→schedule
  /// ক্রম ঠিক রেখে সব id সমান্তরালে (Future.wait) চলে — আচরণ একই,
  /// শুধু অপেক্ষা অনেক কম। একটি ব্যর্থ হলে বাকিগুলো থামে না।
  static Future<void> rescheduleAll() async {
    final android = _p
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final useExact = await android?.canScheduleExactNotifications() ?? false;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final notifEnabled = DeenStore.notifEnabled;
    final jobs = <Future<void>>[];

    for (var day = 0; day < _scheduleDays; day++) {
      final date = today.add(Duration(days: day));
      final base = PrayTimesEngine.compute(
        date: date,
        lat: DeenStore.lat,
        lng: DeenStore.lng,
        tzMinutes: DeenStore.tzMinutes,
        method: PrayMethod.fromKey(DeenStore.methodKey),
        asr: AsrJuristic.fromKey(DeenStore.asrKey),
        highLat: HighLatRule.fromKey(DeenStore.highLatKey),
        offsets: DeenStore.offsets,
      );
      final times = PrayTimesEngine.withCustomTimes(
        base,
        date,
        customMinutes: DeenStore.customTimes,
      );

      for (var i = 0; i < DeenStore.prayers.length; i++) {
        final prayer = DeenStore.prayers[i];
        final id = _idBase + day * 10 + i;
        final enabled = notifEnabled && DeenStore.waqtEnabled(prayer);
        tz.TZDateTime? when;
        if (enabled) {
          final wall = times.of(PrayerKind.values[i]);
          if (wall != null) {
            final inst = DateTime.utc(
              wall.year,
              wall.month,
              wall.day,
              wall.hour,
              wall.minute,
            ).subtract(Duration(minutes: DeenStore.tzMinutes.round()));
            final candidate = tz.TZDateTime.from(inst, tz.UTC);
            if (!candidate.isBefore(tz.TZDateTime.now(tz.UTC))) {
              when = candidate;
            }
          }
        }
        jobs.add(() async {
          try {
            // আগের শিডিউল মুছে দাও (disabled হলে যেন থেকে না যায়)
            await _p.cancel(id: id);
            if (when == null) return;
            await _p.zonedSchedule(
              id: id,
              title: '🕌 ${_names[prayer]} এর সময় হয়েছে',
              body: 'এখন নামাজ আদায়ের সময়।',
              scheduledDate: when,
              notificationDetails: _details(),
              androidScheduleMode: useExact
                  ? AndroidScheduleMode.exactAllowWhileIdle
                  : AndroidScheduleMode.inexactAllowWhileIdle,
              payload: _payload(prayer, date),
            );
          } catch (_) {
            // একটি ওয়াক্তের শিডিউল ব্যর্থ হলে বাকিগুলো চলবে।
          }
        }());
      }
    }
    await Future.wait(jobs);
    await _scheduleAdhkarReminders(useExact: useExact);
    final zakatDate = Zakat.loadInput().zakatDate;
    if (zakatDate != null) {
      await scheduleZakatReminder(Zakat.nextDueDate(zakatDate));
    }
    await scheduleSpecialDays();
    await scheduleShibirReminder();
    await scheduleDailyHadith();
    await PrayerAlarmService.rescheduleAll();
  }

  /// 🌅 সকাল-সন্ধ্যার যিকির মনে করানো — ফজর ও আসরের ১৫ মিনিট পর।
  /// আজকের বেলা শেষ হয়ে গেলে আজকেরটা আর আসবে না; settings-এ বন্ধ করা যায়।
  static const _adhkarIdBase = 450000;

  static Future<void> _scheduleAdhkarReminders({required bool useExact}) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final jobs = <Future<void>>[];
    final adhkarItems = await DeenSeed.adhkar().catchError(
      (_) => const <AdhkarItem>[],
    );

    for (var day = 0; day < _scheduleDays; day++) {
      final date = today.add(Duration(days: day));
      final base = PrayTimesEngine.compute(
        date: date,
        lat: DeenStore.lat,
        lng: DeenStore.lng,
        tzMinutes: DeenStore.tzMinutes,
        method: PrayMethod.fromKey(DeenStore.methodKey),
        asr: AsrJuristic.fromKey(DeenStore.asrKey),
        highLat: HighLatRule.fromKey(DeenStore.highLatKey),
        offsets: DeenStore.offsets,
      );
      final times = PrayTimesEngine.withCustomTimes(
        base,
        date,
        customMinutes: DeenStore.customTimes,
      );

      for (final (i, period, start) in <(int, AdhkarPeriod, DateTime)>[
        (0, AdhkarPeriod.morning, times.fajr),
        (1, AdhkarPeriod.evening, times.asr),
      ]) {
        final id = _adhkarIdBase + day * 2 + i;
        tz.TZDateTime? when;
        if (AdhkarProgress.reminderEnabled) {
          // আজকের বেলা শেষ হলে আজ আর মনে করাবে না।
          final doneToday =
              day == 0 && AdhkarProgress.periodComplete(period, adhkarItems);
          if (!doneToday) {
            final wall = start.add(const Duration(minutes: 15));
            final inst = DateTime.utc(
              wall.year,
              wall.month,
              wall.day,
              wall.hour,
              wall.minute,
            ).subtract(Duration(minutes: DeenStore.tzMinutes.round()));
            final candidate = tz.TZDateTime.from(inst, tz.UTC);
            if (!candidate.isBefore(tz.TZDateTime.now(tz.UTC))) {
              when = candidate;
            }
          }
        }
        jobs.add(() async {
          try {
            await _p.cancel(id: id);
            if (when == null) return;
            await _p.zonedSchedule(
              id: id,
              title: period == AdhkarPeriod.morning
                  ? '🌅 সকালের যিকির'
                  : '🌙 সন্ধ্যার যিকির',
              body: 'একটা একটা করে পড়ে নিন, কয়েক মিনিটই লাগবে।',
              scheduledDate: when,
              notificationDetails: _adhkarDetails(),
              androidScheduleMode: useExact
                  ? AndroidScheduleMode.exactAllowWhileIdle
                  : AndroidScheduleMode.inexactAllowWhileIdle,
              payload: 'adhkar|${period.name}',
            );
          } catch (_) {
            // একটি ব্যর্থ হলে বাকিগুলো চলবে।
          }
        }());
      }
    }
    await Future.wait(jobs);
  }

  static NotificationDetails _adhkarDetails() {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        'deen_adhkar_v1',
        'সকাল-সন্ধ্যার যিকির',
        channelDescription: 'ফজর ও আসরের পর যিকির মনে করিয়ে দেবে',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        playSound: true,
        enableVibration: true,
      ),
      iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
    );
  }

  // (alarm scheduling is appended in rescheduleAll below)

  static NotificationDetails _details() {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        // ইচ্ছাকৃতভাবে _v2: channel একবার তৈরি হলে আর বদলায় না। আগের channel-এ
        // sound বসানো ছিল না, তাই নতুন id না দিলে ডিভাইসে এখনো নীরব থাকত।
        'deen_salah_v2',
        'নামাজের সময়',
        channelDescription: 'প্রতি ওয়াক্তে সময় স্মরণ করাবে',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        playSound: true,
        enableVibration: true,
        sound: null,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableLights: true,
        ticker: 'নামাজের সময় হয়েছে',
      ),
      iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
    );
  }

  static String _payload(String prayer, DateTime date) =>
      'salah|$prayer|${DeenStore.dayKey(date)}';

  static void _onResponse(NotificationResponse? r) {
    // Taskflow reminders share this plugin/callback: route their payloads
    // to the reminder service instead of opening the Salah screen.
    if ((r?.payload ?? '').startsWith('task|')) {
      _handleTaskPayload(r);
      return;
    }
    if ((r?.payload ?? '').startsWith('zakat|')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nav = AppNav.key.currentState;
        if (nav == null) return;
        nav.push(MaterialPageRoute(builder: (_) => const ZakatScreen()));
      });
      return;
    }
    if ((r?.payload ?? '').startsWith('special|')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nav = AppNav.key.currentState;
        if (nav == null) return;
        nav.push(MaterialPageRoute(builder: (_) => const CalendarScreen()));
      });
      return;
    }
    if ((r?.payload ?? '').startsWith('shibir|')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nav = AppNav.key.currentState;
        if (nav == null) return;
        nav.push(MaterialPageRoute(builder: (_) => const ShibirReportScreen()));
      });
      return;
    }
    if ((r?.payload ?? '').startsWith('adhkar|')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nav = AppNav.key.currentState;
        if (nav == null) return;
        nav.push(MaterialPageRoute(builder: (_) => const AdhkarScreen()));
      });
      return;
    }
    _applyPayload(r);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = AppNav.key.currentState;
      if (nav == null) return;
      nav.push(MaterialPageRoute(builder: (_) => const SalahScreen()));
    });
  }

  static Future<void> _handleTaskPayload(NotificationResponse? r) async {
    final taskId = await TaskReminderService.handlePayload(
      r?.payload,
      actionId: r?.actionId,
    );
    if (taskId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = AppNav.key.currentState;
      if (nav == null) return;
      nav.push(
        MaterialPageRoute(builder: (_) => TaskDetailsScreen(taskId: taskId)),
      );
    });
  }

  /// Daily tasbih reminder through the same plugin/channel family.
  static Future<void> scheduleTasbihReminder(int? hour, int? minute) async {
    const id = 440000;
    await _p.cancel(id: id);
    if (hour == null || minute == null) return;
    final now = DateTime.now();
    var when = DateTime(now.year, now.month, now.day, hour, minute);
    if (!when.isAfter(now)) when = when.add(const Duration(days: 1));
    final utc = when.toUtc();
    await _p.zonedSchedule(
      id: id,
      title: '📿 তাসবিহের সময়',
      body: 'আজকের জিকির বাকি থাকলে এখন করে নাও।',
      scheduledDate: tz.TZDateTime.from(utc, tz.UTC),
      notificationDetails: _details(),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: 'tasbih|reminder',
    );
  }

  /// 💰 যাকাতের বছর পূর্ণ হওয়ার ৭ দিন আগে ও সেদিন সকাল ৯টায় মনে করানো।
  /// [dueDate] হলো পরের যাকাতের দিন (হিজরি তারিখ অনুযায়ী হিসাব করা)।
  static Future<void> scheduleZakatReminder(DateTime dueDate) async {
    const ids = [460000, 460001];
    final now = DateTime.now();
    final moments = <List<Object>>[
      [
        ids[0],
        DateTime(
          dueDate.year,
          dueDate.month,
          dueDate.day,
          9,
        ).subtract(const Duration(days: 7)),
        'আর ৭ দিন পর আপনার যাকাতের বছর পূর্ণ হবে। হিসাবটা দেখে নিন।',
      ],
      [
        ids[1],
        DateTime(dueDate.year, dueDate.month, dueDate.day, 9),
        'আজ আপনার যাকাতের বছর পূর্ণ হয়েছে। হিসাব করে যাকাত দিয়ে দিন।',
      ],
    ];
    for (final moment in moments) {
      final id = moment[0] as int;
      final when = moment[1] as DateTime;
      final body = moment[2] as String;
      try {
        await _p.cancel(id: id);
        if (!when.isAfter(now)) continue;
        await _p.zonedSchedule(
          id: id,
          title: '💰 যাকাতের সময়',
          body: body,
          scheduledDate: tz.TZDateTime.from(when.toUtc(), tz.UTC),
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'deen_zakat_v1',
              'যাকাত মনে করানো',
              channelDescription: 'যাকাতের বছর পূর্ণ হলে মনে করাবে',
              importance: Importance.high,
              priority: Priority.high,
              playSound: true,
              enableVibration: true,
            ),
            iOS: DarwinNotificationDetails(
              presentAlert: true,
              presentSound: true,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'zakat|reminder',
        );
      } catch (_) {
        // একটি মনে করানো ব্যর্থ হলে বাকি কাজ থামবে না।
      }
    }
  }

  /// 📅 বিশেষ দিনের মনে করানো — গুরুত্ব অনুযায়ী ৩ স্তর আলাদা design:
  /// ৩ = full-screen (নিজস্ব channel/রঙ), ২ = বড় কার্ড, ১ = ছোট।
  /// আগের দিন সন্ধ্যা ৭টা + দিনের সকাল ৭টা; রোজার দিনে আগের রাত
  /// ৯টায় সেহরির মনে করানো। সামনের ১২০ দিনের দিনগুলো শিডিউল হয়।
  static const _specialIdBase = 470000;
  static const _specialIdCount = 240;

  static Future<void> scheduleSpecialDays() async {
    final now = DateTime.now();
    final jobs = <Future<void>>[];
    for (var i = 0; i < _specialIdCount; i++) {
      final id = _specialIdBase + i;
      jobs.add(() async {
        try {
          await _p.cancel(id: id);
        } catch (_) {}
      }());
    }
    await Future.wait(jobs);
    if (!SpecialDays.notifEnabled) return;

    var slot = 0;
    final upcoming = SpecialDays.occurrences(from: now, days: 120);
    for (final occ in upcoming) {
      final d = occ.day;
      final moments = <(DateTime, String, String)>[
        (
          DateTime(
            occ.date.year,
            occ.date.month,
            occ.date.day,
            19,
          ).subtract(const Duration(days: 1)),
          '${d.emoji} আগামীকাল ${d.title}',
          d.fasting
              ? 'আগামীকাল রোজার দিন — সেহরির প্রস্তুতি নিন।'
              : 'আগামীকাল বিশেষ দিন। বিস্তারিত ও আমল দেখে নিন।',
        ),
        (
          DateTime(occ.date.year, occ.date.month, occ.date.day, 7),
          '${d.emoji} আজ ${d.title}',
          'আজকের আমল ও দুআ দেখে নিন।',
        ),
        if (d.fasting)
          (
            DateTime(
              occ.date.year,
              occ.date.month,
              occ.date.day,
              21,
            ).subtract(const Duration(days: 1)),
            '🌙 সেহরির মনে করানো',
            'আগামীকাল ${d.title} — রোজা রাখলে সেহরির জন্য উঠতে ভুলবেন না।',
          ),
      ];
      for (final (moment, title, body) in moments) {
        if (slot >= _specialIdCount) return;
        if (!moment.isAfter(now)) continue;
        final id = _specialIdBase + slot++;
        try {
          await _p.zonedSchedule(
            id: id,
            title: title,
            body: body,
            scheduledDate: tz.TZDateTime.from(moment.toUtc(), tz.UTC),
            notificationDetails: _specialDetails(d, body),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: 'special|${d.id}',
          );
        } catch (_) {
          // একটি ব্যর্থ হলে বাকিগুলো চলবে।
        }
      }
    }
  }

  static NotificationDetails _specialDetails(SpecialDay d, String body) {
    final color = d.category == DayCategory.islamic
        ? const Color(0xFF14532D)
        : const Color(0xFF9A3412);
    switch (d.importance) {
      case 3:
        // সবচেয়ে গুরুত্বপূর্ণ: full-screen, নিজস্ব channel ও রঙ।
        return NotificationDetails(
          android: AndroidNotificationDetails(
            'deen_special_full_v1',
            'সবচেয়ে গুরুত্বপূর্ণ দিন',
            channelDescription:
                'ঈদ, রমজান, আরাফা, শবে কদর — full-screen মনে করানো',
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.alarm,
            fullScreenIntent: true,
            color: color,
            playSound: true,
            enableVibration: true,
            styleInformation: BigTextStyleInformation(body),
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
          ),
        );
      case 2:
        return NotificationDetails(
          android: AndroidNotificationDetails(
            'deen_special_big_v1',
            'গুরুত্বপূর্ণ দিন',
            channelDescription:
                'আশুরা, শবে বরাত, জাতীয় দিবস — বড় কার্ডে মনে করানো',
            importance: Importance.high,
            priority: Priority.high,
            color: color,
            playSound: true,
            enableVibration: true,
            styleInformation: BigTextStyleInformation(body),
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
          ),
        );
      default:
        return NotificationDetails(
          android: AndroidNotificationDetails(
            'deen_special_small_v1',
            'বিশেষ দিন',
            channelDescription: 'আইয়ামে বীজ, নবান্ন ইত্যাদি — ছোট মনে করানো',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            color: color,
            playSound: false,
          ),
          iOS: const DarwinNotificationDetails(presentAlert: true),
        );
    }
  }

  /// 📋 শিবির রিপোর্ট: রাত ৯:৩০-এ মনে করানো, সামনের ২১ দিন।
  /// Settings-এ শিবির বন্ধ থাকলে বা reminder বন্ধ থাকলে কিছুই নয়;
  /// আজকেরটা ভরা থাকলে আজ আর আসবে না।
  static const _shibirIdBase = 480000;

  static Future<void> scheduleShibirReminder() async {
    final now = DateTime.now();
    final jobs = <Future<void>>[];
    for (var day = 0; day < _scheduleDays; day++) {
      final date = DateTime(now.year, now.month, now.day + day, 21, 30);
      final id = _shibirIdBase + day;
      final enabled =
          ShibirStore.enabled &&
          ShibirStore.reminderEnabled &&
          date.isAfter(now) &&
          !(day == 0 && ShibirStore.dayTouched(now));
      jobs.add(() async {
        try {
          await _p.cancel(id: id);
          if (!enabled) return;
          await _p.zonedSchedule(
            id: id,
            title: '📋 আজকের রিপোর্ট',
            body: 'দিনের রিপোর্টটা পূরণ করে save করুন।',
            scheduledDate: tz.TZDateTime.from(date.toUtc(), tz.UTC),
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails(
                'deen_shibir_v1',
                'শিবির রিপোর্ট',
                channelDescription: 'রাতে দৈনিক রিপোর্ট পূরণ মনে করাবে',
                importance: Importance.high,
                priority: Priority.high,
                playSound: true,
                enableVibration: true,
              ),
              iOS: DarwinNotificationDetails(
                presentAlert: true,
                presentSound: true,
              ),
            ),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: 'shibir|reminder',
          );
        } catch (_) {
          // একটি ব্যর্থ হলে বাকিগুলো চলবে।
        }
      }());
    }
    await Future.wait(jobs);
  }

  /// 📜 প্রতিদিনের হাদিস: সকাল ৭টা, সামনের ২১ দিন।
  /// islamic_data-র hadith.json থেকে দিন অনুযায়ী ঘূর্ণায়মান।
  static const _hadithIdBase = 490000;

  static bool get hadithDailyEnabled =>
      Hive.box('deen_meta').get('hadith_daily_notif', defaultValue: true) ==
      true;

  static Future<void> setHadithDaily(bool v) async {
    await Hive.box('deen_meta').put('hadith_daily_notif', v);
    await scheduleDailyHadith();
  }

  static Future<void> scheduleDailyHadith() async {
    final now = DateTime.now();
    List<HadithItem> hadiths = const [];
    try {
      hadiths = await DeenSeed.hadiths();
    } catch (_) {}
    // চল্লিশ হাদিস cache-এ থাকলে সেখান থেকে, না থাকলে আগের তালিকা।
    final libToday = <int, String>{};
    for (var day = 0; day < _scheduleDays; day++) {
      final date = DateTime(now.year, now.month, now.day + day, 7);
      try {
        final lh = await HadithLibrary.todayHadith(date);
        if (lh != null && lh.bangla.isNotEmpty) libToday[day] = lh.bangla;
      } catch (_) {}
    }
    final jobs = <Future<void>>[];
    for (var day = 0; day < _scheduleDays; day++) {
      final date = DateTime(now.year, now.month, now.day + day, 7);
      final id = _hadithIdBase + day;
      final enabled = hadithDailyEnabled && date.isAfter(now);
      final h = hadiths.isEmpty
          ? null
          : hadiths[date.difference(DateTime(2026)).inDays.abs() %
              hadiths.length];
      jobs.add(() async {
        try {
          await _p.cancel(id: id);
          if (!enabled) return;
          await _p.zonedSchedule(
            id: id,
            title: '📜 আজকের হাদিস',
            body: () {
              final text = libToday[day] ?? h?.bangla ?? 'আজকের হাদিস পড়ুন।';
              return text.length > 140 ? '${text.substring(0, 140)}…' : text;
            }(),
            scheduledDate: tz.TZDateTime.from(date.toUtc(), tz.UTC),
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails(
                'deen_hadith_v1',
                'প্রতিদিনের হাদিস',
                channelDescription: 'সকালে আজকের হাদিস জানাবে',
                importance: Importance.high,
                priority: Priority.high,
                playSound: true,
                enableVibration: true,
              ),
              iOS: DarwinNotificationDetails(
                presentAlert: true,
                presentSound: true,
              ),
            ),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: 'hadith|daily',
          );
        } catch (_) {}
      }());
    }
    await Future.wait(jobs);
  }

  static void _applyPayload(NotificationResponse? r) {
    final p = r?.payload ?? '';
    if (!p.startsWith('salah|')) return;
    final parts = p.split('|');
    if (parts.length < 2) return;
    pendingPrayer = parts[1];
    if (r?.actionId == 'done' && parts.length >= 3) {
      DeenStore.setSalah(parts[2], parts[1], SalahMode.jamaat);
    }
  }
}

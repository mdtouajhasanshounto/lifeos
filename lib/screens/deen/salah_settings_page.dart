import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../services/deen_notifications.dart';
import '../../services/deen_store.dart';
import '../../services/pray_times.dart';
import '../../services/prayer_alarm_service.dart';
import '../../services/prayer_day_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';

const _prayerNames = <String, String>{
  'fajr': 'ফজর',
  'dhuhr': 'যোহর',
  'asr': 'আসর',
  'maghrib': 'মাগরিব',
  'isha': 'ইশা',
};

const _prayerIcons = <String, IconData>{
  'fajr': Icons.wb_twilight_rounded,
  'dhuhr': Icons.wb_sunny_rounded,
  'asr': Icons.light_mode_rounded,
  'maghrib': Icons.wb_twilight_outlined,
  'isha': Icons.nightlight_round,
};

const _methodLabels = <String, String>{
  'karachi': 'করাচি (বাংলাদেশ)',
  'mwl': 'মুসলিম ওয়ার্ল্ড লিগ',
  'isna': 'ইসনা (উত্তর আমেরিকা)',
  'egyptian': 'মিশরীয়',
  'makkah': 'উম্মুল কুরা (মক্কা)',
  'tehran': 'তেহরান',
  'jafari': 'জাফরি',
};

const _asrLabels = <String, String>{
  'hanafi': 'হানাফি',
  'shafi': 'শাফেয়ি / হাম্বলি / মালিকি',
};

const _highLatLabels = <String, String>{
  'middle': 'রাতের মাঝামাঝি',
  'seventh': 'রাতের সাত ভাগের এক ভাগ',
  'angle': 'কোণ অনুযায়ী',
};

/// নামাজের সেটিংস — পুরো পেজ, ভাগ করা চিকন কার্ডে।
/// বদলালেই সঙ্গে সঙ্গে save হয়, notification/alarm reschedule
/// পেছনে চলে — পেজ আটকায় না, আলাদা সংরক্ষণ বোতাম নেই।
class SalahSettingsPage extends StatefulWidget {
  const SalahSettingsPage({super.key});

  @override
  State<SalahSettingsPage> createState() => _SalahSettingsPageState();
}

class _SalahSettingsPageState extends State<SalahSettingsPage> {
  static const _teal = Color(0xFF0E9F84);

  Timer? _rescheduleTimer;
  bool _locating = false;
  String? _locationNote;
  bool _showLocationDetails = false;

  final _latCtrl = TextEditingController(text: DeenStore.lat.toString());
  final _lngCtrl = TextEditingController(text: DeenStore.lng.toString());
  final _tzCtrl = TextEditingController(
    text: (DeenStore.tzMinutes / 60).toStringAsFixed(0),
  );

  @override
  void dispose() {
    _rescheduleTimer?.cancel();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _tzCtrl.dispose();
    super.dispose();
  }

  /// বদলের পর background-এ reschedule; পরপর অনেক বদলে একবারই চলবে।
  void _scheduleReschedule() {
    _rescheduleTimer?.cancel();
    _rescheduleTimer = Timer(const Duration(milliseconds: 800), () {
      unawaited(DeenNotifications.rescheduleAll().catchError((Object _) {}));
    });
  }

  void _saveCalculation({String? method, String? asr, String? highLat}) {
    DeenStore.saveSettings(
      method: method ?? DeenStore.methodKey,
      asr: asr ?? DeenStore.asrKey,
      highLat: highLat ?? DeenStore.highLatKey,
      lat: DeenStore.lat,
      lng: DeenStore.lng,
      tzMinutes: DeenStore.tzMinutes,
      offsets: DeenStore.offsets,
    );
    _scheduleReschedule();
    setState(() {});
  }

  void _saveAlarm({
    bool? fullScreen,
    bool? waqt,
    bool? forbidden,
    bool? ramadan,
    String? autoSilentMode,
    int? autoSilentMinutes,
  }) {
    DeenStore.saveAlarmSettings(
      fullScreen: fullScreen ?? DeenStore.alarmFullScreen,
      waqt: waqt ?? DeenStore.alarmWaqt,
      forbidden: forbidden ?? DeenStore.alarmForbidden,
      ramadan: ramadan ?? DeenStore.alarmRamadan,
      autoSilentMode: autoSilentMode ?? DeenStore.autoSilentMode,
      autoSilentMinutes: autoSilentMinutes ?? DeenStore.autoSilentMinutes,
    );
    _scheduleReschedule();
    setState(() {});
  }

  void _saveNotif({bool? enabled, String? prayer, bool? prayerValue}) {
    final toggles = {
      for (final p in DeenStore.prayers) p: DeenStore.waqtEnabled(p),
    };
    if (prayer != null && prayerValue != null) toggles[prayer] = prayerValue;
    if (enabled == true) {
      for (final p in toggles.keys) {
        toggles[p] = true;
      }
    }
    DeenStore.saveNotifSettings(
      enabled: enabled ?? DeenStore.notifEnabled,
      toggles: toggles,
    );
    _scheduleReschedule();
    setState(() {});
  }

  Future<void> _useDeviceLocation() async {
    setState(() {
      _locating = true;
      _locationNote = null;
    });
    final status = await Permission.locationWhenInUse.request();
    final location = status.isGranted
        ? await PrayerDayService.deviceLocation()
        : null;
    if (!mounted) return;
    if (location == null) {
      setState(() {
        _locating = false;
        _locationNote =
            'অবস্থান পাওয়া যায়নি। ফোনের Location চালু করে আবার চেষ্টা করো।';
      });
      return;
    }
    final place = await PrayerDayService.placeName(location.lat, location.lng);
    if (!mounted) return;
    DeenStore.savePlaceName(place);
    DeenStore.saveSettings(
      method: DeenStore.methodKey,
      asr: DeenStore.asrKey,
      highLat: DeenStore.highLatKey,
      lat: location.lat,
      lng: location.lng,
      tzMinutes: DateTime.now().timeZoneOffset.inMinutes.toDouble(),
      offsets: DeenStore.offsets,
    );
    _latCtrl.text = location.lat.toString();
    _lngCtrl.text = location.lng.toString();
    _scheduleReschedule();
    setState(() {
      _locating = false;
      _locationNote = 'অবস্থান হালনাগাদ হয়েছে';
    });
  }

  void _saveManualLocation() {
    final lat = double.tryParse(_latCtrl.text.trim());
    final lng = double.tryParse(_lngCtrl.text.trim());
    final tz = double.tryParse(_tzCtrl.text.trim());
    if (lat == null || lng == null || tz == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('অক্ষাংশ, দ্রাঘিমা, টাইমজোন সংখ্যায় দিন'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      return;
    }
    DeenStore.saveSettings(
      method: DeenStore.methodKey,
      asr: DeenStore.asrKey,
      highLat: DeenStore.highLatKey,
      lat: lat,
      lng: lng,
      tzMinutes: tz * 60,
      offsets: DeenStore.offsets,
    );
    _scheduleReschedule();
    setState(() => _locationNote = 'অবস্থান বসানো হয়েছে');
  }

  Color _cardColor(AppColors c) => c.notebook
      ? Colors.white.withValues(alpha: 0.82)
      : Colors.white.withValues(alpha: c.isLight ? 0.62 : 0.08);

  Border _cardBorder(AppColors c) => Border.all(
    color: c.notebook
        ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: c.isLight ? 0.65 : 0.14),
  );

  String _bn(String s) {
    const bn = '০১২৩৪৫৬৭৮৯';
    return s.split('').map((ch) {
      final i = ch.codeUnitAt(0);
      return i >= 0x30 && i <= 0x39 ? bn[i - 0x30] : ch;
    }).join();
  }

  String _time(DateTime t) {
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return _bn('$hour:${t.minute.toString().padLeft(2, '0')}');
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 16, 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: c.textSecondary,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'নামাজের সেটিংস',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          'সব এক জায়গায়, বদলালেই সঙ্গে সঙ্গে save',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  _section(c, 'গণনা পদ্ধতি', [
                    _choiceRow(
                      c,
                      key: 'settings-method',
                      icon: Icons.calculate_rounded,
                      label: 'পদ্ধতি',
                      valueLabel:
                          _methodLabels[DeenStore.methodKey] ??
                          DeenStore.methodKey,
                      onTap: () => _pickChoice(
                        c,
                        title: 'গণনা পদ্ধতি',
                        options: [
                          for (final m in PrayMethod.values)
                            (m.key, _methodLabels[m.key] ?? m.label),
                        ],
                        current: DeenStore.methodKey,
                        onPick: (v) => _saveCalculation(method: v),
                      ),
                    ),
                    _choiceRow(
                      c,
                      key: 'settings-asr',
                      icon: Icons.wb_sunny_rounded,
                      label: 'আসরের মাযহাব',
                      valueLabel: DeenStore.asrKey == 'hanafi'
                          ? 'হানাফি'
                          : 'শাফেয়ি',
                      onTap: () => _pickChoice(
                        c,
                        title: 'আসরের মাযহাব',
                        options: [
                          for (final a in AsrJuristic.values)
                            (a.key, _asrLabels[a.key] ?? a.label),
                        ],
                        current: DeenStore.asrKey,
                        onPick: (v) => _saveCalculation(asr: v),
                      ),
                    ),
                    _choiceRow(
                      c,
                      key: 'settings-highlat',
                      icon: Icons.public_rounded,
                      label: 'উচ্চ অক্ষাংশের নিয়ম',
                      valueLabel:
                          _highLatLabels[DeenStore.highLatKey] ??
                          DeenStore.highLatKey,
                      onTap: () => _pickChoice(
                        c,
                        title: 'উচ্চ অক্ষাংশের নিয়ম (৪৮°+)',
                        options: [
                          for (final h in HighLatRule.values)
                            (h.key, _highLatLabels[h.key] ?? h.label),
                        ],
                        current: DeenStore.highLatKey,
                        onPick: (v) => _saveCalculation(highLat: v),
                      ),
                    ),
                  ]),
                  _section(c, 'অবস্থান', [
                    _choiceRow(
                      c,
                      key: 'settings-place',
                      icon: Icons.place_rounded,
                      label: 'জায়গা',
                      valueLabel: DeenStore.placeName ?? 'সেট করা নেই',
                      onTap: _useDeviceLocation,
                    ),
                    _choiceRow(
                      c,
                      key: 'settings-locate',
                      icon: Icons.my_location_rounded,
                      label: 'অবস্থান হালনাগাদ',
                      valueLabel: _locating ? 'খুঁজছি…' : 'GPS থেকে',
                      onTap: _locating ? null : _useDeviceLocation,
                    ),
                    _choiceRow(
                      c,
                      key: 'settings-location-details',
                      icon: Icons.tune_rounded,
                      label: 'অক্ষাংশ / দ্রাঘিমা / টাইমজোন',
                      valueLabel: _showLocationDetails ? 'লুকান' : 'বিস্তারিত',
                      onTap: () => setState(
                        () => _showLocationDetails = !_showLocationDetails,
                      ),
                    ),
                    if (_showLocationDetails) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _numField(c, _latCtrl, 'অক্ষাংশ')),
                          const SizedBox(width: 10),
                          Expanded(child: _numField(c, _lngCtrl, 'দ্রাঘিমা')),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _numField(c, _tzCtrl, 'টাইমজোন (UTC+৬ = 6)'),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: _saveManualLocation,
                            style: FilledButton.styleFrom(
                              backgroundColor: _teal,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: const Text('বসাও'),
                          ),
                        ],
                      ),
                    ],
                    if (_locationNote != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _locationNote!,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                  ]),
                  _section(c, 'অ্যালার্ম ও নোটিফিকেশন', [
                    _toggleRow(
                      c,
                      key: 'settings-alarm-waqt',
                      icon: Icons.alarm_rounded,
                      label: 'ওয়াক্তের অ্যালার্ম',
                      value: DeenStore.alarmWaqt,
                      onChanged: (v) => _saveAlarm(waqt: v),
                    ),
                    _toggleRow(
                      c,
                      key: 'settings-alarm-fullscreen',
                      icon: Icons.fullscreen_rounded,
                      label: 'পূর্ণ পর্দার অ্যালার্ম',
                      subtitle: 'বন্ধ থাকলে শুধু উপরে notification আসবে',
                      value: DeenStore.alarmFullScreen,
                      onChanged: (v) => _saveAlarm(fullScreen: v),
                    ),
                    _toggleRow(
                      c,
                      key: 'settings-alarm-forbidden',
                      icon: Icons.block_rounded,
                      label: 'নিষিদ্ধ সময়ের সতর্কতা',
                      value: DeenStore.alarmForbidden,
                      onChanged: (v) => _saveAlarm(forbidden: v),
                    ),
                    _toggleRow(
                      c,
                      key: 'settings-alarm-ramadan',
                      icon: Icons.nightlight_round,
                      label: 'রমজান অ্যালার্ম (সেহরি ও ইফতার)',
                      value: DeenStore.alarmRamadan,
                      onChanged: (v) => _saveAlarm(ramadan: v),
                    ),
                    _toggleRow(
                      c,
                      key: 'settings-notif',
                      icon: Icons.notifications_active_rounded,
                      label: 'নামাজের সময় নোটিফিকেশন',
                      value: DeenStore.notifEnabled,
                      onChanged: (v) => _saveNotif(enabled: v),
                    ),
                    if (DeenStore.notifEnabled)
                      for (final p in DeenStore.prayers)
                        _toggleRow(
                          c,
                          key: 'settings-notif-$p',
                          icon: _prayerIcons[p]!,
                          label: '${_prayerNames[p]} ওয়াক্তে notification',
                          value: DeenStore.waqtEnabled(p),
                          dense: true,
                          onChanged: (v) =>
                              _saveNotif(prayer: p, prayerValue: v),
                        ),
                  ]),
                  _section(c, 'অটো সাইলেন্ট', [
                    _choiceRow(
                      c,
                      key: 'settings-autosilent-mode',
                      icon: Icons.volume_off_rounded,
                      label: 'নামাজের সময় ফোন নীরব',
                      valueLabel: switch (DeenStore.autoSilentMode) {
                        'vibrate' => 'শুধু vibrate',
                        'silent' => 'পুরো silent',
                        _ => 'বন্ধ',
                      },
                      onTap: () => _pickChoice(
                        c,
                        title: 'অটো সাইলেন্ট',
                        options: const [
                          ('off', 'বন্ধ'),
                          ('vibrate', 'শুধু vibrate'),
                          ('silent', 'পুরো silent'),
                        ],
                        current: DeenStore.autoSilentMode,
                        onPick: (v) => _saveAlarm(autoSilentMode: v),
                      ),
                    ),
                    if (DeenStore.autoSilentMode != 'off')
                      _choiceRow(
                        c,
                        key: 'settings-autosilent-minutes',
                        icon: Icons.timer_rounded,
                        label: 'কতক্ষণ নীরব থাকবে',
                        valueLabel: DeenStore.autoSilentMinutes == 0
                            ? 'পুরো ওয়াক্ত'
                            : '${_bn(DeenStore.autoSilentMinutes.toString())} মিনিট',
                        onTap: () => _pickChoice(
                          c,
                          title: 'কতক্ষণ নীরব থাকবে',
                          options: const [
                            ('15', '১৫ মিনিট'),
                            ('30', '৩০ মিনিট'),
                            ('0', 'পুরো ওয়াক্ত'),
                          ],
                          current: DeenStore.autoSilentMinutes.toString(),
                          onPick: (v) =>
                              _saveAlarm(autoSilentMinutes: int.parse(v)),
                        ),
                      ),
                  ]),
                  _section(c, 'আরও', [
                    for (final p in DeenStore.prayers) _customTimeRow(c, p),
                    _choiceRow(
                      c,
                      key: 'settings-perm-fullscreen',
                      icon: Icons.open_in_new_rounded,
                      label: 'পূর্ণ পর্দার অ্যালার্মের অনুমতি',
                      valueLabel: 'যাচাই করুন',
                      onTap: () => PrayerAlarmService.openFullScreenSettings(),
                    ),
                    _choiceRow(
                      c,
                      key: 'settings-perm-dnd',
                      icon: Icons.do_not_disturb_rounded,
                      label: 'Do Not Disturb অনুমতি',
                      valueLabel: 'যাচাই করুন',
                      onTap: () => PrayerAlarmService.openDndSettings(),
                    ),
                    _choiceRow(
                      c,
                      key: 'settings-perm-notification',
                      icon: Icons.notifications_rounded,
                      label: 'Notification অনুমতি',
                      valueLabel: 'যাচাই করুন',
                      onTap: () async {
                        final status = await Permission.notification.request();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                status.isGranted
                                    ? 'Notification অনুমতি চালু আছে'
                                    : 'Notification অনুমতি বন্ধ আছে — ফোনের সেটিংস থেকে চালু করুন',
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                      },
                    ),
                  ]),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'সময় গাণিতিক প্রথা অনুযায়ী — ধর্মীয় রায় নয়। '
                      'লোকেশন ও হিসাব ডিভাইসেই থাকে, কোথাও আপলোড হয় না।',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(AppColors c, String title, List<Widget> rows) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: c.textSecondary,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: _cardColor(c),
              borderRadius: BorderRadius.circular(16),
              border: _cardBorder(c),
            ),
            child: Column(children: rows),
          ),
        ],
      ),
    );
  }

  Widget _iconBadge(AppColors c, IconData icon) => Container(
    width: 38,
    height: 38,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: _teal.withValues(alpha: c.notebook || c.isLight ? 0.13 : 0.22),
    ),
    child: Icon(icon, size: 19, color: c.textPrimary),
  );

  Widget _choiceRow(
    AppColors c, {
    required String key,
    required IconData icon,
    required String label,
    required String valueLabel,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      key: Key(key),
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Row(
          children: [
            _iconBadge(c, icon),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
            ),
            Container(
              constraints: const BoxConstraints(maxWidth: 150),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: _teal.withValues(
                  alpha: c.notebook || c.isLight ? 0.12 : 0.2,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                valueLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 19, color: c.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _toggleRow(
    AppColors c, {
    required String key,
    required IconData icon,
    required String label,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool dense = false,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: dense ? 4 : 7),
      child: Row(
        children: [
          _iconBadge(c, icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: dense ? 13.5 : 14.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11, color: c.textSecondary),
                  ),
              ],
            ),
          ),
          Switch(
            key: Key(key),
            value: value,
            activeThumbColor: Colors.white,
            activeTrackColor: _teal,
            inactiveThumbColor: c.textSecondary,
            inactiveTrackColor: c.textSecondary.withValues(alpha: 0.25),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _customTimeRow(AppColors c, String p) {
    final kind = PrayerKind.values.firstWhere((v) => v.name == p);
    final custom = DeenStore.customTimes[kind];
    final computed = PrayerDayService.timesFor(DateTime.now()).of(kind)!;
    final shown = custom == null
        ? computed
        : DateTime(
            computed.year,
            computed.month,
            computed.day,
          ).add(Duration(minutes: custom));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: Row(
        children: [
          _iconBadge(c, _prayerIcons[p]!),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_prayerNames[p]}র নিজের সময়',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  custom == null
                      ? 'হিসাবের সময় চলছে'
                      : 'হিসাব ${_time(computed)} → নির্ধারিত',
                  style: TextStyle(fontSize: 11, color: c.textSecondary),
                ),
              ],
            ),
          ),
          InkWell(
            key: Key('settings-custom-$p'),
            borderRadius: BorderRadius.circular(20),
            onTap: () => _pickCustomTime(p, kind, shown),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: _teal.withValues(
                  alpha: c.notebook || c.isLight ? 0.12 : 0.2,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _time(shown),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          if (custom != null)
            IconButton(
              tooltip: 'হিসাবের সময়ে ফেরান',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                DeenStore.saveCustomTime(kind, null);
                _scheduleReschedule();
                setState(() {});
              },
              icon: Icon(
                Icons.restart_alt_rounded,
                size: 19,
                color: c.textSecondary,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickCustomTime(String p, PrayerKind kind, DateTime base) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: base.hour, minute: base.minute),
    );
    if (picked == null) return;
    DeenStore.saveCustomTime(kind, picked.hour * 60 + picked.minute);
    _scheduleReschedule();
    if (mounted) setState(() {});
  }

  void _pickChoice(
    AppColors c, {
    required String title,
    required List<(String, String)> options,
    required String current,
    required ValueChanged<String> onPick,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          decoration: BoxDecoration(
            color: c.surfaceColor,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              for (final (value, label) in options)
                Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    tileColor: value == current
                        ? _teal.withValues(alpha: 0.14)
                        : null,
                    title: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: value == current
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: c.textPrimary,
                      ),
                    ),
                    trailing: value == current
                        ? const Icon(Icons.check_rounded, color: _teal)
                        : null,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onPick(value);
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _numField(AppColors c, TextEditingController ctrl, String hint) {
    return TextField(
      controller: ctrl,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      style: TextStyle(fontSize: 14, color: c.textPrimary),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(
          fontSize: 12,
          color: c.textSecondary.withValues(alpha: 0.7),
        ),
        filled: true,
        fillColor: _cardColor(c),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: c.textSecondary.withValues(alpha: 0.18),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: c.textSecondary.withValues(alpha: 0.18),
          ),
        ),
      ),
    );
  }
}

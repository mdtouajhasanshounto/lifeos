import 'package:flutter/material.dart';
import 'package:lifeos/phonex/cooldown.dart';
import 'package:lifeos/phonex/device_api.dart';
import 'package:lifeos/phonex/phonex_engine.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';

/// সচেতন প্রবেশের সেটিংস — চিকন কার্ড ধাঁচে, বদলালেই save।
/// Config native phonex_settings-এ থাকে (service সরাসরি পড়ে)।
class CooldownSettingsScreen extends StatefulWidget {
  const CooldownSettingsScreen({super.key});

  @override
  State<CooldownSettingsScreen> createState() => _CooldownSettingsScreenState();
}

class _CooldownSettingsScreenState extends State<CooldownSettingsScreen> {
  CooldownConfig _cfg = const CooldownConfig();
  List<InstalledApp> _apps = [];
  bool _loading = true;
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final results = await Future.wait<dynamic>([
      DeviceApi.phonexSettings(),
      DeviceApi.installedApps(),
    ]);
    if (!mounted) return;
    setState(() {
      _cfg = CooldownConfig.fromSettings(results[0] as Map<String, dynamic>);
      _apps =
          (results[1] as List<Map<String, dynamic>>)
              .map(InstalledApp.fromMap)
              .where((a) => !CooldownConfig.isExcluded(a.pkg))
              .toList()
            ..sort((a, b) => a.label.compareTo(b.label));
      _loading = false;
    });
  }

  void _save(CooldownConfig next) {
    setState(() => _cfg = next);
    for (final e in next.toSettings().entries) {
      DeviceApi.setPhonexSetting(e.key, e.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final q = _query.text.toLowerCase();
    final filtered = _apps
        .where(
          (a) =>
              q.isEmpty ||
              a.label.toLowerCase().contains(q) ||
              a.pkg.toLowerCase().contains(q),
        )
        .toList();
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text(
            'সচেতন প্রবেশ',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        body: _loading
            ? ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
                itemCount: 6,
                itemBuilder: (context, i) => Container(
                  height: 58,
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: c.cardColor.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
                itemCount: filtered.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) return _header(c);
                  final app = filtered[index - 1];
                  final selected = _cfg.apps.containsKey(app.pkg);
                  final own = _cfg.apps[app.pkg] ?? 0;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _rowCard(
                      c,
                      leading: _icon(c, app),
                      title: app.label,
                      subtitle: selected
                          ? (own > 0
                                ? 'নিজের সময় $own সেকেন্ড'
                                : 'সাধারণ সময় ${_cfg.seconds} সেকেন্ড')
                          : app.pkg,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (selected)
                            TextButton(
                              onPressed: () {
                                // সাধারণ → ৩ → ৫ → ১০ → ১৫ → সাধারণ
                                const cycle = [0, 3, 5, 10, 15];
                                final next =
                                    cycle[(cycle.indexOf(own) + 1) %
                                        cycle.length];
                                _save(
                                  _cfg.copyWith(
                                    apps: {..._cfg.apps, app.pkg: next},
                                  ),
                                );
                              },
                              child: Text(own > 0 ? '$own সে.' : 'সাধারণ'),
                            ),
                          Switch(
                            value: selected,
                            activeTrackColor: const Color(0xFF0E9F6E),
                            onChanged: (v) {
                              final apps = {..._cfg.apps};
                              if (v) {
                                apps[app.pkg] = 0;
                              } else {
                                apps.remove(app.pkg);
                              }
                              _save(_cfg.copyWith(apps: apps));
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _header(AppColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 12),
          child: Text(
            'অ্যাপ খোলার আগে একটু থামো',
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
        ),
        _rowCard(
          c,
          icon: Icons.self_improvement_rounded,
          title: 'চালু রাখো',
          subtitle: 'বেছে নেওয়া অ্যাপে ঢোকার আগে অপেক্ষা',
          trailing: Switch(
            key: const Key('cooldown-enabled'),
            value: _cfg.enabled,
            activeTrackColor: const Color(0xFF0E9F6E),
            onChanged: (v) => _save(_cfg.copyWith(enabled: v)),
          ),
        ),
        const SizedBox(height: 8),
        _choiceRow(
          c,
          icon: Icons.timer_outlined,
          title: 'অপেক্ষার সময়',
          value: '${_cfg.seconds} সেকেন্ড',
          options: const [3, 5, 10, 15],
          label: (v) => '$v সেকেন্ড',
          onPick: (v) => _save(_cfg.copyWith(seconds: v)),
        ),
        const SizedBox(height: 8),
        _choiceRow(
          c,
          icon: Icons.apps_rounded,
          title: 'কোন অ্যাপে',
          value: _cfg.allApps ? 'সব অ্যাপে' : 'বেছে নেওয়া',
          options: const [0, 1],
          label: (v) => v == 1 ? 'সব অ্যাপে' : 'বেছে নেওয়া অ্যাপে',
          onPick: (v) => _save(_cfg.copyWith(allApps: v == 1)),
        ),
        const SizedBox(height: 8),
        _choiceRow(
          c,
          icon: Icons.replay_rounded,
          title: 'আবার ঢুকলে ছাড়',
          value: _cfg.graceMinutes == 0
              ? 'ছাড় নেই'
              : '${_cfg.graceMinutes} মিনিট',
          options: const [0, 1, 5, 10, 15, 30],
          label: (v) => v == 0 ? 'ছাড় নেই' : '$v মিনিট',
          onPick: (v) => _save(_cfg.copyWith(graceMinutes: v)),
        ),
        const SizedBox(height: 8),
        _rowCard(
          c,
          icon: Icons.trending_up_rounded,
          title: 'বারবার ঢুকলে সময় বাড়বে',
          subtitle: 'দিনে প্রতি ৫ বার খোলায় +২ সেকেন্ড',
          trailing: Switch(
            value: _cfg.escalate,
            activeTrackColor: const Color(0xFF0E9F6E),
            onChanged: (v) => _save(_cfg.copyWith(escalate: v)),
          ),
        ),
        if (_cfg.escalate) ...[
          const SizedBox(height: 8),
          _choiceRow(
            c,
            icon: Icons.vertical_align_top_rounded,
            title: 'সর্বোচ্চ অপেক্ষা',
            value: '${_cfg.maxSeconds} সেকেন্ড',
            options: const [15, 30, 60],
            label: (v) => '$v সেকেন্ড',
            onPick: (v) => _save(_cfg.copyWith(maxSeconds: v)),
          ),
        ],
        const SizedBox(height: 14),
        Text(
          _cfg.allApps
              ? 'সব অ্যাপে চলবে (ফোন/মেসেজ/জরুরি/system বাদে)'
              : 'বেছে নেওয়া অ্যাপ — ${_cfg.apps.length}টি',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w900,
            color: c.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _query,
          onChanged: (_) => setState(() {}),
          style: TextStyle(color: c.textPrimary, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'অ্যাপ খুঁজুন…',
            hintStyle: TextStyle(color: c.textSecondary, fontSize: 13),
            prefixIcon: Icon(
              Icons.search_rounded,
              color: c.textSecondary,
              size: 20,
            ),
            filled: true,
            fillColor: c.cardColor.withValues(alpha: 0.65),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
          ),
        ),
        const SizedBox(height: 10),
        SlimGlassCard(
          icon: Icons.lock_outline_rounded,
          title: 'App Lock থাকলে আগে PIN',
          subtitle: 'PIN খোলার পর অপেক্ষার পর্দা আসবে',
          accent: c.primary,
          decor: CardDecor.leaf,
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _choiceRow(
    AppColors c, {
    required IconData icon,
    required String title,
    required String value,
    required List<int> options,
    required String Function(int) label,
    required ValueChanged<int> onPick,
  }) {
    return _rowCard(
      c,
      icon: icon,
      title: title,
      trailing: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () async {
          final picked = await showModalBottomSheet<int>(
            context: context,
            builder: (sheetContext) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final v in options)
                    ListTile(
                      title: Text(label(v)),
                      trailing: label(v) == value
                          ? const Icon(Icons.check_rounded)
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(v),
                    ),
                ],
              ),
            ),
          );
          if (picked != null) onPick(picked);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: c.primary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _rowCard(
    AppColors c, {
    IconData? icon,
    Widget? leading,
    required String title,
    String? subtitle,
    required Widget trailing,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.notebook ? c.cardColor : null,
          gradient: c.notebook
              ? null
              : LinearGradient(
                  colors: [
                    Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.085),
                    Colors.white.withValues(alpha: c.isLight ? 0.35 : 0.03),
                  ],
                ),
          border: Border.all(
            color: c.notebook
                ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.14),
            width: c.notebook ? 1.2 : 1,
          ),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              leading ??
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.primary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 18, color: c.primary),
                  ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  Widget _icon(AppColors c, InstalledApp app) {
    final bytes = app.iconPng;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: c.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(9),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: bytes != null
          ? Image.memory(
              bytes,
              width: 40,
              height: 40,
              cacheWidth: 80,
              cacheHeight: 80,
              fit: BoxFit.cover,
            )
          : Text(
              app.label.isEmpty ? '?' : app.label.substring(0, 1).toUpperCase(),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: c.primary,
              ),
            ),
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lifeos/features/life_tools/app_lock_gate.dart';
import 'package:lifeos/features/life_tools/home_widget_data.dart';
import 'package:lifeos/features/life_tools/life_tools_notifications.dart';
import 'package:lifeos/features/life_tools/life_tools_store.dart';
import 'package:lifeos/features/life_tools/life_tools_ui.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/quran_studio_service.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

String _fmtDate(DateTime d) =>
    '${LifeTools.bnNum(d.day)}/${LifeTools.bnNum(d.month)}/${LifeTools.bnNum(d.year)}';

// ─── Document Vault ─────────────────────────────────────────────────────
// ছবি অ্যাপের নিজের জায়গায় কপি হয়, PIN/fingerprint ছাড়া খোলে না।
// Sync-এ যায় না (গোপন) — allowlist-এর বাইরে।

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  bool _unlocked = false;
  final _pinController = TextEditingController();

  Map<String, dynamic> get _lock => LifeTools.mapOf('vault_lock');
  bool get _hasPin => (_lock['hash'] as String? ?? '').isNotEmpty;
  List<Map<String, dynamic>> get _docs => LifeTools.listOf('vault_docs');

  Future<void> _setPin() async {
    final first = TextEditingController();
    final second = TextEditingController();
    final ok = await showToolSheet(
      context,
      title: 'Vault-এর PIN বসাও',
      saveLabel: 'PIN বসাও',
      fields: [
        TextField(
          controller: first,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 6,
          decoration: toolField('নতুন PIN (৪–৬ সংখ্যা)'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: second,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 6,
          decoration: toolField('আবার PIN'),
        ),
      ],
    );
    final pin = first.text.trim();
    if (!ok || pin.length < 4 || pin != second.text.trim()) return;
    final salt = PinHash.makeSalt();
    await LifeTools.saveMap('vault_lock', {
      'salt': salt,
      'hash': PinHash.hash(pin, salt),
    });
    if (mounted) setState(() => _unlocked = true);
  }

  Future<void> _unlock() async {
    if (await Biometric.available() &&
        await Biometric.authenticate('Vault খুলতে যাচাই করো')) {
      if (mounted) setState(() => _unlocked = true);
      return;
    }
    final pin = _pinController.text.trim();
    if (PinHash.verify(
      pin,
      _lock['salt'] as String? ?? '',
      _lock['hash'] as String? ?? '',
    )) {
      if (mounted) setState(() => _unlocked = true);
    } else if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('PIN মেলেনি')));
    }
  }

  Future<void> _addDoc() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    final title = TextEditingController();
    DateTime? expiry;
    final ok = await showToolSheet(
      context,
      title: 'Document যোগ করো',
      fields: [
        TextField(
          controller: title,
          decoration: toolField('নাম', hint: 'জাতীয় পরিচয়পত্র, পাসপোর্ট…'),
        ),
        const SizedBox(height: 10),
        StatefulBuilder(
          builder: (ctx, setSheet) => OutlinedButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: ctx,
                initialDate: now,
                firstDate: now,
                lastDate: DateTime(now.year + 30),
              );
              if (d != null) setSheet(() => expiry = d);
            },
            icon: const Icon(Icons.calendar_month_rounded),
            label: Text(
              expiry == null
                  ? 'মেয়াদ শেষের তারিখ (ইচ্ছা হলে)'
                  : 'মেয়াদ শেষ ${_fmtDate(expiry!)}',
            ),
          ),
        ),
      ],
    );
    if (!ok || title.text.trim().isEmpty) return;
    final docsDir = await getApplicationDocumentsDirectory();
    final vaultDir = Directory('${docsDir.path}/vault')
      ..createSync(recursive: true);
    final id = LifeTools.newId();
    final dest = File('${vaultDir.path}/$id.jpg');
    await File(picked.path).copy(dest.path);
    await LifeTools.saveList('vault_docs', [
      ..._docs,
      {
        'id': id,
        'title': title.text.trim(),
        'file': dest.path,
        'expiry': expiry?.toIso8601String(),
        'addedAt': DateTime.now().toIso8601String(),
      },
    ]);
    await LifeToolsNotifications.rescheduleAll();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    if (!_hasPin) {
      return LifeToolScaffold(
        title: 'Document Vault',
        subtitle: 'কাগজের ছবি তালা দিয়ে রাখো',
        children: [
          const ToolEmpty(
            'প্রথমে vault-এর PIN বসাও। ছবি শুধু এই ফোনেই থাকবে, sync-এ যাবে না।',
          ),
          FilledButton.icon(
            onPressed: _setPin,
            icon: const Icon(Icons.lock_rounded),
            label: const Text('PIN বসাও'),
          ),
        ],
      );
    }
    if (!_unlocked) {
      return LifeToolScaffold(
        title: 'Document Vault',
        subtitle: 'তালাবদ্ধ',
        children: [
          const SizedBox(height: 30),
          Icon(Icons.lock_rounded, size: 44, color: c.glow),
          const SizedBox(height: 16),
          TextField(
            controller: _pinController,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 6,
            decoration: toolField('PIN দাও'),
            onSubmitted: (_) => _unlock(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _unlock,
            icon: const Icon(Icons.fingerprint_rounded),
            label: const Text('খোলো'),
          ),
        ],
      );
    }
    return LifeToolScaffold(
      title: 'Document Vault',
      subtitle: 'শুধু এই ফোনে · sync-এ যায় না',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addDoc,
        icon: const Icon(Icons.add_a_photo_rounded),
        label: const Text('যোগ করো'),
      ),
      children: [
        if (_docs.isEmpty) const ToolEmpty('কোনো document রাখা হয়নি।'),
        for (var i = 0; i < _docs.length; i++) ...[
          Builder(
            builder: (context) {
              final d = _docs[i];
              final expiry = DateTime.tryParse('${d['expiry'] ?? ''}');
              final daysLeft = expiry?.difference(DateTime.now()).inDays;
              return ToolCard(
                accent: c.primary,
                order: i,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text('${d['title']}')),
                      body: Center(
                        child: InteractiveViewer(
                          child: Image.file(
                            File('${d['file']}'),
                            cacheWidth: 240,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                onLongPress: () async {
                  if (await confirmDelete(context, '${d['title']}')) {
                    try {
                      await File('${d['file']}').delete();
                    } catch (_) {}
                    final all = _docs..removeWhere((e) => e['id'] == d['id']);
                    await LifeTools.saveList('vault_docs', all);
                    await LifeToolsNotifications.rescheduleAll();
                    if (mounted) setState(() {});
                  }
                },
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        File('${d['file']}'),
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                        cacheWidth: 240,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.description_rounded,
                          size: 40,
                          color: c.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${d['title']}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            expiry == null
                                ? 'মেয়াদের তারিখ দেওয়া হয়নি'
                                : 'মেয়াদ শেষ ${_fmtDate(expiry)}${daysLeft != null && daysLeft < 30 ? ' · মাত্র ${LifeTools.bnNum(daysLeft)} দিন বাকি!' : ''}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: daysLeft != null && daysLeft < 30
                                  ? c.expense
                                  : c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

// ─── জরুরি তথ্য কার্ড ───────────────────────────────────────────────────
// Sync-এ যায় না (ব্যক্তিগত)।

class EmergencyCardScreen extends StatefulWidget {
  const EmergencyCardScreen({super.key});

  @override
  State<EmergencyCardScreen> createState() => _EmergencyCardScreenState();
}

class _EmergencyCardScreenState extends State<EmergencyCardScreen> {
  Map<String, dynamic> get _info => LifeTools.mapOf('emergency');

  Future<void> _edit() async {
    final name = TextEditingController(text: '${_info['name'] ?? ''}');
    final blood = TextEditingController(text: '${_info['blood'] ?? ''}');
    final phone = TextEditingController(text: '${_info['phone'] ?? ''}');
    final contact = TextEditingController(text: '${_info['contact'] ?? ''}');
    final allergy = TextEditingController(text: '${_info['allergy'] ?? ''}');
    final note = TextEditingController(text: '${_info['note'] ?? ''}');
    final ok = await showToolSheet(
      context,
      title: 'জরুরি তথ্য বসাও',
      fields: [
        TextField(controller: name, decoration: toolField('নাম')),
        const SizedBox(height: 10),
        TextField(
          controller: blood,
          decoration: toolField('রক্তের গ্রুপ', hint: 'B+'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: phone,
          keyboardType: TextInputType.phone,
          decoration: toolField('জরুরি নম্বর (কার?)'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: contact,
          decoration: toolField('যোগাযোগের ব্যক্তি', hint: 'মা / ভাই…'),
        ),
        const SizedBox(height: 10),
        TextField(controller: allergy, decoration: toolField('অ্যালার্জি')),
        const SizedBox(height: 10),
        TextField(
          controller: note,
          decoration: toolField('অন্য তথ্য', hint: 'ওষুধ, অসুখ…'),
        ),
      ],
    );
    if (!ok) return;
    await LifeTools.saveMap('emergency', {
      'name': name.text.trim(),
      'blood': blood.text.trim(),
      'phone': phone.text.trim(),
      'contact': contact.text.trim(),
      'allergy': allergy.text.trim(),
      'note': note.text.trim(),
    });
    if (mounted) setState(() {});
  }

  String get _shareText {
    final i = _info;
    return [
      '🆘 জরুরি তথ্য',
      if ('${i['name'] ?? ''}'.isNotEmpty) 'নাম: ${i['name']}',
      if ('${i['blood'] ?? ''}'.isNotEmpty) 'রক্তের গ্রুপ: ${i['blood']}',
      if ('${i['phone'] ?? ''}'.isNotEmpty)
        'জরুরি নম্বর: ${i['phone']}${'${i['contact'] ?? ''}'.isEmpty ? '' : ' (${i['contact']})'}',
      if ('${i['allergy'] ?? ''}'.isNotEmpty) 'অ্যালার্জি: ${i['allergy']}',
      if ('${i['note'] ?? ''}'.isNotEmpty) 'অন্য তথ্য: ${i['note']}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final i = _info;
    final has = i.values.any((v) => '$v'.trim().isNotEmpty);
    return LifeToolScaffold(
      title: 'জরুরি তথ্য কার্ড',
      subtitle: 'বিপদে কাজে লাগবে · শুধু এই ফোনে থাকে',
      children: [
        ToolCard(
          accent: c.expense,
          order: 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.emergency_rounded, color: c.expense, size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      has ? '${i['name'] ?? 'জরুরি তথ্য'}' : 'তথ্য বসানো হয়নি',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  if ('${i['blood'] ?? ''}'.isNotEmpty)
                    Chip(
                      label: Text(
                        '🩸 ${i['blood']}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (has)
                Text(
                  _shareText,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.7,
                    color: c.textPrimary,
                  ),
                )
              else
                Text(
                  'রক্তের গ্রুপ, জরুরি নম্বর আর অ্যালার্জি বসিয়ে রাখো।',
                  style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _edit,
                icon: const Icon(Icons.edit_rounded),
                label: const Text('তথ্য বসাও / বদলাও'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: has
                    ? () => SharePlus.instance.share(
                        ShareParams(text: _shareText),
                      )
                    : null,
                icon: const Icon(Icons.share_rounded),
                label: const Text('Share করো'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ─── কাজা নামাজ ─────────────────────────────────────────────────────────

class QazaScreen extends StatefulWidget {
  const QazaScreen({super.key});

  @override
  State<QazaScreen> createState() => _QazaScreenState();
}

class _QazaScreenState extends State<QazaScreen> {
  Map<String, dynamic> get _counts => LifeTools.mapOf('qaza');
  List<Map<String, dynamic>> get _history => LifeTools.listOf('qaza_history');

  Future<void> _change(String waqt, int delta) async {
    final counts = _counts;
    final current = (counts[waqt] as num?)?.toInt() ?? 0;
    counts[waqt] = (current + delta).clamp(0, 1 << 30);
    await LifeTools.saveMap('qaza', counts);
    if (delta < 0 && current > 0) {
      await LifeTools.saveList('qaza_history', [
        ..._history,
        {'waqt': waqt, 'at': DateTime.now().toIso8601String()},
      ]);
    }
    if (mounted) setState(() {});
  }

  Future<void> _addMany() async {
    final days = TextEditingController();
    final ok = await showToolSheet(
      context,
      title: 'একসঙ্গে কাজা যোগ করো',
      saveLabel: 'যোগ করো',
      fields: [
        TextField(
          controller: days,
          keyboardType: TextInputType.number,
          decoration: toolField('কত দিনের নামাজ বাকি?'),
        ),
        const SizedBox(height: 8),
        const Text('প্রতিদিন ৫ ওয়াক্ত + বিতর ধরে যোগ হবে।'),
      ],
    );
    final d = int.tryParse(days.text.trim());
    if (!ok || d == null || d <= 0) return;
    final counts = _counts;
    for (final w in QazaMath.waqts) {
      counts[w] = ((counts[w] as num?)?.toInt() ?? 0) + d;
    }
    await LifeTools.saveMap('qaza', counts);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final counts = _counts;
    final total = QazaMath.total(counts);
    final todayDone = _history
        .where((h) => '${h['at']}'.startsWith(LifeTools.dayKey(DateTime.now())))
        .length;
    return LifeToolScaffold(
      title: 'কাজা নামাজ হিসাব',
      subtitle:
          'মোট বাকি ${LifeTools.bnNum(total)} ওয়াক্ত · আজ আদায় ${LifeTools.bnNum(todayDone)}টা',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addMany,
        icon: const Icon(Icons.add_rounded),
        label: const Text('দিন যোগ'),
      ),
      children: [
        ToolCard(
          accent: c.glow,
          order: 0,
          child: Text(
            total == 0
                ? 'আলহামদুলিল্লাহ, কোনো কাজা বাকি নেই।'
                : 'প্রতিদিন ১ ওয়াক্ত করে আদায় করলে ${LifeTools.bnNum(QazaMath.daysToFinish(total, 1))} দিনে, '
                      '৫ ওয়াক্ত করে করলে ${LifeTools.bnNum(QazaMath.daysToFinish(total, 5))} দিনে শেষ হবে ইনশাআল্লাহ।',
            style: TextStyle(fontSize: 13, height: 1.6, color: c.textPrimary),
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < QazaMath.waqts.length; i++) ...[
          ToolCard(
            accent: c.glow,
            order: i + 1,
            child: Row(
              children: [
                Icon(Icons.mosque_rounded, color: c.glow, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    QazaMath.names[QazaMath.waqts[i]]!,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => _change(QazaMath.waqts[i], 1),
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
                Text(
                  LifeTools.bnNum(
                    (counts[QazaMath.waqts[i]] as num?)?.toInt() ?? 0,
                  ),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                IconButton(
                  onPressed: () => _change(QazaMath.waqts[i], -1),
                  icon: Icon(Icons.check_circle_rounded, color: c.income),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 6),
        Text(
          'সবুজ টিক চাপলে এক ওয়াক্ত আদায় ধরা হবে, ইতিহাসে লেখা থাকবে।',
          style: TextStyle(fontSize: 11.5, color: c.textSecondary),
        ),
      ],
    );
  }
}

// ─── রমজান পরিকল্পনা ────────────────────────────────────────────────────

class RamadanPlanScreen extends StatefulWidget {
  const RamadanPlanScreen({super.key});

  @override
  State<RamadanPlanScreen> createState() => _RamadanPlanScreenState();
}

class _RamadanPlanScreenState extends State<RamadanPlanScreen> {
  Map<String, dynamic> get _plan => LifeTools.mapOf('ramadan');

  Future<void> _toggleDay(String key, String field) async {
    final plan = _plan;
    final days = plan['days'] is Map
        ? Map<String, dynamic>.from(plan['days'] as Map)
        : <String, dynamic>{};
    final day = days[key] is Map
        ? Map<String, dynamic>.from(days[key] as Map)
        : <String, dynamic>{};
    day[field] = day[field] != true;
    days[key] = day;
    plan['days'] = days;
    await LifeTools.saveMap('ramadan', plan);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final schedule = PrayerDayService.ramadanSchedule();
    final hijri = PrayerDayService.hijriOf(DateTime.now());
    final inRamadan = hijri.month == 9;
    final plan = _plan;
    final days = plan['days'] is Map
        ? Map<String, dynamic>.from(plan['days'] as Map)
        : <String, dynamic>{};
    final taraweehDone = days.values
        .where((d) => d is Map && d['taraweeh'] == true)
        .length;
    final fastDone = days.values
        .where((d) => d is Map && d['fast'] == true)
        .length;
    final khatmDays = QuranStudio.khatmDays;
    final khatm = QuranStudio.khatmPlan(days: khatmDays, alreadyRead: 0);

    String timeOf(DateTime d) =>
        '${LifeTools.bnNum(d.hour % 12 == 0 ? 12 : d.hour % 12)}:${LifeTools.bnNum(d.minute.toString().padLeft(2, '0'))}';

    return LifeToolScaffold(
      title: 'রমজান পরিকল্পনা',
      subtitle: inRamadan
          ? 'রমজান চলছে — আজ ${LifeTools.bnNum(hijri.day)} রমজান'
          : 'আগামী রমজান ${_fmtDate(schedule.first.date)} থেকে (চাঁদ দেখার ওপর নির্ভরশীল)',
      children: [
        ToolCard(
          accent: c.primary,
          order: 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'রোজা ${LifeTools.bnNum(fastDone)}টা · তারাবি ${LifeTools.bnNum(taraweehDone)} রাত',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'খতম পরিকল্পনা: ${LifeTools.bnNum(khatmDays)} দিনে শেষ করতে প্রতিদিন '
                '${LifeTools.bnNum(khatm.perDay)} আয়াত (প্রায় ${LifeTools.bnNum(khatm.pagesPerDay)} পৃষ্ঠা)। '
                'সেহরি-ইফতারের alarm নামাজের settings থেকে চালু থাকে।',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < schedule.length; i++) ...[
          Builder(
            builder: (context) {
              final day = schedule[i];
              final key = LifeTools.dayKey(day.date);
              final entry = days[key] is Map
                  ? Map<String, dynamic>.from(days[key] as Map)
                  : <String, dynamic>{};
              final isToday = key == LifeTools.dayKey(DateTime.now());
              return ToolCard(
                accent: isToday ? c.mediumPriority : c.primary,
                order: i + 1,
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: c.primary.withValues(alpha: 0.16),
                      child: Text(
                        LifeTools.bnNum(day.day),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: c.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_fmtDate(day.date)}${isToday ? ' · আজ' : ''}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'সেহরি শেষ ${timeOf(day.sehriEnd)} · ইফতার ${timeOf(day.iftar)}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilterChip(
                      label: const Text('রোজা'),
                      selected: entry['fast'] == true,
                      onSelected: (_) => _toggleDay(key, 'fast'),
                    ),
                    const SizedBox(width: 6),
                    FilterChip(
                      label: const Text('তারাবি'),
                      selected: entry['taraweeh'] == true,
                      onSelected: (_) => _toggleDay(key, 'taraweeh'),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

// ─── Widget তথ্য ────────────────────────────────────────────────────────

class WidgetInfoScreen extends StatelessWidget {
  const WidgetInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return LifeToolScaffold(
      title: 'Home screen widget',
      subtitle: HomeWidgetData.summaryLine(),
      children: [
        ToolCard(
          accent: c.secondary,
          order: 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Widget-এ যা দেখাবে',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '🕌 এখন কোন ওয়াক্ত, শেষ হতে কত বাকি (countdown)\n'
                '✅ আজকের বাকি কাজ কয়টা\n'
                '📿 আজকের তাসবিহ মোট\n\n'
                'বসাতে: home screen-এ চেপে ধরে Widgets → LifeOS বেছে নাও। '
                'তথ্য অ্যাপ খুললেই হালনাগাদ হয়, countdown widget নিজে প্রতি মিনিটে বদলায়।',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.7,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () async {
                  await HomeWidgetData.push();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Widget-এর তথ্য হালনাগাদ হয়েছে'),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('এখনই হালনাগাদ করো'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── অ্যাপ lock settings ────────────────────────────────────────────────

class AppLockSettingsScreen extends StatefulWidget {
  const AppLockSettingsScreen({super.key});

  @override
  State<AppLockSettingsScreen> createState() => _AppLockSettingsScreenState();
}

class _AppLockSettingsScreenState extends State<AppLockSettingsScreen> {
  bool _bioAvailable = false;

  @override
  void initState() {
    super.initState();
    Biometric.available().then((v) {
      if (mounted) setState(() => _bioAvailable = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final enabled = AppLockConfig.enabled;
    return LifeToolScaffold(
      title: 'অ্যাপ lock',
      subtitle: enabled ? 'চালু আছে' : 'বন্ধ আছে',
      children: [
        ToolCard(
          accent: c.mediumPriority,
          order: 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    enabled ? Icons.lock_rounded : Icons.lock_open_rounded,
                    color: c.mediumPriority,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      enabled
                          ? 'LifeOS খুলতে PIN/fingerprint লাগবে'
                          : 'PIN বসিয়ে lock চালু করো',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'ভুল PIN বারবার দিলে অপেক্ষা বাড়বে। ২ মিনিটের বেশি অ্যাপের বাইরে থাকলে ফিরে আবার lock হবে। '
                'PIN ভুলে গেলে ফেরত পাওয়ার উপায় নেই — মনে রাখো।'
                '${_bioAvailable ? '' : '\nএই ফোনে fingerprint বসানো পাওয়া যায়নি, শুধু PIN চলবে।'}',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              if (!enabled)
                FilledButton.icon(
                  onPressed: () async {
                    if (await showSetPinSheet(context) && mounted) {
                      setState(() {});
                    }
                  },
                  icon: const Icon(Icons.lock_rounded),
                  label: const Text('PIN বসিয়ে চালু করো'),
                )
              else ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Fingerprint দিয়ে খোলা যাবে'),
                  value: AppLockConfig.useBiometric,
                  onChanged: (v) async {
                    await AppLockConfig.setBiometric(v);
                    if (mounted) setState(() {});
                  },
                ),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          if (await showSetPinSheet(context) && mounted) {
                            setState(() {});
                          }
                        },
                        icon: const Icon(Icons.pin_rounded),
                        label: const Text('PIN বদলাও'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await AppLockConfig.disable();
                          if (mounted) setState(() {});
                        },
                        icon: const Icon(Icons.lock_open_rounded),
                        label: const Text('বন্ধ করো'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

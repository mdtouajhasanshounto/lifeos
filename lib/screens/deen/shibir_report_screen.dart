import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:typed_data' show BytesBuilder, Uint8List;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/shibir_report.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';

const _monthNames = [
  'জানুয়ারি',
  'ফেব্রুয়ারি',
  'মার্চ',
  'এপ্রিল',
  'মে',
  'জুন',
  'জুলাই',
  'আগস্ট',
  'সেপ্টেম্বর',
  'অক্টোবর',
  'নভেম্বর',
  'ডিসেম্বর',
];
const _dayNames = [
  'সোমবার',
  'মঙ্গলবার',
  'বুধবার',
  'বৃহস্পতিবার',
  'শুক্রবার',
  'শনিবার',
  'রবিবার',
];

String _monthLabel(String month) {
  final p = month.split('-');
  return '${_monthNames[int.parse(p[1]) - 1]} ${p[0]}';
}

String _dateLabel(DateTime d) =>
    '${_dayNames[d.weekday - 1]}, ${d.day} ${_monthNames[d.month - 1]} ${d.year}';

/// শিবির ব্যক্তিগত রিপোর্ট: আজকের ফরম, মাসের ছক, পরিকল্পনা,
/// তুলনা আর অন্যের রিপোর্ট — সব এক পর্দায় ট্যাবে।
class ShibirReportScreen extends StatefulWidget {
  const ShibirReportScreen({super.key});

  @override
  State<ShibirReportScreen> createState() => _ShibirReportScreenState();
}

class _ShibirReportScreenState extends State<ShibirReportScreen> {
  int _tab = 0;
  late DateTime _date;
  late String _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _date = DateTime(now.year, now.month, now.day);
    _month = shibirMonthKey(now);
  }

  void _shiftMonth(int delta) {
    final p = _month.split('-');
    final d = DateTime(int.parse(p[0]), int.parse(p[1]) + delta, 1);
    setState(() => _month = shibirMonthKey(d));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'শিবির রিপোর্ট',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          'লেখা লাগবে না — শুধু টিক আর +/−',
                          style: TextStyle(
                            fontSize: 12,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'ফাইল import',
                    onPressed: () => _import(context),
                    icon: Icon(
                      Icons.file_download_outlined,
                      color: c.textPrimary,
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'শেয়ার',
                    icon: Icon(Icons.share_outlined, color: c.textPrimary),
                    onSelected: (v) => _share(context, v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'file',
                        child: Text('মাসের ফাইল পাঠান (দায়িত্বশীলকে)'),
                      ),
                      PopupMenuItem(
                        value: 'pdf',
                        child: Text('মাসের PDF শেয়ার'),
                      ),
                      PopupMenuItem(
                        value: 'text',
                        child: Text('মাসের text শেয়ার'),
                      ),
                      PopupMenuItem(
                        value: 'day_text',
                        child: Text('আজকের text শেয়ার'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            _MonthBar(
              month: _month,
              onPrev: () => _shiftMonth(-1),
              onNext: () => _shiftMonth(1),
            ),
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: Hive.box('deen_meta').listenable(),
                builder: (context, _, _) => switch (_tab) {
                  0 => _DayForm(
                    date: _date,
                    onDateChanged: (d) => setState(() {
                      _date = d;
                      _month = shibirMonthKey(d);
                    }),
                  ),
                  1 => _MonthTab(
                    month: _month,
                    onOpenDay: (d) => setState(() {
                      _date = d;
                      _tab = 0;
                    }),
                  ),
                  2 => _PlanTab(month: _month),
                  3 => _CompareTab(month: _month, date: _date),
                  _ => _PeopleTab(month: _month),
                },
              ),
            ),
            NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.today_outlined),
                  label: 'আজ',
                ),
                NavigationDestination(
                  icon: Icon(Icons.calendar_month_outlined),
                  label: 'মাস',
                ),
                NavigationDestination(
                  icon: Icon(Icons.flag_outlined),
                  label: 'পরিকল্পনা',
                ),
                NavigationDestination(
                  icon: Icon(Icons.compare_arrows_rounded),
                  label: 'তুলনা',
                ),
                NavigationDestination(
                  icon: Icon(Icons.people_outline_rounded),
                  label: 'অন্যেরা',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _import(BuildContext context) async {
    String? text;
    try {
      text = await const MethodChannel('lifeos/file_picker')
          .invokeMethod<String>('pickTextFile');
    } on MissingPluginException {
      text = null;
    } on PlatformException {
      text = null;
    }
    if (text == null || text.trim().isEmpty) {
      // ফাইল বাছাই না হলে clipboard থেকে চেষ্টা (text আকারে পাঠানো ফাইল)।
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      text = clip?.text;
    }
    if (!context.mounted) return;
    if (text == null || text.trim().isEmpty) {
      _toast(context, 'ফাইল বাছাই হয়নি।');
      return;
    }
    final result = await ShibirStore.importJson(text);
    if (!context.mounted) return;
    _toast(context, result.message);
    if (result.ok) setState(() => _tab = 4);
  }

  Future<void> _share(BuildContext context, String kind) async {
    try {
      switch (kind) {
        case 'text':
          await SharePlus.instance.share(
            ShareParams(text: ShibirStore.monthText(_month)),
          );
        case 'day_text':
          await SharePlus.instance.share(
            ShareParams(text: ShibirStore.dayText(_date)),
          );
        case 'file':
          final file = await _writeTemp(
            'shibir-report-$_month.lifeos.json',
            ShibirStore.monthFileJson(_month),
          );
          await SharePlus.instance.share(
            ShareParams(
              files: [XFile(file.path, mimeType: 'application/json')],
              text:
                  '${ShibirStore.myName}-এর ${_monthLabel(_month)} মাসের রিপোর্ট',
            ),
          );
        case 'pdf':
          if (!context.mounted) return;
          await showDialog<void>(
            context: context,
            builder: (_) => _PdfDialog(month: _month),
          );
      }
    } catch (_) {
      if (context.mounted) _toast(context, 'শেয়ার করা যায়নি।');
    }
  }
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<File> _writeTemp(String name, String content) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsString(content, flush: true);
  return file;
}

class _MonthBar extends StatelessWidget {
  final String month;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  const _MonthBar({
    required this.month,
    required this.onPrev,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            onPressed: onPrev,
            icon: Icon(Icons.chevron_left_rounded, color: c.textPrimary),
          ),
          Text(
            _monthLabel(month),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          IconButton(
            onPressed: onNext,
            icon: Icon(Icons.chevron_right_rounded, color: c.textPrimary),
          ),
        ],
      ),
    );
  }
}

BoxDecoration _card(AppColors c, {bool highlight = false}) => BoxDecoration(
  color: c.cardColor,
  borderRadius: BorderRadius.circular(12),
  border: Border.all(
    color: highlight ? c.highPriority : c.textSecondary.withValues(alpha: 0.22),
    width: highlight ? 1.4 : 1,
  ),
);

class _StepButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;
  const _StepButton({
    required this.icon,
    required this.onTap,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Material(
      color: filled ? c.highPriority : Colors.transparent,
      shape: CircleBorder(
        side: BorderSide(
          color: filled
              ? c.highPriority
              : c.textSecondary.withValues(alpha: 0.4),
        ),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        onLongPress: () {
          for (var i = 0; i < 10; i++) {
            onTap();
          }
        },
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(
            icon,
            size: 20,
            color: filled ? Colors.white : c.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// একটা সংখ্যার সারি: নাম বাঁয়ে, − সংখ্যা + ডানে। লম্বা চাপে ১০ গুণ।
class _ValueRow extends StatelessWidget {
  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final double step;
  final double max;
  const _ValueRow({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.step,
    required this.max,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: c.textSecondary),
            ),
          ),
          _StepButton(
            icon: Icons.remove_rounded,
            onTap: () => onChanged((value - step).clamp(0, max)),
          ),
          SizedBox(
            width: 52,
            child: Text(
              shibirNum(value),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
          ),
          _StepButton(
            icon: Icons.add_rounded,
            filled: true,
            onTap: () => onChanged((value + step).clamp(0, max)),
          ),
        ],
      ),
    );
  }
}

class _TickRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _TickRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: c.textSecondary),
            ),
          ),
          Material(
            color: value ? c.income : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onChanged(!value),
              child: Container(
                width: 64,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: value
                        ? c.income
                        : c.textSecondary.withValues(alpha: 0.4),
                  ),
                ),
                child: Icon(
                  Icons.check_rounded,
                  color: value ? Colors.white : c.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final int index;
  final ShibirSection section;
  final ShibirValues values;
  final ValueChanged<ShibirValues>? onChanged;
  final double Function(ShibirField field)? stepOf;
  final String? badge;
  const _SectionCard({
    required this.index,
    required this.section,
    required this.values,
    this.onChanged,
    this.stepOf,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: _card(c),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 11,
                backgroundColor: c.highPriority,
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  section.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              if (badge != null)
                Text(badge!, style: TextStyle(fontSize: 11, color: c.income)),
            ],
          ),
          const SizedBox(height: 4),
          for (final field in section.fields)
            if (field.isTick)
              _TickRow(
                label: field.label,
                value: (values[field.id] ?? 0) > 0,
                onChanged: onChanged == null
                    ? (_) {}
                    : (v) => onChanged!({...values, field.id: v ? 1 : 0}),
              )
            else
              _ValueRow(
                label: field.label,
                value: values[field.id] ?? 0,
                step: stepOf?.call(field) ?? field.step,
                max: field.max,
                onChanged: onChanged == null
                    ? (_) {}
                    : (v) => onChanged!({...values, field.id: v}),
              ),
        ],
      ),
    );
  }
}

// ─── আজকের ফরম ─────────────────────────────────────────────────────────
class _DayForm extends StatefulWidget {
  final DateTime date;
  final ValueChanged<DateTime> onDateChanged;
  const _DayForm({required this.date, required this.onDateChanged});

  @override
  State<_DayForm> createState() => _DayFormState();
}

class _DayFormState extends State<_DayForm> {
  late ShibirValues _values;
  late bool _prayerManual;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_DayForm old) {
    super.didUpdateWidget(old);
    if (old.date != widget.date) _load();
  }

  void _load() {
    _values = ShibirStore.day(widget.date);
    _prayerManual = ShibirStore.prayerManual(widget.date);
  }

  Future<void> _save() async {
    await ShibirStore.saveDay(
      widget.date,
      _values,
      prayerManual: _prayerManual,
    );
    unawaited(DeenNotifications.scheduleShibirReminder());
    if (mounted) _toast(context, 'রিপোর্ট save হয়েছে।');
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final review = ShibirStore.ownReview(widget.date);
    final score = shibirDayScore(
      _values,
      plan: ShibirStore.plan(shibirMonthKey(widget.date)).isEmpty
          ? null
          : ShibirStore.plan(shibirMonthKey(widget.date)),
      daysInMonth: shibirDaysInMonth(widget.date.year, widget.date.month),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => widget.onDateChanged(
                widget.date.subtract(const Duration(days: 1)),
              ),
              icon: Icon(Icons.chevron_left_rounded, color: c.textPrimary),
            ),
            Expanded(
              child: Text(
                _dateLabel(widget.date),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ),
            IconButton(
              onPressed:
                  widget.date.isBefore(
                    DateTime(
                      DateTime.now().year,
                      DateTime.now().month,
                      DateTime.now().day,
                    ),
                  )
                  ? () => widget.onDateChanged(
                      widget.date.add(const Duration(days: 1)),
                    )
                  : null,
              icon: Icon(Icons.chevron_right_rounded, color: c.textPrimary),
            ),
          ],
        ),
        Text(
          'আজকের অগ্রগতি ${(score * 100).round()}%'
          '${ShibirStore.dayTouched(widget.date) ? '' : ' · এখনো save হয়নি'}',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: c.textSecondary),
        ),
        const SizedBox(height: 10),
        if (review != null) _ReviewCard(review: review),
        for (var i = 0; i < ShibirForm.sections.length; i++)
          _SectionCard(
            index: i,
            section: ShibirForm.sections[i],
            values: _values,
            badge: ShibirForm.sections[i].id == 'prayer'
                ? (_prayerManual ? 'হাতে বসানো' : 'অ্যাপ থেকে নিজে আসে')
                : null,
            onChanged: (v) => setState(() {
              if (ShibirForm.sections[i].id == 'prayer') {
                _prayerManual = true;
              }
              _values = v;
            }),
          ),
        if (_prayerManual)
          TextButton.icon(
            onPressed: () => setState(() {
              _prayerManual = false;
              _values = ShibirStore.day(widget.date);
              // tracker-এর মান ফিরিয়ে আনতে manual চিহ্ন সরিয়ে পড়া:
              final log = DeenStore.dayLog(DeenStore.dayKey(widget.date));
              var j = 0, a = 0, q = 0;
              for (final e in log.values) {
                if (e.mode == SalahMode.jamaat) j++;
                if (e.mode == SalahMode.alone) a++;
                if (e.mode == SalahMode.qada) q++;
              }
              _values = {
                ..._values,
                'prayer_jamaat': j.toDouble(),
                'prayer_alone': a.toDouble(),
                'prayer_qada': q.toDouble(),
              };
            }),
            icon: const Icon(Icons.sync_rounded, size: 18),
            label: const Text('নামাজ tracker থেকে আবার নিন'),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.save_outlined),
          label: const Text('Save করুন'),
        ),
      ],
    );
  }
}

class _ReviewCard extends StatelessWidget {
  final ShibirReview review;
  const _ReviewCard({required this.review});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: _card(c, highlight: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.verified_rounded, size: 18, color: c.income),
              const SizedBox(width: 6),
              Text(
                'দায়িত্বশীল দেখেছেন — ${review.reviewer}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
          if (review.feedback.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final f in review.feedback) Chip(label: Text(f))],
            ),
          ],
          if (review.note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(review.note, style: TextStyle(color: c.textPrimary)),
          ],
          if (review.signature.isNotEmpty) ...[
            const SizedBox(height: 8),
            _SignatureView(strokes: review.signature, height: 64),
          ],
        ],
      ),
    );
  }
}

class _SignatureView extends StatelessWidget {
  final List<List<double>> strokes;
  final double height;
  const _SignatureView({required this.strokes, this.height = 90});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(10),
      ),
      child: CustomPaint(painter: _SignaturePainter(strokes)),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  final List<List<double>> strokes;
  const _SignaturePainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF1B1C21)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final line in strokes) {
      for (var i = 0; i + 3 < line.length; i += 2) {
        canvas.drawLine(
          Offset(line[i] * size.width, line[i + 1] * size.height),
          Offset(line[i + 2] * size.width, line[i + 3] * size.height),
          paint,
        );
      }
      if (line.length == 2) {
        canvas.drawCircle(
          Offset(line[0] * size.width, line[1] * size.height),
          1.6,
          Paint()..color = const Color(0xFF1B1C21),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SignaturePainter old) => old.strokes != strokes;
}

// ─── মাসের ছক ───────────────────────────────────────────────────────────
class _MonthTab extends StatefulWidget {
  final String month;
  final ValueChanged<DateTime> onOpenDay;
  const _MonthTab({required this.month, required this.onOpenDay});

  @override
  State<_MonthTab> createState() => _MonthTabState();
}

class _MonthTabState extends State<_MonthTab> {
  int? _selectedDay;

  @override
  Widget build(BuildContext context) {
    final data = ShibirStore.monthData(widget.month);
    final p = widget.month.split('-');
    final year = int.parse(p[0]), mon = int.parse(p[1]);
    final now = DateTime.now();
    final selected =
        _selectedDay ?? (shibirMonthKey(now) == widget.month ? now.day : 1);
    final selectedDate = DateTime(year, mon, selected);
    final selectedKey = DeenStore.dayKey(selectedDate);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        _MonthSummary(data: data),
        const SizedBox(height: 12),
        _MonthGrid(
          data: data,
          selectedDay: selected,
          onSelect: (d) => setState(() => _selectedDay = d),
          reviewOf: (key) => ShibirStore.ownReview(DateTime.parse(key)) != null,
        ),
        const SizedBox(height: 12),
        _DayDetailCard(
          date: selectedDate,
          values: data.days[selectedKey],
          review: ShibirStore.ownReview(selectedDate),
          actionLabel: 'এই দিনের পুরো ফরম খুলুন',
          onAction: () => widget.onOpenDay(selectedDate),
        ),
        const SizedBox(height: 16),
        _WeekSummaryCard(),
        const SizedBox(height: 10),
        _PrevMonthCard(month: widget.month),
      ],
    );
  }
}

class _MonthSummary extends StatelessWidget {
  final ShibirMonthData data;
  const _MonthSummary({required this.data});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final totals = data.totals;
    Widget stat(String value, String label, {bool accent = false}) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: accent ? c.highPriority : c.textPrimary,
            ),
          ),
          Text(label, style: TextStyle(fontSize: 11, color: c.textSecondary)),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: _card(c),
      child: Row(
        children: [
          stat('${data.filledDates.length}/${data.daysInMonth}', 'দিন পূরণ'),
          stat(shibirNum(totals['quran_ayah'] ?? 0), 'আয়াত'),
          stat(
            '${(data.averageScore * 100).round()}%',
            'গড় অগ্রগতি',
            accent: true,
          ),
          if (data.planScore != null)
            stat('${(data.planScore! * 100).round()}%', 'পরিকল্পনার হলো'),
        ],
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  final ShibirMonthData data;
  final int selectedDay;
  final ValueChanged<int> onSelect;
  final bool Function(String dateKey) reviewOf;
  const _MonthGrid({
    required this.data,
    required this.selectedDay,
    required this.onSelect,
    required this.reviewOf,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final p = data.month.split('-');
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 6,
        mainAxisSpacing: 7,
        crossAxisSpacing: 7,
        childAspectRatio: 0.82,
      ),
      itemCount: data.daysInMonth,
      itemBuilder: (context, i) {
        final day = i + 1;
        final date = DateTime(int.parse(p[0]), int.parse(p[1]), day);
        final key = DeenStore.dayKey(date);
        final values = data.days[key];
        final score = values == null
            ? null
            : shibirDayScore(
                values,
                plan: data.plan.isEmpty ? null : data.plan,
                daysInMonth: data.daysInMonth,
              );
        final selected = day == selectedDay;
        return Material(
          color: selected
              ? c.highPriority.withValues(alpha: 0.18)
              : c.cardColor,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onSelect(day),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected
                      ? c.highPriority
                      : c.textSecondary.withValues(alpha: 0.22),
                  width: selected ? 1.4 : 1,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '$day',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: values == null ? c.textSecondary : c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var dot = 0; dot < 5; dot++)
                        Container(
                          width: 5,
                          height: 5,
                          margin: const EdgeInsets.symmetric(horizontal: 1.2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: score != null && score * 5 > dot
                                ? c.highPriority
                                : c.textSecondary.withValues(alpha: 0.3),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    score == null
                        ? '—'
                        : '${(score * 100).round()}%${reviewOf(key) ? ' ✓' : ''}',
                    style: TextStyle(fontSize: 10, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DayDetailCard extends StatelessWidget {
  final DateTime date;
  final ShibirValues? values;
  final ShibirReview? review;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _DayDetailCard({
    required this.date,
    required this.values,
    this.review,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final v = values ?? const <String, double>{};
    String line(String label, String value) => '$label|$value';
    final rows = <String>[
      line(
        'কুরআন',
        '${shibirNum(v['quran_ayah'] ?? 0)} আয়াত, ${shibirNum(v['quran_surah'] ?? 0)} সূরা',
      ),
      line('হাদিস', '${shibirNum(v['hadith_count'] ?? 0)}টি'),
      line(
        'সাহিত্য',
        '${shibirNum((v['lit_islamic'] ?? 0) + (v['lit_other'] ?? 0))} পৃষ্ঠা',
      ),
      line('পাঠ্যপুস্তক', '${shibirNum(v['textbook_hours'] ?? 0)} ঘণ্টা'),
      line(
        'ক্লাস',
        'উপস্থিতি ${shibirNum(v['class_present'] ?? 0)}/${shibirNum(v['class_count'] ?? 0)}',
      ),
      line(
        'নামাজ',
        'জামায়াত ${shibirNum(v['prayer_jamaat'] ?? 0)}/৫, একা ${shibirNum(v['prayer_alone'] ?? 0)}, কাজা ${shibirNum(v['prayer_qada'] ?? 0)}',
      ),
      line(
        'যোগাযোগ',
        '${shibirNum(ShibirForm.sections[6].fields.fold(0.0, (a, f) => a + (v[f.id] ?? 0)) + ShibirForm.sections[7].fields.fold(0.0, (a, f) => a + (v[f.id] ?? 0)))} জন',
      ),
      line(
        'বিতরণ',
        '${shibirNum(ShibirForm.sections[8].fields.fold(0.0, (a, f) => a + (v[f.id] ?? 0)))}টি',
      ),
      line(
        'দায়িত্ব পালন',
        '${shibirNum((v['dawah_hours'] ?? 0) + (v['org_hours'] ?? 0))} ঘণ্টা',
      ),
      line(
        'পত্রিকা, শরীরচর্চা, আত্মসমালোচনা',
        [
          (v['newspaper'] ?? 0) > 0 ? 'হ্যাঁ' : 'না',
          (v['exercise'] ?? 0) > 0 ? 'হ্যাঁ' : 'না',
          (v['self_review'] ?? 0) > 0 ? 'হ্যাঁ' : 'না',
        ].join(' · '),
      ),
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _card(c, highlight: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _dateLabel(date),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              if (values != null)
                Chip(label: Text('${(shibirDayScore(v) * 100).round()}% পূরণ')),
            ],
          ),
          if (values == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'এই দিনের রিপোর্ট এখনো পূরণ হয়নি।',
                style: TextStyle(color: c.textSecondary),
              ),
            )
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.split('|').first,
                        style: TextStyle(color: c.textSecondary),
                      ),
                    ),
                    Text(
                      row.split('|').last,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
          if (review != null) ...[
            const SizedBox(height: 10),
            _ReviewCard(review: review!),
          ],
          if (actionLabel != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeekSummaryCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final s = ShibirStore.weekSummary(DateTime.now());
    String delta(String id) {
      final d = (s.last7[id] ?? 0) - (s.prev7[id] ?? 0);
      if (d == 0) return 'একই';
      return d > 0 ? '+${shibirNum(d)}' : shibirNum(d);
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _card(c),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'সপ্তাহের সারাংশ',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'গত ৭ দিন: আয়াত ${shibirNum(s.last7['quran_ayah'] ?? 0)} (${delta('quran_ayah')}), '
            'হাদিস ${shibirNum(s.last7['hadith_count'] ?? 0)} (${delta('hadith_count')}), '
            'জামায়াত ${shibirNum(s.last7['prayer_jamaat'] ?? 0)} (${delta('prayer_jamaat')})',
            style: TextStyle(color: c.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 6),
          Text(
            'সবচেয়ে কম হচ্ছে: ${s.weakest.map((e) => e.title).join(', ')}',
            style: TextStyle(color: c.highPriority, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _PrevMonthCard extends StatelessWidget {
  final String month;
  const _PrevMonthCard({required this.month});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final p = month.split('-');
    final prevDate = DateTime(int.parse(p[0]), int.parse(p[1]) - 1, 1);
    final prev = ShibirStore.monthData(shibirMonthKey(prevDate));
    final cur = ShibirStore.monthData(month);
    String cmp(String label, double a, double b) =>
        '$label ${shibirNum(a)} (আগের মাস ${shibirNum(b)})';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _card(c),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'আগের মাসের সঙ্গে তুলনা',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${cmp('আয়াত', cur.totals['quran_ayah'] ?? 0, prev.totals['quran_ayah'] ?? 0)} · '
            '${cmp('হাদিস', cur.totals['hadith_count'] ?? 0, prev.totals['hadith_count'] ?? 0)} · '
            'গড় অগ্রগতি ${(cur.averageScore * 100).round()}% '
            '(আগের মাস ${(prev.averageScore * 100).round()}%)',
            style: TextStyle(color: c.textSecondary, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

// ─── মাসিক পরিকল্পনা ────────────────────────────────────────────────────
double _planStep(ShibirField f) {
  if (f.isTick) return 1;
  return switch (f.id) {
    'quran_ayah' => 10,
    'hadith_count' || 'lit_islamic' || 'lit_other' => 5,
    'textbook_hours' || 'dawah_hours' || 'org_hours' => 1,
    'prayer_jamaat' || 'prayer_alone' || 'prayer_qada' => 5,
    _ => f.step,
  };
}

class _PlanTab extends StatefulWidget {
  final String month;
  const _PlanTab({required this.month});

  @override
  State<_PlanTab> createState() => _PlanTabState();
}

class _PlanTabState extends State<_PlanTab> {
  late ShibirValues _plan;

  @override
  void initState() {
    super.initState();
    _plan = {...ShibirStore.plan(widget.month)};
  }

  @override
  void didUpdateWidget(_PlanTab old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) {
      _plan = {...ShibirStore.plan(widget.month)};
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final data = ShibirStore.monthData(widget.month);
    final totals = data.totals;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        Text(
          '${_monthLabel(widget.month)} মাসের পরিকল্পনা — পুরো মাসে মোট কত করতে চান। '
          'লম্বা চাপে ১০ গুণ বাড়ে।',
          style: TextStyle(fontSize: 13, color: c.textSecondary),
        ),
        const SizedBox(height: 12),
        if (data.planScore != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: _card(c),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'পরিকল্পনার ${(data.planScore! * 100).round()}% হয়েছে',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                for (final f in ShibirForm.fields)
                  if ((_plan[f.id] ?? 0) > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(
                              f.label,
                              style: TextStyle(
                                fontSize: 12,
                                color: c.textSecondary,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 4,
                            child: LinearProgressIndicator(
                              value: ((totals[f.id] ?? 0) / _plan[f.id]!).clamp(
                                0,
                                1,
                              ),
                              minHeight: 7,
                              borderRadius: BorderRadius.circular(4),
                              color: (totals[f.id] ?? 0) >= _plan[f.id]!
                                  ? c.income
                                  : c.highPriority,
                              backgroundColor: c.textSecondary.withValues(
                                alpha: 0.2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${shibirNum(totals[f.id] ?? 0)}/${shibirNum(_plan[f.id]!)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: c.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        for (var i = 0; i < ShibirForm.sections.length; i++)
          _SectionCard(
            index: i,
            section: ShibirForm.sections[i],
            values: _plan,
            stepOf: _planStep,
            onChanged: (v) => setState(() => _plan = v),
          ),
        FilledButton.icon(
          onPressed: () async {
            await ShibirStore.savePlan(widget.month, _plan);
            if (mounted) _toast(context, 'পরিকল্পনা save হয়েছে।');
          },
          icon: const Icon(Icons.save_outlined),
          label: const Text('পরিকল্পনা save করুন'),
        ),
      ],
    );
  }
}

// ─── তুলনা ──────────────────────────────────────────────────────────────
class _CompareTab extends StatefulWidget {
  final String month;
  final DateTime date;
  const _CompareTab({required this.month, required this.date});

  @override
  State<_CompareTab> createState() => _CompareTabState();
}

class _CompareTabState extends State<_CompareTab> {
  String? _personId;
  bool _monthly = true;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final people = ShibirStore.people();
    if (people.isEmpty) {
      return _EmptyNote(
        icon: Icons.compare_arrows_rounded,
        text: 'তুলনা করতে আগে অন্য কারও রিপোর্ট ফাইল import করুন।',
      );
    }
    final person =
        people.where((p) => p.id == _personId).firstOrNull ?? people.first;
    final mine = ShibirStore.monthData(widget.month);
    final theirs =
        person.months[widget.month] ??
        ShibirMonthData(month: widget.month, days: const {}, plan: const {});
    final dateKey = DeenStore.dayKey(widget.date);
    final myValues = _monthly
        ? mine.averages
        : (mine.days[dateKey] ?? const {});
    final theirValues = _monthly
        ? theirs.averages
        : (theirs.days[dateKey] ?? const {});

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final p in people)
              ChoiceChip(
                label: Text(p.name),
                selected: p.id == person.id,
                onSelected: (_) => setState(() => _personId = p.id),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('দিনের')),
            ButtonSegment(value: true, label: Text('মাসের গড়')),
          ],
          selected: {_monthly},
          onSelectionChanged: (s) => setState(() => _monthly = s.first),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _Legend(color: c.highPriority, label: 'আমি'),
            const SizedBox(width: 16),
            _Legend(color: const Color(0xFF5B8DEF), label: person.name),
          ],
        ),
        const SizedBox(height: 10),
        for (final section in ShibirForm.sections)
          _CompareSection(
            section: section,
            mine: myValues,
            theirs: theirValues,
          ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _card(c),
          child: Text(
            _compareSummary(myValues, theirValues, person.name),
            style: TextStyle(color: c.textPrimary, fontSize: 13),
          ),
        ),
      ],
    );
  }

  String _compareSummary(ShibirValues mine, ShibirValues theirs, String name) {
    final ahead = <String>[];
    final behind = <String>[];
    for (final section in ShibirForm.sections) {
      final a = shibirSectionScore(section, mine);
      final b = shibirSectionScore(section, theirs);
      if (a > b + 0.05) ahead.add(section.title);
      if (b > a + 0.05) behind.add(section.title);
    }
    return 'এগিয়ে আছেন: ${ahead.isEmpty ? '—' : ahead.join(', ')}।\n'
        '$name এগিয়ে: ${behind.isEmpty ? '—' : behind.join(', ')}।';
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  const _Legend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: c.textPrimary, fontSize: 13)),
      ],
    );
  }
}

class _CompareSection extends StatelessWidget {
  final ShibirSection section;
  final ShibirValues mine;
  final ShibirValues theirs;
  const _CompareSection({
    required this.section,
    required this.mine,
    required this.theirs,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: _card(c),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            section.title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          for (final f in section.fields) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    f.label,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ),
                Text(
                  '${shibirNum(mine[f.id] ?? 0)} বনাম ${shibirNum(theirs[f.id] ?? 0)}',
                  style: TextStyle(fontSize: 12, color: c.textPrimary),
                ),
                const SizedBox(width: 6),
                _DiffChip(diff: (mine[f.id] ?? 0) - (theirs[f.id] ?? 0)),
              ],
            ),
            const SizedBox(height: 4),
            _CompareBar(
              mine: mine[f.id] ?? 0,
              theirs: theirs[f.id] ?? 0,
              myColor: c.highPriority,
              theirColor: const Color(0xFF5B8DEF),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class _DiffChip extends StatelessWidget {
  final double diff;
  const _DiffChip({required this.diff});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    if (diff == 0) {
      return Text(
        'সমান',
        style: TextStyle(fontSize: 11, color: c.textSecondary),
      );
    }
    final ahead = diff > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: (ahead ? c.income : c.highPriority).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        ahead ? '+${shibirNum(diff)} এগিয়ে' : '${shibirNum(diff)} কম',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: ahead ? c.income : c.highPriority,
        ),
      ),
    );
  }
}

class _CompareBar extends StatelessWidget {
  final double mine;
  final double theirs;
  final Color myColor;
  final Color theirColor;
  const _CompareBar({
    required this.mine,
    required this.theirs,
    required this.myColor,
    required this.theirColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final maxV = [mine, theirs, 1.0].reduce((a, b) => a > b ? a : b);
    Widget bar(double v, Color color) => LinearProgressIndicator(
      value: (v / maxV).clamp(0, 1),
      minHeight: 6,
      borderRadius: BorderRadius.circular(3),
      color: color,
      backgroundColor: c.textSecondary.withValues(alpha: 0.18),
    );
    return Column(
      children: [
        bar(mine, myColor),
        const SizedBox(height: 3),
        bar(theirs, theirColor),
      ],
    );
  }
}

class _EmptyNote extends StatelessWidget {
  final IconData icon;
  final String text;
  const _EmptyNote({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: c.textSecondary),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── অন্যের রিপোর্ট ─────────────────────────────────────────────────────
class _PeopleTab extends StatefulWidget {
  final String month;
  const _PeopleTab({required this.month});

  @override
  State<_PeopleTab> createState() => _PeopleTabState();
}

class _PeopleTabState extends State<_PeopleTab> {
  String? _personId;
  int? _selectedDay;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final people = ShibirStore.people();
    if (people.isEmpty) {
      return _EmptyNote(
        icon: Icons.people_outline_rounded,
        text:
            'এখনো কারও রিপোর্ট import হয়নি।\n'
            'ওপরের import বোতামে অন্যের পাঠানো ফাইল বাছুন।',
      );
    }
    final person =
        people.where((p) => p.id == _personId).firstOrNull ?? people.first;
    final data = person.months[widget.month];
    final p = widget.month.split('-');
    final year = int.parse(p[0]), mon = int.parse(p[1]);
    final selected = _selectedDay ?? 1;
    final selectedDate = DateTime(year, mon, selected);
    final selectedKey = DeenStore.dayKey(selectedDate);
    final review = person.reviews[widget.month]?[selectedKey];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        _GroupAverageCard(people: people, month: widget.month),
        const SizedBox(height: 12),
        for (final personItem in people)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: _card(c, highlight: personItem.id == person.id),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: c.highPriority.withValues(alpha: 0.16),
                child: Text(
                  personItem.name.isEmpty ? '?' : personItem.name[0],
                  style: TextStyle(
                    color: c.highPriority,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              title: Text(
                personItem.name,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              subtitle: Text(
                personItem.months[widget.month] == null
                    ? '${_monthLabel(widget.month)} মাসের রিপোর্ট নেই'
                    : '${personItem.months[widget.month]!.filledDates.length} দিন · '
                          'গড় ${(personItem.months[widget.month]!.averageScore * 100).round()}%',
                style: TextStyle(color: c.textSecondary, fontSize: 12),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (personItem.hasUnseen)
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: c.highPriority,
                        shape: BoxShape.circle,
                      ),
                    ),
                  PopupMenuButton<String>(
                    onSelected: (v) => _personAction(context, personItem, v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'delete_month',
                        child: Text('এই মাসের রিপোর্ট মুছুন'),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('ব্যক্তিকে মুছুন'),
                      ),
                    ],
                  ),
                ],
              ),
              onTap: () => setState(() {
                _personId = personItem.id;
                _selectedDay = null;
              }),
            ),
          ),
        const SizedBox(height: 8),
        if (data == null)
          _EmptyNote(
            icon: Icons.calendar_month_outlined,
            text:
                '${person.name}-এর ${_monthLabel(widget.month)} মাসের রিপোর্ট import হয়নি।',
          )
        else ...[
          _MonthSummary(data: data),
          const SizedBox(height: 12),
          _MonthGrid(
            data: data,
            selectedDay: selected,
            onSelect: (d) => setState(() => _selectedDay = d),
            reviewOf: (key) =>
                person.reviews[widget.month]?.containsKey(key) ?? false,
          ),
          const SizedBox(height: 12),
          _DayDetailCard(
            date: selectedDate,
            values: data.days[selectedKey],
            review: review,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: data.days.containsKey(selectedKey)
                ? () => _openReview(context, person, selectedDate)
                : null,
            icon: const Icon(Icons.draw_outlined),
            label: Text(
              review == null ? 'সই ও মন্তব্য দিন' : 'সই ও মন্তব্য বদলান',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: (person.reviews[widget.month]?.isEmpty ?? true)
                ? null
                : () => _shareReview(context, person),
            icon: const Icon(Icons.send_outlined),
            label: const Text('সই ও মন্তব্যের ফাইল পাঠান'),
          ),
        ],
      ],
    );
  }

  Future<void> _personAction(
    BuildContext context,
    ShibirPerson person,
    String action,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('নিশ্চিত তো?'),
        content: Text(
          action == 'delete'
              ? '${person.name}-এর সব রিপোর্ট মুছে যাবে।'
              : '${person.name}-এর ${_monthLabel(widget.month)} মাসের রিপোর্ট মুছে যাবে।',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('না'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('মুছুন'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (action == 'delete') {
      await ShibirStore.deletePerson(person.id);
    } else {
      await ShibirStore.deletePersonMonth(person.id, widget.month);
    }
    if (mounted) setState(() {});
  }

  Future<void> _openReview(
    BuildContext context,
    ShibirPerson person,
    DateTime date,
  ) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReviewEditor(person: person, date: date),
    );
    if (saved == true && mounted) setState(() {});
  }

  Future<void> _shareReview(BuildContext context, ShibirPerson person) async {
    try {
      final file = await _writeTemp(
        'shibir-review-${widget.month}.lifeos.json',
        ShibirStore.reviewFileJson(person, widget.month),
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          text: '${person.name}-এর রিপোর্টে সই ও মন্তব্য',
        ),
      );
    } catch (_) {
      if (context.mounted) _toast(context, 'ফাইল পাঠানো যায়নি।');
    }
  }
}

class _GroupAverageCard extends StatelessWidget {
  final List<ShibirPerson> people;
  final String month;
  const _GroupAverageCard({required this.people, required this.month});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final months = [
      for (final p in people)
        if (p.months[month] != null) p.months[month]!,
    ];
    if (months.isEmpty) return const SizedBox.shrink();
    double avg(double Function(ShibirMonthData) f) =>
        months.map(f).fold(0.0, (a, b) => a + b) / months.length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _card(c),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'সবার গড় — ${_monthLabel(month)} (${months.length} জন)',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'গড় অগ্রগতি ${(avg((m) => m.averageScore) * 100).round()}% · '
            'আয়াত ${shibirNum(avg((m) => m.totals['quran_ayah'] ?? 0))} · '
            'হাদিস ${shibirNum(avg((m) => m.totals['hadith_count'] ?? 0))} · '
            'জামায়াত ${shibirNum(avg((m) => m.totals['prayer_jamaat'] ?? 0))}',
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

// ─── সই ও মন্তব্য ────────────────────────────────────────────────────────
class _ReviewEditor extends StatefulWidget {
  final ShibirPerson person;
  final DateTime date;
  const _ReviewEditor({required this.person, required this.date});

  @override
  State<_ReviewEditor> createState() => _ReviewEditorState();
}

class _ReviewEditorState extends State<_ReviewEditor> {
  final List<List<double>> _strokes = [];
  final Set<String> _feedback = {};
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    final existing = widget
        .person
        .reviews[shibirMonthKey(widget.date)]?[DeenStore.dayKey(widget.date)];
    if (existing != null) {
      _strokes.addAll(existing.signature);
      _feedback.addAll(existing.feedback);
      _note.text = existing.note;
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final month = shibirMonthKey(widget.date);
    final key = DeenStore.dayKey(widget.date);
    final reviews = <String, Map<String, ShibirReview>>{
      for (final e in widget.person.reviews.entries) e.key: {...e.value},
    };
    reviews.putIfAbsent(month, () => {})[key] = ShibirReview(
      reviewer: ShibirStore.myName,
      feedback: _feedback.toList(),
      note: _note.text.trim(),
      signature: _strokes,
      reviewedAt: DateTime.now().toUtc().toIso8601String(),
    );
    await ShibirStore.savePerson(
      ShibirPerson(
        id: widget.person.id,
        name: widget.person.name,
        months: widget.person.months,
        reviews: reviews,
        importedAt: widget.person.importedAt,
      ),
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${widget.person.name} — ${_dateLabel(widget.date)}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'মন্তব্য বেছে নিন',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final chip in ShibirForm.feedbackChips)
                    FilterChip(
                      label: Text(chip),
                      selected: _feedback.contains(chip),
                      onSelected: (v) => setState(
                        () => v ? _feedback.add(chip) : _feedback.remove(chip),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                decoration: const InputDecoration(
                  labelText: 'আরও কিছু লিখতে চাইলে (ঐচ্ছিক)',
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'আঙুলে সই করুন',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(_strokes.clear),
                    icon: const Icon(Icons.clear_rounded, size: 18),
                    label: const Text('মুছুন'),
                  ),
                ],
              ),
              _SignaturePad(
                strokes: _strokes,
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.verified_outlined),
                  label: const Text('দেখা হয়েছে — save করুন'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SignaturePad extends StatelessWidget {
  final List<List<double>> strokes;
  final VoidCallback onChanged;
  const _SignaturePad({required this.strokes, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, 130);
        List<double> point(Offset o) => [
          (o.dx / size.width).clamp(0, 1),
          (o.dy / size.height).clamp(0, 1),
        ];
        return GestureDetector(
          onPanStart: (d) {
            strokes.add(point(d.localPosition));
            onChanged();
          },
          onPanUpdate: (d) {
            if (strokes.isEmpty) return;
            final p = point(d.localPosition);
            final line = strokes.last;
            // খুব কাছের বিন্দু বাদ — ফাইল ছোট থাকে।
            if (line.length >= 2) {
              final dx = p[0] - line[line.length - 2];
              final dy = p[1] - line[line.length - 1];
              if (dx * dx + dy * dy < 0.00008) return;
            }
            line.addAll(p);
            onChanged();
          },
          child: Container(
            height: size.height,
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(10),
            ),
            child: CustomPaint(painter: _SignaturePainter(strokes)),
          ),
        );
      },
    );
  }
}

// ─── PDF ────────────────────────────────────────────────────────────────
class _PdfDialog extends StatefulWidget {
  final String month;
  const _PdfDialog({required this.month});

  @override
  State<_PdfDialog> createState() => _PdfDialogState();
}

class _PdfDialogState extends State<_PdfDialog> {
  final _boundaryKey = GlobalKey();
  bool _busy = false;

  Future<void> _sharePdf() async {
    setState(() => _busy = true);
    try {
      final boundary =
          _boundaryKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.2);
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final pdf = _pdfFromRgba(
        byteData!.buffer.asUint8List(),
        image.width,
        image.height,
      );
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}${Platform.pathSeparator}shibir-report-${widget.month}.pdf',
      );
      await file.writeAsBytes(pdf, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/pdf')],
          text:
              '${ShibirStore.myName}-এর ${_monthLabel(widget.month)} মাসের রিপোর্ট',
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        _toast(context, 'PDF বানানো যায়নি।');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ShibirStore.monthData(widget.month);
    return AlertDialog(
      title: const Text('মাসের PDF'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: RepaintBoundary(
            key: _boundaryKey,
            child: _PdfSheet(data: data),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('বন্ধ'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _sharePdf,
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: Text(_busy ? 'বানাচ্ছে…' : 'PDF শেয়ার'),
        ),
      ],
    );
  }
}

/// ছাপা ছকের মতো সাদা পাতা — ছবি হয়ে PDF-এ যায়, তাই বাংলা ঠিক থাকে।
class _PdfSheet extends StatelessWidget {
  final ShibirMonthData data;
  const _PdfSheet({required this.data});

  @override
  Widget build(BuildContext context) {
    final totals = data.totals;
    const headStyle = TextStyle(
      fontSize: 9,
      fontWeight: FontWeight.w800,
      color: Colors.black,
    );
    const cellStyle = TextStyle(fontSize: 9, color: Colors.black);
    TableRow row(List<String> cells, {bool head = false, bool total = false}) {
      return TableRow(
        decoration: BoxDecoration(
          color: head
              ? const Color(0xFFE8E8E8)
              : total
              ? const Color(0xFFFFE3DE)
              : Colors.white,
        ),
        children: [
          for (final cell in cells)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
              child: Text(
                cell,
                textAlign: TextAlign.center,
                style: head || total ? headStyle : cellStyle,
              ),
            ),
        ],
      );
    }

    List<String> dayCells(ShibirValues v) => [
      for (final f in ShibirForm.fields)
        f.isTick ? ((v[f.id] ?? 0) > 0 ? '✓' : '—') : shibirNum(v[f.id] ?? 0),
    ];

    final p = data.month.split('-');
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'ব্যক্তিগত রিপোর্ট',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Colors.black,
            ),
          ),
          Text(
            'নাম: ${ShibirStore.myName} · মাস: ${_monthLabel(data.month)} · '
            'ভরা দিন: ${data.filledDates.length}/${data.daysInMonth} · '
            'গড় অগ্রগতি: ${(data.averageScore * 100).round()}%',
            style: const TextStyle(fontSize: 11, color: Colors.black87),
          ),
          const SizedBox(height: 10),
          Table(
            border: TableBorder.all(color: Colors.black38, width: 0.5),
            columnWidths: const {0: FixedColumnWidth(34)},
            children: [
              row([
                'তারিখ',
                for (final s in ShibirForm.sections)
                  for (final f in s.fields) f.label,
              ], head: true),
              for (var d = 1; d <= data.daysInMonth; d++)
                row([
                  '$d',
                  ...dayCells(
                    data.days[DeenStore.dayKey(
                          DateTime(int.parse(p[0]), int.parse(p[1]), d),
                        )] ??
                        const {},
                  ),
                ]),
              row(['মোট', ...dayCells(totals)], total: true),
              if (data.plan.isNotEmpty)
                row(['পরিকল্পনা', ...dayCells(data.plan)], total: true),
            ],
          ),
        ],
      ),
    );
  }
}

/// RGBA ছবি এক পাতার PDF-এ বসানো (বাইরের package ছাড়া)।
Uint8List _pdfFromRgba(Uint8List rgba, int width, int height) {
  final rgb = Uint8List(width * height * 3);
  for (var i = 0, j = 0; i < rgba.length; i += 4, j += 3) {
    rgb[j] = rgba[i];
    rgb[j + 1] = rgba[i + 1];
    rgb[j + 2] = rgba[i + 2];
  }
  final compressed = ZLibCodec().encode(rgb);
  final pageW = 842.0; // A4 landscape (pt)
  final pageH = (pageW * height / width).clamp(200, 1191).toDouble();
  final objects = <List<int>>[];
  void addObject(String text, [List<int>? stream]) {
    final bytes = BytesBuilder()..add(utf8.encode(text));
    if (stream != null) {
      bytes
        ..add(utf8.encode('\nstream\n'))
        ..add(stream)
        ..add(utf8.encode('\nendstream'));
    }
    bytes.add(utf8.encode('\nendobj\n'));
    objects.add(bytes.toBytes());
  }

  addObject('<< /Type /Catalog /Pages 2 0 R >>');
  addObject('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  addObject(
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $pageW $pageH] '
    '/Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>',
  );
  addObject(
    '<< /Type /XObject /Subtype /Image /Width $width /Height $height '
    '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode '
    '/Length ${compressed.length} >>',
    compressed,
  );
  final content = 'q $pageW 0 0 $pageH 0 0 cm /Im0 Do Q';
  addObject('<< /Length ${content.length} >>', utf8.encode(content));

  final out = BytesBuilder()..add(utf8.encode('%PDF-1.4\n'));
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(out.length);
    out
      ..add(utf8.encode('${i + 1} 0 obj\n'))
      ..add(objects[i]);
  }
  final xref = out.length;
  out.add(utf8.encode('xref\n0 ${objects.length + 1}\n'));
  out.add(utf8.encode('0000000000 65535 f \n'));
  for (final offset in offsets) {
    out.add(utf8.encode('${offset.toString().padLeft(10, '0')} 00000 n \n'));
  }
  out.add(
    utf8.encode(
      'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
      'startxref\n$xref\n%%EOF',
    ),
  );
  return out.toBytes();
}

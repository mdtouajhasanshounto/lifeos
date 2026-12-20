import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/text_normalizer.dart';
import 'package:lifeos/services/zakat.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/moon_background.dart';

/// 💰 যাকাত হিসাব — সম্পদ বসালে নিসাব ও ২.৫% যাকাত হিসাব হয়,
/// দেওয়ার তালিকা আর হিজরি বছর ঘুরলে মনে করানোসহ।
class ZakatScreen extends StatefulWidget {
  /// Test/preview-তে নির্দিষ্ট হিসাব দেখানোর জন্য (save হয় না)।
  final ZakatInput? debugInput;
  final List<ZakatPayment>? debugPayments;

  const ZakatScreen({super.key, this.debugInput, this.debugPayments});

  @override
  State<ZakatScreen> createState() => _ZakatScreenState();
}

class _ZakatScreenState extends State<ZakatScreen> {
  late ZakatInput _input;
  late List<ZakatPayment> _payments;
  final Map<String, TextEditingController> _ctrls = {};

  bool get _debug => widget.debugInput != null;

  @override
  void initState() {
    super.initState();
    _input = widget.debugInput ?? Zakat.loadInput();
    _payments = widget.debugPayments ?? Zakat.loadPayments();
    _makeCtrl('cash', _input.cash);
    _makeCtrl('bank', _input.bank);
    _makeCtrl('mobile', _input.mobileBanking);
    _makeCtrl('gold', _input.goldAmount);
    _makeCtrl('goldPrice', _input.goldPricePerVori);
    _makeCtrl('silver', _input.silverAmount);
    _makeCtrl('silverPrice', _input.silverPricePerVori);
    _makeCtrl('business', _input.business);
    _makeCtrl('other', _input.otherAssets);
    _makeCtrl('debt', _input.debt);
  }

  void _makeCtrl(String key, double value) {
    _ctrls[key] = TextEditingController(
      text: value == 0 ? '' : _trimNum(value),
    );
  }

  static String _trimNum(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toString();

  /// বাংলা/ইংরেজি সংখ্যা, কমা — সব চলবে।
  static double _parse(String s) {
    const bn = '০১২৩৪৫৬৭৮৯';
    final buf = StringBuffer();
    for (final ch in s.split('')) {
      final i = bn.indexOf(ch);
      if (i >= 0) {
        buf.write(i);
      } else if (ch == '.' ||
          (ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57)) {
        buf.write(ch);
      }
    }
    return double.tryParse(buf.toString()) ?? 0;
  }

  void _changed() {
    _input.cash = _parse(_ctrls['cash']!.text);
    _input.bank = _parse(_ctrls['bank']!.text);
    _input.mobileBanking = _parse(_ctrls['mobile']!.text);
    _input.goldAmount = _parse(_ctrls['gold']!.text);
    _input.goldPricePerVori = _parse(_ctrls['goldPrice']!.text);
    _input.silverAmount = _parse(_ctrls['silver']!.text);
    _input.silverPricePerVori = _parse(_ctrls['silverPrice']!.text);
    _input.business = _parse(_ctrls['business']!.text);
    _input.otherAssets = _parse(_ctrls['other']!.text);
    _input.debt = _parse(_ctrls['debt']!.text);
    if (!_debug) Zakat.save(_input, _payments);
    setState(() {});
  }

  @override
  void dispose() {
    for (final ctrl in _ctrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  String _bn(Object v) => TextNormalizer.banglaDigits(v.toString());

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final result = Zakat.calculate(_input);
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
              children: [
                Row(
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
                            '💰 যাকাত হিসাব',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'নিসাব পেরোলেই সম্পদের ২.৫% যাকাত',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _sectionTitle(c, 'টাকা'),
                _moneyField(c, 'নগদ টাকা', 'cash'),
                _moneyField(c, 'ব্যাংক', 'bank'),
                _moneyField(c, 'মোবাইল ব্যাংকিং', 'mobile'),
                const SizedBox(height: 14),
                _sectionTitle(c, 'সোনা ও রুপা'),
                _metalCard(
                  c,
                  title: 'সোনা',
                  amountKey: 'gold',
                  priceKey: 'goldPrice',
                  inGram: _input.goldInGram,
                  value: result.goldValue,
                  onUnit: (gram) {
                    _input.goldInGram = gram;
                    _changed();
                  },
                ),
                _metalCard(
                  c,
                  title: 'রুপা',
                  amountKey: 'silver',
                  priceKey: 'silverPrice',
                  inGram: _input.silverInGram,
                  value: result.silverValue,
                  onUnit: (gram) {
                    _input.silverInGram = gram;
                    _changed();
                  },
                ),
                const SizedBox(height: 14),
                _sectionTitle(c, 'অন্য সম্পদ ও ঋণ'),
                _moneyField(c, 'ব্যবসার মাল', 'business'),
                _moneyField(c, 'অন্য সম্পদ', 'other'),
                _moneyField(c, 'ঋণ বাদ', 'debt', minus: true),
                const SizedBox(height: 14),
                _nisabCard(c, result),
                const SizedBox(height: 10),
                _resultCard(c, result),
                const SizedBox(height: 14),
                _dateCard(c),
                const SizedBox(height: 14),
                _paymentsCard(c, result),
                const SizedBox(height: 14),
                GlassCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: c.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'এই হিসাব সাধারণ নিয়মে (নিসাব ও ২.৫%) করা। '
                          'নিজের অবস্থা অনুযায়ী চূড়ান্ত হিসাব আলেমের কাছে '
                          'যাচাই করে নিন। সোনা/রুপার দাম আজকের বাজারদর '
                          'দেখে নিজে বসান।',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.45,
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
        ],
      ),
    );
  }

  Widget _sectionTitle(AppColors c, String title) => Padding(
    padding: const EdgeInsets.only(bottom: 8, left: 2),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
        color: c.textSecondary,
      ),
    ),
  );

  InputDecoration _decoration(AppColors c, String hint) => InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(fontSize: 13, color: c.textSecondary),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    filled: true,
    fillColor: c.surfaceColor.withValues(alpha: c.notebook ? 0.55 : 0.5),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: BorderSide.none,
    ),
  );

  Widget _numberField(
    AppColors c,
    String key, {
    required String hint,
    double? width,
  }) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: _ctrls[key],
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9০-৯.,]')),
        ],
        textAlign: TextAlign.right,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w800,
          color: c.textPrimary,
        ),
        decoration: _decoration(c, hint),
        onChanged: (_) => _changed(),
      ),
    );
  }

  Widget _moneyField(
    AppColors c,
    String label,
    String key, {
    bool minus = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
            ),
            if (minus)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Text(
                  '−',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: c.expense,
                  ),
                ),
              ),
            _numberField(c, key, hint: '০', width: 128),
            const SizedBox(width: 6),
            Text('৳', style: TextStyle(fontSize: 13, color: c.textSecondary)),
          ],
        ),
      ),
    );
  }

  Widget _metalCard(
    AppColors c, {
    required String title,
    required String amountKey,
    required String priceKey,
    required bool inGram,
    required double value,
    required ValueChanged<bool> onUnit,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                _unitChip(c, 'ভরি', !inGram, () => onUnit(false)),
                const SizedBox(width: 6),
                _unitChip(c, 'গ্রাম', inGram, () => onUnit(true)),
              ],
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'পরিমাণ (${inGram ? 'গ্রাম' : 'ভরি'})',
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                      const SizedBox(height: 4),
                      _numberField(c, amountKey, hint: '০'),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'প্রতি ভরির দাম (৳)',
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                      const SizedBox(height: 4),
                      _numberField(c, priceKey, hint: 'আজকের দাম'),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value > 0
                  ? '$title-র মূল্য: ${Zakat.tk(value)}'
                  : 'পরিমাণ ও আজকের দাম বসালে মূল্য হিসাব হবে',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: value > 0 ? c.lowPriority : c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _unitChip(
    AppColors c,
    String label,
    bool selected,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? c.primary : c.surfaceColor.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : c.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _nisabCard(AppColors c, ZakatResult result) {
    final basis = _input.basis;
    return GlassCard(
      padding: const EdgeInsets.all(12),
      accent: c.mediumPriority.withValues(alpha: 0.7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'নিসাবের ভিত্তি',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _basisChip(
                  c,
                  NisabBasis.gold.label,
                  basis == NisabBasis.gold,
                  () {
                    _input.basis = NisabBasis.gold;
                    _changed();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _basisChip(
                  c,
                  NisabBasis.silver.label,
                  basis == NisabBasis.silver,
                  () {
                    _input.basis = NisabBasis.silver;
                    _changed();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (!result.nisabKnown)
            Text(
              'নিসাব জানতে ${basis == NisabBasis.gold ? 'সোনা' : 'রুপা'}র '
              'প্রতি ভরির আজকের দাম বসান।',
              style: TextStyle(fontSize: 12.5, color: c.textSecondary),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'নিসাব (${basis.label}-এর দাম)',
                    style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                  ),
                ),
                Text(
                  Zakat.tk(result.nisab),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                    color: c.mediumPriority,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              result.aboveNisab
                  ? 'আপনার সম্পদ নিসাবের বেশি — যাকাত ফরজ হয়েছে।'
                  : 'আপনার সম্পদ নিসাবের নিচে — এখন যাকাত ফরজ নয়। '
                        'তবু সদকা দিতে পারেন।',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: result.aboveNisab ? c.lowPriority : c.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _basisChip(
    AppColors c,
    String label,
    bool selected,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? c.primary : c.surfaceColor.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : c.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _resultCard(AppColors c, ZakatResult result) {
    final green = c.notebook
        ? const Color(0xFF14532D)
        : c.lowPriority.withValues(alpha: 0.22);
    final fg = c.notebook ? Colors.white : c.textPrimary;
    final fgSoft = c.notebook ? Colors.white70 : c.textSecondary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: green,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'মোট যাকাতযোগ্য সম্পদ (ঋণ বাদে)',
                  style: TextStyle(fontSize: 12.5, color: fgSoft),
                ),
              ),
              Text(
                Zakat.tk(result.netWealth),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: fg,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'আপনার যাকাত (২.৫%)',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
              Text(
                result.nisabKnown ? Zakat.tk(result.zakatDue) : '—',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: fg,
                ),
              ),
            ],
          ),
          if (result.nisabKnown && !result.aboveNisab)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'নিসাবের নিচে থাকায় যাকাত ০ ৳',
                  style: TextStyle(fontSize: 11.5, color: fgSoft),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dateCard(AppColors c) {
    final date = _input.zakatDate;
    String line;
    if (date == null) {
      line =
          'যেদিন আপনার সম্পদ নিসাব পেরিয়েছে, সেই দিনটা বসান। '
          'এক হিজরি বছর ঘুরলে মনে করিয়ে দেওয়া হবে।';
    } else {
      final next = Zakat.nextDueDate(date);
      final days = DateTime(
        next.year,
        next.month,
        next.day,
      ).difference(DateTime.now()).inDays;
      final when = days <= 0
          ? 'আজই যাকাতের বছর পূর্ণ হয়েছে'
          : 'পরের যাকাতের দিন আর ${_bn(days)} দিন পর';
      line =
          'যাকাতের তারিখ: ${Zakat.hijriLabel(date)}\n'
          'পরের দিন: ${Zakat.hijriLabel(next)} — $when। '
          'আগের ৭ দিন ও সেদিন সকালে মনে করানো হবে।';
    }
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.event_repeat_rounded, size: 18, color: c.lowPriority),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'যাকাতের বছর',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              TextButton(
                onPressed: _pickDate,
                child: Text(date == null ? 'তারিখ বসান' : 'বদলান'),
              ),
            ],
          ),
          Text(
            line,
            style: TextStyle(fontSize: 12, height: 1.5, color: c.textSecondary),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _input.zakatDate ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
      helpText: 'যাকাতের তারিখ',
    );
    if (picked == null || !mounted) return;
    _input.zakatDate = picked;
    _changed();
    if (!_debug) {
      await DeenNotifications.scheduleZakatReminder(Zakat.nextDueDate(picked));
    }
  }

  Widget _paymentsCard(AppColors c, ZakatResult result) {
    final paid = Zakat.totalPaid(_payments);
    final left = Zakat.remaining(result.zakatDue, _payments);
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.volunteer_activism_rounded,
                size: 18,
                color: c.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'দেওয়ার হিসাব',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => _addPaymentDialog(c),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('দিয়েছি'),
              ),
            ],
          ),
          if (result.zakatDue > 0) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'দেওয়া হয়েছে ${Zakat.tk(paid)}',
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ),
                Text(
                  left > 0 ? 'বাকি ${Zakat.tk(left)}' : 'সব দেওয়া শেষ ✓',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                    color: left > 0 ? c.mediumPriority : c.lowPriority,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: (paid / result.zakatDue).clamp(0.0, 1.0),
                minHeight: 7,
                backgroundColor: c.surfaceColor.withValues(alpha: 0.6),
                color: c.lowPriority,
              ),
            ),
          ],
          if (_payments.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'কাকে কত যাকাত দিলেন, এখানে লিখে রাখুন।',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            )
          else ...[
            const SizedBox(height: 8),
            for (final p in _payments.reversed) _paymentRow(c, p),
          ],
        ],
      ),
    );
  }

  Widget _paymentRow(AppColors c, ZakatPayment p) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(Icons.check_circle_rounded, size: 16, color: c.lowPriority),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.toWhom.isEmpty ? 'নাম ছাড়া' : p.toWhom,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  '${_bn(p.date.day)}/${_bn(p.date.month)}/${_bn(p.date.year)}'
                  '${p.inMoney ? ' · Money-তে যোগ আছে' : ''}',
                  style: TextStyle(fontSize: 11, color: c.textSecondary),
                ),
              ],
            ),
          ),
          Text(
            Zakat.tk(p.amount),
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
              color: c.textPrimary,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () {
              _payments.removeWhere((e) => e.id == p.id);
              if (!_debug) Zakat.save(_input, _payments);
              setState(() {});
            },
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 17,
              color: c.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addPaymentDialog(AppColors c) async {
    final nameCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    var addToMoney = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('যাকাত দিয়েছি'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'কাকে দিলেন',
                  hintText: 'নাম বা বিবরণ',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9০-৯.,]')),
                ],
                decoration: const InputDecoration(labelText: 'কত টাকা (৳)'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: addToMoney,
                onChanged: (v) => setDialogState(() => addToMoney = v ?? false),
                title: const Text(
                  'Money-তে খরচ হিসেবে যোগ করুন',
                  style: TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('বাতিল'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('যোগ করুন'),
            ),
          ],
        ),
      ),
    );
    final amount = _parse(amountCtrl.text);
    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    amountCtrl.dispose();
    if (ok != true || amount <= 0 || !mounted) return;

    var inMoney = false;
    if (addToMoney && !_debug && Hive.isBoxOpen('expenses')) {
      Hive.box<Expense>('expenses').add(
        Expense(
          id: 'zakat-${DateTime.now().millisecondsSinceEpoch}',
          title: name.isEmpty ? 'যাকাত' : 'যাকাত — $name',
          amount: amount,
          category: 'other',
          date: DateTime.now(),
          note: 'যাকাত হিসাব থেকে',
        ),
      );
      inMoney = true;
    }
    _payments.add(
      ZakatPayment(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        toWhom: name,
        amount: amount,
        date: DateTime.now(),
        inMoney: inMoney,
      ),
    );
    if (!_debug) Zakat.save(_input, _payments);
    setState(() {});
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lifeos/services/bazar.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/multi_box_listenable.dart';

/// 🛒 বাজার — তারিখ/title অনুযায়ী তালিকা folder, পণ্যের সাজানো তালিকা,
/// গাছ-আকারের checkbox বাছাই, বিভাগ অনুযায়ী হিসাব, Money link।
class BazarHomeScreen extends StatefulWidget {
  /// অর্থ tab-এর ভেতরে বসালে true — তখন আলাদা background/back বোতাম নয়।
  final bool embedded;
  const BazarHomeScreen({super.key, this.embedded = false});

  @override
  State<BazarHomeScreen> createState() => _BazarHomeScreenState();
}

class _BazarHomeScreenState extends State<BazarHomeScreen> {
  void _refresh() => setState(() {});

  @override
  void initState() {
    super.initState();
    // নোট থেকে নতুন দাম ঢুকলে সেটাও বাজারের ইতিহাসে আসুক (dedup আছে)।
    BazarStore.migrateLegacy();
  }

  Future<void> _newList() async {
    final title = await _askTitle(context, hint: 'যেমন: সাপ্তাহিক বাজার');
    if (!mounted || title == null) return;
    final list = BazarStore.newList(title: title);
    BazarStore.saveList(list);
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => BazarListScreen(listId: list.id)));
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    // অন্য পর্দা থেকে তালিকা/স্টক বদলালে সঙ্গে সঙ্গে দেখাবে।
    return MultiBoxListenable.boxes(
      names: const ['bazar', 'inventory'],
      builder: (context) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final c = AppTheme.of(context);
    final lists = BazarStore.lists();
    final monthTotal = BazarStore.monthTotal(DateTime.now());
    final body = ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      children: [
        _header(
          c,
          '🛒 বাজার',
          'তারিখ অনুযায়ী তালিকা, দামসহ হিসাব',
          showBack: !widget.embedded,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _bigButton(c, Icons.add_rounded, 'নতুন তালিকা', _newList),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _bigButton(
                c,
                Icons.inventory_2_rounded,
                'পণ্যের তালিকা',
                () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const BazarProductsScreen(),
                    ),
                  );
                  _refresh();
                },
                filled: false,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _card(
          c,
          color: const Color(0xFF2E9E5B),
          child: Row(
            children: [
              const Text('🧺', style: TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'এই মাসের মোট বাজার',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              Text(
                bazarTk(monthTotal),
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _stockSection(c),
        if (lists.isEmpty)
          _card(
            c,
            child: Text(
              'এখনো কোনো বাজার তালিকা নেই। "নতুন তালিকা" চাপ দিয়ে শুরু করুন — পণ্য বেছে নিলেই দামসহ হিসাব তৈরি হবে।',
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
          ),
        for (final list in lists) ...[
          _listCard(c, list),
          const SizedBox(height: 8),
        ],
      ],
    );
    return widget.embedded ? body : AppBackground(child: SafeArea(child: body));
  }

  /// পুরোনো Inventory-র স্টক — বাজারের ভেতরেই: +/−, কম হলে তালিকায় যোগ।
  /// স্টক data না থাকলে কিছুই দেখায় না।
  Widget _stockSection(AppColors c) {
    final stock = BazarStore.stockItems();
    if (stock.isEmpty) return const SizedBox.shrink();
    final lowCount = stock.where((s) => s.low).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: _card(
        c,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('📦', style: TextStyle(fontSize: 17)),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'স্টক',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                if (lowCount > 0)
                  Text(
                    '${bazarBnNum(lowCount.toDouble())}টা কম ⚠️',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: c.expense,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            for (final s in stock) _stockRow(c, s),
          ],
        ),
      ),
    );
  }

  Widget _stockRow(AppColors c, BazarStockItem s) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  '${bazarBnNum(s.stock)} ${s.unit}${s.low ? ' · কম ⚠️' : ''}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: s.low ? FontWeight.w800 : FontWeight.w500,
                    color: s.low ? c.expense : c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (s.low)
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: const Color(0xFF2E9E5B),
              ),
              onPressed: () {
                final list = BazarStore.addStockItemToBazar(
                  name: s.name,
                  unit: s.unit,
                );
                _refresh();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('🛒 "${s.name}" যোগ হয়েছে: ${list.title}'),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
              child: const Text(
                '🛒 তালিকায়',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () {
              BazarStore.setStock(s.key, s.stock - 1);
              _refresh();
            },
            icon: Icon(
              Icons.remove_circle_outline_rounded,
              size: 20,
              color: c.expense,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () {
              BazarStore.setStock(s.key, s.stock + 1);
              _refresh();
            },
            icon: Icon(
              Icons.add_circle_outline_rounded,
              size: 20,
              color: const Color(0xFF2E9E5B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _listCard(AppColors c, BazarList list) {
    final progress = list.items.isEmpty
        ? 0.0
        : list.boughtCount / list.items.length;
    return _card(
      c,
      onTap: () async {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => BazarListScreen(listId: list.id)),
        );
        _refresh();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('📁', style: TextStyle(fontSize: 20)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      list.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                    Text(
                      '${bazarBnDate(list.date)} · ${bazarBnNum(list.items.length.toDouble())}টা পণ্য · কেনা ${bazarBnNum(list.boughtCount.toDouble())}টা'
                      '${list.inMoney ? ' · অর্থে যোগ হয়েছে ✓' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              Text(
                bazarTk(list.total),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: c.textPrimary,
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 19,
                  color: c.textSecondary,
                ),
                onSelected: (v) async {
                  if (v == 'copy') {
                    final copy = BazarStore.copyList(list);
                    _refresh();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Copy হয়েছে: ${copy.title}')),
                    );
                  } else if (v == 'delete') {
                    BazarStore.deleteList(list.id);
                    _refresh();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'copy',
                    child: Text('Copy করে নতুন তালিকা'),
                  ),
                  PopupMenuItem(value: 'delete', child: Text('মুছে ফেলুন')),
                ],
              ),
            ],
          ),
          if (list.items.isNotEmpty) ...[
            const SizedBox(height: 8),
            _progressBar(c, progress),
          ],
        ],
      ),
    );
  }
}

/// একটা তালিকার হিসাব — গাছের মতো বিভাগ অনুযায়ী, কেনা tick নিচে যায়।
class BazarListScreen extends StatefulWidget {
  final String listId;
  const BazarListScreen({super.key, required this.listId});

  @override
  State<BazarListScreen> createState() => _BazarListScreenState();
}

class _BazarListScreenState extends State<BazarListScreen> {
  BazarList? get _list {
    for (final l in BazarStore.lists()) {
      if (l.id == widget.listId) return l;
    }
    return null;
  }

  void _save(BazarList list) {
    BazarStore.saveList(list);
    setState(() {});
  }

  Future<void> _addProducts(BazarList list) async {
    final picked = await Navigator.of(context).push<List<BazarProduct>>(
      MaterialPageRoute(builder: (_) => const BazarPickerScreen()),
    );
    if (picked == null || picked.isEmpty) return;
    for (final p in picked) {
      final existing = list.items
          .where((i) => i.productId == p.id && !i.bought)
          .toList();
      if (existing.isNotEmpty) {
        existing.first.qty += 1;
      } else {
        list.items.add(
          BazarItem(
            productId: p.id,
            name: p.name,
            icon: p.icon,
            category: p.category,
            unit: p.unit,
            price: p.price,
          ),
        );
      }
    }
    _save(list);
  }

  Future<void> _editItem(BazarList list, BazarItem item) async {
    final qtyCtrl = TextEditingController(text: _numText(item.qty));
    final priceCtrl = TextEditingController(text: _numText(item.price));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${item.icon} ${item.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qtyCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: 'পরিমাণ (${item.unit})'),
            ),
            TextField(
              controller: priceCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'এক এককের দাম (৳)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              list.items.remove(item);
              Navigator.pop(ctx, true);
            },
            child: const Text('বাদ দিন'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('বাতিল'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ঠিক আছে'),
          ),
        ],
      ),
    );
    if (ok == true) {
      item.qty = _parse(qtyCtrl.text, item.qty);
      item.price = _parse(priceCtrl.text, item.price);
      _save(list);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final list = _list;
    if (list == null) {
      return AppBackground(
        child: SafeArea(
          child: Center(
            child: Text(
              'তালিকাটা পাওয়া যায়নি',
              style: TextStyle(color: c.textSecondary),
            ),
          ),
        ),
      );
    }
    final unbought = list.items.where((i) => !i.bought).toList();
    final bought = list.items.where((i) => i.bought).toList();
    final progress = list.items.isEmpty
        ? 0.0
        : list.boughtCount / list.items.length;
    return AppBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
          children: [
            _header(
              c,
              '🧺 ${list.title}',
              '${bazarBnDate(list.date)} · কেনা ${bazarBnNum(list.boughtCount.toDouble())}/${bazarBnNum(list.items.length.toDouble())}',
            ),
            const SizedBox(height: 12),
            _card(
              c,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'কেনার অগ্রগতি',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '${bazarBnNum(list.boughtCount.toDouble())} / ${bazarBnNum(list.items.length.toDouble())} শেষ',
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _progressBar(c, progress),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (list.items.isEmpty)
              _card(
                c,
                child: Text(
                  'তালিকা খালি। নিচের "পণ্য যোগ করুন" থেকে গাছ-তালিকা বেছে পণ্য যোগ করুন।',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
              ),
            // গাছের মতো বিভাগ অনুযায়ী (বাকি item)।
            for (final entry in _grouped(unbought).entries) ...[
              _categorySection(
                c,
                list,
                entry.key,
                entry.value,
                subtotal: _subtotal(list, entry.key),
              ),
              const SizedBox(height: 8),
            ],
            if (bought.isNotEmpty) ...[
              _card(
                c,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '✓ কেনা হয়েছে (${bazarBnNum(bought.length.toDouble())})',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (final item in bought)
                      _itemRow(c, list, item, done: true),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            _card(
              c,
              color: const Color(0xFF2E9E5B),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'সর্বমোট',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        bazarTk(list.total),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: c.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'কেনা ${bazarTk(list.boughtTotal)} · বাকি ${bazarTk(list.total - list.boughtTotal)}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _bigButton(
              c,
              Icons.add_shopping_cart_rounded,
              'পণ্য যোগ করুন',
              () => _addProducts(list),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _bigButton(
                    c,
                    list.inMoney
                        ? Icons.check_circle_rounded
                        : Icons.account_balance_wallet_rounded,
                    list.inMoney ? 'অর্থে যোগ হয়েছে ✓' : 'খরচে যোগ করুন',
                    list.inMoney
                        ? null
                        : () {
                            final id = BazarStore.addToMoney(list);
                            setState(() {});
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  id != null
                                      ? 'অর্থ পেজে বাজার খরচ যোগ হয়েছে: ${bazarTk(list.total)}'
                                      : 'আগেই অর্থে যোগ করা আছে',
                                ),
                              ),
                            );
                          },
                    filled: false,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _bigButton(
                    c,
                    Icons.copy_rounded,
                    'তালিকা copy',
                    () async {
                      await Clipboard.setData(
                        ClipboardData(text: _shareText(list)),
                      );
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('তালিকা copy হয়েছে')),
                      );
                    },
                    filled: false,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Map<String, List<BazarItem>> _grouped(List<BazarItem> items) {
    final out = <String, List<BazarItem>>{};
    for (final cat in kBazarCategories) {
      final list = items.where((i) => i.category == cat.name).toList();
      if (list.isNotEmpty) out[cat.name] = list;
    }
    for (final i in items) {
      if (!kBazarCategories.any((cat) => cat.name == i.category)) {
        out.putIfAbsent(i.category, () => []).add(i);
      }
    }
    return out;
  }

  double _subtotal(BazarList list, String category) => list.items
      .where((i) => i.category == category)
      .fold(0, (s, i) => s + i.total);

  Widget _categorySection(
    AppColors c,
    BazarList list,
    String category,
    List<BazarItem> items, {
    required double subtotal,
  }) {
    final cat = bazarCategoryOf(category);
    return _card(
      c,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(cat.icon, style: const TextStyle(fontSize: 17)),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  category,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: cat.color,
                  ),
                ),
              ),
              Text(
                bazarTk(subtotal),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final item in items) _itemRow(c, list, item, done: false),
        ],
      ),
    );
  }

  Widget _itemRow(
    AppColors c,
    BazarList list,
    BazarItem item, {
    required bool done,
  }) {
    return InkWell(
      onTap: () => _editItem(list, item),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            GestureDetector(
              onTap: () {
                item.bought = !item.bought;
                _save(list);
              },
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: done ? const Color(0xFF2E9E5B) : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: done
                        ? const Color(0xFF2E9E5B)
                        : c.textSecondary.withValues(alpha: 0.6),
                    width: 1.6,
                  ),
                ),
                child: done
                    ? const Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: Colors.white,
                      )
                    : null,
              ),
            ),
            const SizedBox(width: 8),
            Text(item.icon, style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: done ? c.textSecondary : c.textPrimary,
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  Text(
                    '${bazarBnNum(item.qty)} ${item.unit} × ${bazarTk(item.price)}',
                    style: TextStyle(fontSize: 11, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            Text(
              bazarTk(item.total),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: done ? c.textSecondary : c.textPrimary,
                decoration: done ? TextDecoration.lineThrough : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _shareText(BazarList list) {
    final b = StringBuffer('🧺 ${list.title} (${bazarBnDate(list.date)})\n');
    for (final entry in list.byCategory.entries) {
      b.writeln('\n${bazarCategoryOf(entry.key).icon} ${entry.key}');
      for (final i in entry.value) {
        b.writeln(
          '${i.bought ? '☑' : '☐'} ${i.icon} ${i.name} ${bazarBnNum(i.qty)} ${i.unit} × ${bazarTk(i.price)} = ${bazarTk(i.total)}',
        );
      }
    }
    b.writeln('\nসর্বমোট: ${bazarTk(list.total)}');
    return b.toString();
  }
}

/// গাছ-আকারের checkbox বাছাই — বিভাগ folder খুলে পণ্য tick।
class BazarPickerScreen extends StatefulWidget {
  const BazarPickerScreen({super.key});

  @override
  State<BazarPickerScreen> createState() => _BazarPickerScreenState();
}

class _BazarPickerScreenState extends State<BazarPickerScreen> {
  final Set<String> _selected = {};
  final Set<String> _open = {'সবজি', 'ফল'};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final products = BazarStore.products()
        .where((p) => _query.isEmpty || p.name.contains(_query))
        .toList();
    final selectedProducts = BazarStore.products()
        .where((p) => _selected.contains(p.id))
        .toList();
    final estimate = selectedProducts.fold(0.0, (s, p) => s + p.price);
    return AppBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: _header(c, '🌳 পণ্য বাছুন', 'বিভাগ খুলে tick দিন'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: _searchField(c, (v) => setState(() => _query = v.trim())),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                children: [
                  for (final cat in kBazarCategories)
                    if (products.any((p) => p.category == cat.name)) ...[
                      _treeCategory(
                        c,
                        cat,
                        products.where((p) => p.category == cat.name).toList(),
                      ),
                      const SizedBox(height: 8),
                    ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: _card(
                c,
                color: const Color(0xFF2E9E5B),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${bazarBnNum(_selected.length.toDouble())}টা বাছাই করা · আনুমানিক ${bazarTk(estimate)}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2E9E5B),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _selected.isEmpty
                          ? null
                          : () => Navigator.of(context).pop(selectedProducts),
                      child: const Text('তালিকায় যোগ করুন'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _treeCategory(
    AppColors c,
    BazarCategory cat,
    List<BazarProduct> items,
  ) {
    final open = _open.contains(cat.name) || _query.isNotEmpty;
    final chosen = items.where((p) => _selected.contains(p.id)).length;
    return _card(
      c,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() {
              open ? _open.remove(cat.name) : _open.add(cat.name);
            }),
            borderRadius: BorderRadius.circular(8),
            child: Row(
              children: [
                Icon(
                  open
                      ? Icons.remove_circle_outline_rounded
                      : Icons.add_circle_outline_rounded,
                  size: 19,
                  color: cat.color,
                ),
                const SizedBox(width: 7),
                Text(cat.icon, style: const TextStyle(fontSize: 18)),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    cat.name,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: cat.color,
                    ),
                  ),
                ),
                Text(
                  chosen > 0
                      ? '${bazarBnNum(chosen.toDouble())}/${bazarBnNum(items.length.toDouble())}'
                      : '${bazarBnNum(items.length.toDouble())}টা',
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
          if (open)
            for (final p in items)
              Padding(
                padding: const EdgeInsets.only(left: 13),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // গাছের দাগ টানা রেখা।
                    Container(
                      width: 14,
                      height: 38,
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            color: cat.color.withValues(alpha: 0.45),
                            width: 1.4,
                          ),
                          bottom: BorderSide(
                            color: cat.color.withValues(alpha: 0.45),
                            width: 1.4,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(() {
                          _selected.contains(p.id)
                              ? _selected.remove(p.id)
                              : _selected.add(p.id);
                        }),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              _checkBox(c, _selected.contains(p.id), cat.color),
                              const SizedBox(width: 8),
                              Text(
                                p.icon,
                                style: const TextStyle(fontSize: 18),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                '১ ${p.unit} ${bazarTk(p.price)}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// পণ্যের সাজানো তালিকা — দাম বদল, নতুন পণ্য, icon বাছাই, দামের ইতিহাস।
class BazarProductsScreen extends StatefulWidget {
  const BazarProductsScreen({super.key});

  @override
  State<BazarProductsScreen> createState() => _BazarProductsScreenState();
}

class _BazarProductsScreenState extends State<BazarProductsScreen> {
  String _query = '';
  String? _catFilter;

  Future<void> _editProduct([BazarProduct? existing]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ProductDialog(existing: existing),
    );
    if (saved == true) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final products = BazarStore.products()
        .where(
          (p) =>
              (_catFilter == null || p.category == _catFilter) &&
              (_query.isEmpty || p.name.contains(_query)),
        )
        .toList();
    return AppBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: _header(
                c,
                '📦 পণ্যের তালিকা',
                'নাম, দাম, একক, icon — আগে থেকে সাজানো',
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: _searchField(c, (v) => setState(() => _query = v.trim())),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Row(
                children: [
                  _filterChip(
                    c,
                    'সব',
                    _catFilter == null,
                    () => setState(() => _catFilter = null),
                  ),
                  for (final cat in kBazarCategories)
                    _filterChip(
                      c,
                      '${cat.icon} ${cat.name}',
                      _catFilter == cat.name,
                      () => setState(() => _catFilter = cat.name),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                children: [
                  for (final cat in kBazarCategories)
                    if (products.any((p) => p.category == cat.name)) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6, top: 4),
                        child: Text(
                          '${cat.icon} ${cat.name}',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            color: cat.color,
                          ),
                        ),
                      ),
                      for (final p in products.where(
                        (p) => p.category == cat.name,
                      )) ...[
                        _card(
                          c,
                          onTap: () => _editProduct(p),
                          child: Row(
                            children: [
                              Text(
                                p.icon,
                                style: const TextStyle(fontSize: 21),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      _priceNote(p),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: c.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '১ ${p.unit} ${bazarTk(p.price)}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  color: c.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.edit_rounded,
                                size: 16,
                                color: c.textSecondary,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 7),
                      ],
                    ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: _bigButton(
                c,
                Icons.add_rounded,
                'নতুন পণ্য যোগ করুন',
                () => _editProduct(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _priceNote(BazarProduct p) {
    final history = BazarStore.priceHistory(p.id);
    if (history.length < 2) return 'দাম বদলাতে চাপ দিন';
    final prev = history[history.length - 2].price;
    final arrow = p.price > prev ? '▲' : (p.price < prev ? '▼' : '—');
    return 'আগের দাম ${bazarTk(prev)} $arrow';
  }
}

class _ProductDialog extends StatefulWidget {
  final BazarProduct? existing;
  const _ProductDialog({this.existing});

  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  late final TextEditingController _name;
  late final TextEditingController _price;
  late String _unit;
  late String _icon;
  late String _category;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _price = TextEditingController(text: e == null ? '' : _numText(e.price));
    _unit = e?.unit ?? 'কেজি';
    _icon = e?.icon ?? '🛒';
    _category = e?.category ?? 'সবজি';
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final price = _parse(_price.text, 0);
    final e = widget.existing;
    if (e == null) {
      BazarStore.addProduct(
        name: name,
        price: price,
        unit: _unit,
        icon: _icon,
        category: _category,
      );
    } else {
      e
        ..name = name
        ..price = price
        ..unit = _unit
        ..icon = _icon
        ..category = _category;
      BazarStore.saveProduct(e);
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.existing;
    final history = e == null ? const [] : BazarStore.priceHistory(e.id);
    return AlertDialog(
      title: Text(e == null ? 'নতুন পণ্য' : 'পণ্য বদলান'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'পণ্যের নাম'),
            ),
            TextField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'এক এককের দাম (৳)'),
            ),
            const SizedBox(height: 10),
            const Text('একক', style: TextStyle(fontSize: 12)),
            Wrap(
              spacing: 6,
              children: [
                for (final u in kBazarUnits)
                  ChoiceChip(
                    label: Text(u),
                    selected: _unit == u,
                    onSelected: (_) => setState(() => _unit = u),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            const Text('বিভাগ', style: TextStyle(fontSize: 12)),
            Wrap(
              spacing: 6,
              children: [
                for (final cat in kBazarCategories)
                  ChoiceChip(
                    label: Text('${cat.icon} ${cat.name}'),
                    selected: _category == cat.name,
                    onSelected: (_) => setState(() => _category = cat.name),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            const Text('Icon', style: TextStyle(fontSize: 12)),
            Wrap(
              spacing: 4,
              children: [
                for (final icon in kBazarIcons)
                  InkWell(
                    onTap: () => setState(() => _icon = icon),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: _icon == icon
                            ? const Color(0xFF2E9E5B).withValues(alpha: 0.2)
                            : null,
                        borderRadius: BorderRadius.circular(8),
                        border: _icon == icon
                            ? Border.all(color: const Color(0xFF2E9E5B))
                            : null,
                      ),
                      child: Text(icon, style: const TextStyle(fontSize: 19)),
                    ),
                  ),
              ],
            ),
            if (history.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'দামের ইতিহাস',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
              ),
              for (final h in history.reversed.take(6))
                Text(
                  '${bazarBnDate(h.at)} — ${bazarTk(h.price)}',
                  style: const TextStyle(fontSize: 12),
                ),
            ],
          ],
        ),
      ),
      actions: [
        if (e != null)
          TextButton(
            onPressed: () {
              BazarStore.deleteProduct(e);
              Navigator.pop(context, true);
            },
            child: const Text('বাদ দিন'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('বাতিল'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

// ---------- সাধারণ অংশ ----------
Widget _header(
  AppColors c,
  String title,
  String subtitle, {
  bool showBack = true,
}) {
  return Builder(
    builder: (context) => Row(
      children: [
        if (showBack)
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
          )
        else
          const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  color: c.textPrimary,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: c.textSecondary),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _card(
  AppColors c, {
  required Widget child,
  Color? color,
  VoidCallback? onTap,
}) {
  final card = Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: c.notebook
          ? c.cardColor
          : (color?.withValues(alpha: 0.14) ??
                Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.07)),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: c.notebook
            ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35)
            : (color?.withValues(alpha: 0.45) ??
                  Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.13)),
        width: c.notebook ? 1.2 : 1,
      ),
    ),
    child: child,
  );
  if (onTap == null) return card;
  return Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: card,
    ),
  );
}

Widget _bigButton(
  AppColors c,
  IconData icon,
  String label,
  VoidCallback? onTap, {
  bool filled = true,
}) {
  return Material(
    color: filled
        ? const Color(0xFF2E9E5B)
        : Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.08),
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: filled
              ? null
              : Border.all(
                  color: Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.14),
                ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: filled ? Colors.white : c.textPrimary),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: filled ? Colors.white : c.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _progressBar(AppColors c, double value) {
  return LayoutBuilder(
    builder: (context, constraints) => Container(
      height: 7,
      decoration: BoxDecoration(
        color: c.textSecondary.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: constraints.maxWidth * value.clamp(0, 1),
          decoration: BoxDecoration(
            color: const Color(0xFF2E9E5B),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
    ),
  );
}

Widget _checkBox(AppColors c, bool checked, Color color) {
  return Container(
    width: 23,
    height: 23,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: checked ? color : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(
        color: checked ? color : c.textSecondary.withValues(alpha: 0.6),
        width: 1.6,
      ),
    ),
    child: checked
        ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
        : null,
  );
}

Widget _searchField(AppColors c, ValueChanged<String> onChanged) {
  return Container(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.07),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.13),
      ),
    ),
    child: TextField(
      onChanged: onChanged,
      style: TextStyle(color: c.textPrimary, fontSize: 14),
      decoration: InputDecoration(
        hintText: 'পণ্য খুঁজুন…',
        hintStyle: TextStyle(color: c.textSecondary, fontSize: 13),
        prefixIcon: Icon(
          Icons.search_rounded,
          size: 19,
          color: c.textSecondary,
        ),
        border: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
    ),
  );
}

Widget _filterChip(
  AppColors c,
  String label,
  bool selected,
  VoidCallback onTap,
) {
  return Padding(
    padding: const EdgeInsets.only(right: 7),
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF2E9E5B).withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.07),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected
                ? const Color(0xFF2E9E5B)
                : Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.13),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: c.textPrimary,
          ),
        ),
      ),
    ),
  );
}

Future<String?> _askTitle(BuildContext context, {required String hint}) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('নতুন বাজার তালিকা'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: 'Title (খালি রাখলে আজকের তারিখ)',
          hintText: hint,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('বাতিল'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text),
          child: const Text('বানান'),
        ),
      ],
    ),
  );
}

String _numText(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

double _parse(String s, double fallback) {
  final en = s
      .replaceAllMapped(
        RegExp(r'[০-৯]'),
        (m) => '${'০১২৩৪৫৬৭৮৯'.indexOf(m.group(0)!)}',
      )
      .trim();
  return double.tryParse(en) ?? fallback;
}

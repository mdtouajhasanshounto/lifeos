import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/services/market_parser.dart' show marketEmoji;
import 'package:lifeos/services/text_normalizer.dart';

/// 🛒 বাজার — পণ্যের সাজানো তালিকা, তারিখ/title অনুযায়ী বাজার তালিকা,
/// গাছের মতো বিভাগ অনুযায়ী হিসাব, Money-তে খরচ link।
/// Data Hive 'bazar' box-এ: products (নিজের/বদলানো), lists, priceHistory।
class BazarCategory {
  final String name;
  final String icon;
  final Color color;
  const BazarCategory(this.name, this.icon, this.color);
}

const List<BazarCategory> kBazarCategories = [
  BazarCategory('সবজি', '🥬', Color(0xFF2E9E5B)),
  BazarCategory('ফল', '🍎', Color(0xFFF08A24)),
  BazarCategory('মাছ-মাংস', '🐟', Color(0xFF2B7CD3)),
  BazarCategory('মুদি', '🍚', Color(0xFFA9743F)),
  BazarCategory('ইলেকট্রিক', '💡', Color(0xFF8E5BD6)),
  BazarCategory('অন্যান্য', '🛒', Color(0xFF607D8B)),
];

BazarCategory bazarCategoryOf(String name) {
  for (final c in kBazarCategories) {
    if (c.name == name) return c;
  }
  return kBazarCategories.last;
}

const List<String> kBazarUnits = [
  'কেজি',
  'হালি',
  'পিস',
  'লিটার',
  'প্যাকেট',
  'ডজন',
];

/// নতুন পণ্যে বেছে নেওয়ার icon।
const List<String> kBazarIcons = [
  '🥔',
  '🍆',
  '🍅',
  '🥒',
  '🧅',
  '🧄',
  '🌶️',
  '🥕',
  '🥬',
  '🎃',
  '🍌',
  '🍎',
  '🍊',
  '🍋',
  '🥭',
  '🍍',
  '🍉',
  '🍇',
  '🍐',
  '🥥',
  '🐟',
  '🍗',
  '🥩',
  '🥚',
  '🥛',
  '🧀',
  '🍚',
  '🫘',
  '🧂',
  '🍬',
  '🫙',
  '🍞',
  '💡',
  '🔌',
  '🔋',
  '🧼',
  '🧴',
  '🪥',
  '🧻',
  '🛒',
];

class BazarProduct {
  final String id;
  String name;
  double price; // এক এককের দাম
  String unit;
  String icon;
  String category;
  final bool custom;

  BazarProduct({
    required this.id,
    required this.name,
    required this.price,
    required this.unit,
    required this.icon,
    required this.category,
    this.custom = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'price': price,
    'unit': unit,
    'icon': icon,
    'category': category,
    'custom': custom,
  };

  factory BazarProduct.fromJson(Map<dynamic, dynamic> j) => BazarProduct(
    id: '${j['id']}',
    name: '${j['name']}',
    price: (j['price'] as num?)?.toDouble() ?? 0,
    unit: '${j['unit'] ?? 'কেজি'}',
    icon: '${j['icon'] ?? '🛒'}',
    category: '${j['category'] ?? 'অন্যান্য'}',
    custom: j['custom'] == true,
  );

  BazarProduct copy() => BazarProduct.fromJson(toJson());
}

/// আগে থেকে সাজানো সাধারণ পণ্য (দাম আনুমানিক, নিজে বদলানো যায়)।
List<BazarProduct> _seedProducts() {
  var i = 0;
  BazarProduct p(
    String cat,
    String icon,
    String name,
    double price,
    String unit,
  ) => BazarProduct(
    id: 'seed-${i++}',
    name: name,
    price: price,
    unit: unit,
    icon: icon,
    category: cat,
  );
  return [
    // সবজি
    p('সবজি', '🥔', 'আলু', 40, 'কেজি'),
    p('সবজি', '🧅', 'পেঁয়াজ', 80, 'কেজি'),
    p('সবজি', '🧄', 'রসুন', 180, 'কেজি'),
    p('সবজি', '🫚', 'আদা', 200, 'কেজি'),
    p('সবজি', '🍆', 'বেগুন', 60, 'কেজি'),
    p('সবজি', '🍅', 'টমেটো', 60, 'কেজি'),
    p('সবজি', '🌶️', 'কাঁচা মরিচ', 120, 'কেজি'),
    p('সবজি', '🥒', 'শসা', 50, 'কেজি'),
    p('সবজি', '🥕', 'গাজর', 70, 'কেজি'),
    p('সবজি', '🎃', 'মিষ্টি কুমড়া', 45, 'কেজি'),
    p('সবজি', '🥬', 'বাঁধাকপি', 40, 'পিস'),
    p('সবজি', '🥦', 'ফুলকপি', 50, 'পিস'),
    p('সবজি', '🫛', 'ঢেঁড়স', 60, 'কেজি'),
    p('সবজি', '🥒', 'করলা', 80, 'কেজি'),
    p('সবজি', '🍋', 'লেবু', 40, 'হালি'),
    // ফল
    p('ফল', '🍌', 'কলা', 50, 'হালি'),
    p('ফল', '🍎', 'আপেল', 280, 'কেজি'),
    p('ফল', '🍊', 'কমলা', 220, 'কেজি'),
    p('ফল', '🥭', 'আম', 150, 'কেজি'),
    p('ফল', '🍍', 'আনারস', 80, 'পিস'),
    p('ফল', '🍉', 'তরমুজ', 250, 'পিস'),
    p('ফল', '🍇', 'আঙুর', 320, 'কেজি'),
    p('ফল', '🍐', 'পেয়ারা', 100, 'কেজি'),
    p('ফল', '🥥', 'ডাব', 80, 'পিস'),
    p('ফল', '🍈', 'পেঁপে', 60, 'কেজি'),
    // মাছ-মাংস
    p('মাছ-মাংস', '🐟', 'ইলিশ', 1200, 'কেজি'),
    p('মাছ-মাংস', '🐟', 'রুই', 350, 'কেজি'),
    p('মাছ-মাংস', '🐟', 'তেলাপিয়া', 220, 'কেজি'),
    p('মাছ-মাংস', '🦐', 'চিংড়ি', 800, 'কেজি'),
    p('মাছ-মাংস', '🍗', 'মুরগির মাংস', 200, 'কেজি'),
    p('মাছ-মাংস', '🥩', 'গরুর মাংস', 750, 'কেজি'),
    p('মাছ-মাংস', '🥩', 'খাসির মাংস', 1100, 'কেজি'),
    p('মাছ-মাংস', '🥚', 'ডিম', 50, 'হালি'),
    p('মাছ-মাংস', '🥛', 'দুধ', 80, 'লিটার'),
    // মুদি
    p('মুদি', '🍚', 'চাল', 65, 'কেজি'),
    p('মুদি', '🫘', 'মসুর ডাল', 130, 'কেজি'),
    p('মুদি', '🫘', 'মুগ ডাল', 160, 'কেজি'),
    p('মুদি', '🌾', 'আটা', 55, 'কেজি'),
    p('মুদি', '🍬', 'চিনি', 125, 'কেজি'),
    p('মুদি', '🧂', 'লবণ', 40, 'কেজি'),
    p('মুদি', '🫙', 'সয়াবিন তেল', 175, 'লিটার'),
    p('মুদি', '🫙', 'সরিষার তেল', 250, 'লিটার'),
    p('মুদি', '🌶️', 'মরিচ গুঁড়া', 60, 'প্যাকেট'),
    p('মুদি', '🟡', 'হলুদ গুঁড়া', 50, 'প্যাকেট'),
    p('মুদি', '🍞', 'পাউরুটি', 60, 'পিস'),
    p('মুদি', '🍵', 'চা পাতা', 120, 'প্যাকেট'),
    // ইলেকট্রিক
    p('ইলেকট্রিক', '💡', 'বাল্ব', 120, 'পিস'),
    p('ইলেকট্রিক', '🔋', 'ব্যাটারি', 60, 'পিস'),
    p('ইলেকট্রিক', '🔌', 'চার্জার কেবল', 200, 'পিস'),
    p('ইলেকট্রিক', '🌀', 'ফ্যানের ক্যাপাসিটর', 150, 'পিস'),
    p('ইলেকট্রিক', '🔌', 'মাল্টিপ্লাগ', 350, 'পিস'),
    // অন্যান্য
    p('অন্যান্য', '🧼', 'সাবান', 45, 'পিস'),
    p('অন্যান্য', '🧴', 'শ্যাম্পু', 180, 'পিস'),
    p('অন্যান্য', '🪥', 'টুথপেস্ট', 90, 'পিস'),
    p('অন্যান্য', '🧻', 'টিস্যু', 70, 'প্যাকেট'),
    p('অন্যান্য', '🧺', 'ডিটারজেন্ট পাউডার', 110, 'প্যাকেট'),
    p('অন্যান্য', '🦟', 'মশার কয়েল', 30, 'প্যাকেট'),
  ];
}

class BazarItem {
  String productId;
  String name;
  String icon;
  String category;
  String unit;
  double qty;
  double price; // ওইবারের এক এককের দাম
  bool bought;

  BazarItem({
    required this.productId,
    required this.name,
    required this.icon,
    required this.category,
    required this.unit,
    this.qty = 1,
    required this.price,
    this.bought = false,
  });

  double get total => qty * price;

  Map<String, dynamic> toJson() => {
    'productId': productId,
    'name': name,
    'icon': icon,
    'category': category,
    'unit': unit,
    'qty': qty,
    'price': price,
    'bought': bought,
  };

  factory BazarItem.fromJson(Map<dynamic, dynamic> j) => BazarItem(
    productId: '${j['productId']}',
    name: '${j['name']}',
    icon: '${j['icon'] ?? '🛒'}',
    category: '${j['category'] ?? 'অন্যান্য'}',
    unit: '${j['unit'] ?? 'কেজি'}',
    qty: (j['qty'] as num?)?.toDouble() ?? 1,
    price: (j['price'] as num?)?.toDouble() ?? 0,
    bought: j['bought'] == true,
  );

  BazarItem copy({bool resetBought = false}) => BazarItem(
    productId: productId,
    name: name,
    icon: icon,
    category: category,
    unit: unit,
    qty: qty,
    price: price,
    bought: resetBought ? false : bought,
  );
}

class BazarList {
  final String id;
  String title;
  DateTime date;
  List<BazarItem> items;
  String? moneyExpenseId; // Money-তে যোগ হলে সেই খরচের id
  final DateTime createdAt;

  BazarList({
    required this.id,
    required this.title,
    required this.date,
    required this.items,
    this.moneyExpenseId,
    required this.createdAt,
  });

  double get total => items.fold(0, (s, i) => s + i.total);
  double get boughtTotal =>
      items.where((i) => i.bought).fold(0, (s, i) => s + i.total);
  int get boughtCount => items.where((i) => i.bought).length;
  bool get inMoney => moneyExpenseId != null;

  /// বিভাগ অনুযায়ী item (গাছের মতো হিসাবের জন্য), বিভাগের ক্রম ঠিক।
  Map<String, List<BazarItem>> get byCategory {
    final out = <String, List<BazarItem>>{};
    for (final c in kBazarCategories) {
      final list = items.where((i) => i.category == c.name).toList();
      if (list.isNotEmpty) out[c.name] = list;
    }
    for (final i in items) {
      if (!out.containsKey(i.category)) out[i.category] = [i];
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'date': date.toIso8601String(),
    'items': items.map((i) => i.toJson()).toList(),
    'moneyExpenseId': moneyExpenseId,
    'createdAt': createdAt.toIso8601String(),
  };

  factory BazarList.fromJson(Map<dynamic, dynamic> j) => BazarList(
    id: '${j['id']}',
    title: '${j['title']}',
    date: DateTime.tryParse('${j['date']}') ?? DateTime.now(),
    items: (j['items'] as List? ?? const [])
        .whereType<Map>()
        .map(BazarItem.fromJson)
        .toList(),
    moneyExpenseId: j['moneyExpenseId'] as String?,
    createdAt: DateTime.tryParse('${j['createdAt']}') ?? DateTime.now(),
  );
}

/// পুরোনো Shopping List / Price History / Inventory থেকে বাজারে আনার ফল।
class BazarMigrationResult {
  final bool shoppingImported;
  final int shoppingItems;
  final int priceEntries;
  final int priceSkipped;
  final int inventoryLow;

  const BazarMigrationResult({
    this.shoppingImported = false,
    this.shoppingItems = 0,
    this.priceEntries = 0,
    this.priceSkipped = 0,
    this.inventoryLow = 0,
  });
}

/// পুরোনো Inventory-র একটি স্টক entry (data 'inventory' box-এই থাকে)।
class BazarStockItem {
  final Object key;
  final String name;
  final double stock;
  final String unit;

  const BazarStockItem({
    required this.key,
    required this.name,
    required this.stock,
    required this.unit,
  });

  bool get low => BazarStore.isLowStock(stock, unit);
}

class BazarStore {
  BazarStore._();

  static const String legacyShoppingListId = 'legacy-shopping-v1';
  static const String _legacyShoppingFlag = 'legacyShoppingImportedV1';

  static Box get _box => Hive.box('bazar');

  // ---------- পণ্য ----------
  static List<BazarProduct> products() {
    final saved = _box.get('products');
    final overrides = <String, BazarProduct>{};
    final custom = <BazarProduct>[];
    if (saved is List) {
      for (final e in saved.whereType<Map>()) {
        final p = BazarProduct.fromJson(e);
        if (p.custom) {
          custom.add(p);
        } else {
          overrides[p.id] = p;
        }
      }
    }
    final deleted = (_box.get('deletedProducts') as List? ?? const [])
        .map((e) => '$e')
        .toSet();
    return [
      for (final s in _seedProducts())
        if (!deleted.contains(s.id)) overrides[s.id] ?? s,
      ...custom,
    ];
  }

  static void _saveProducts(List<BazarProduct> changed) {
    final saved = _box.get('products');
    final all = <String, Map<String, dynamic>>{};
    if (saved is List) {
      for (final e in saved.whereType<Map>()) {
        all['${e['id']}'] = Map<String, dynamic>.from(e);
      }
    }
    for (final p in changed) {
      all[p.id] = p.toJson();
    }
    _box.put('products', all.values.toList());
  }

  /// পণ্য যোগ/বদল। দাম বদলালে দামের ইতিহাসে ওঠে।
  static void saveProduct(BazarProduct p) {
    final before = products().where((x) => x.id == p.id).firstOrNull;
    if (before != null && before.price != p.price) {
      _recordPrice(p.id, before.price, p.price);
    }
    _saveProducts([p]);
  }

  static BazarProduct addProduct({
    required String name,
    required double price,
    required String unit,
    required String icon,
    required String category,
  }) {
    final p = BazarProduct(
      id: 'custom-${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      price: price,
      unit: unit,
      icon: icon,
      category: category,
      custom: true,
    );
    _saveProducts([p]);
    return p;
  }

  static void deleteProduct(BazarProduct p) {
    if (p.custom) {
      final saved = _box.get('products');
      if (saved is List) {
        _box.put(
          'products',
          saved.where((e) => e is Map && '${e['id']}' != p.id).toList(),
        );
      }
    } else {
      final deleted =
          (_box.get('deletedProducts') as List? ?? const [])
              .map((e) => '$e')
              .toSet()
            ..add(p.id);
      _box.put('deletedProducts', deleted.toList());
    }
  }

  // ---------- দামের ইতিহাস ----------
  static void _recordPrice(String productId, double oldPrice, double newPrice) {
    final raw = _box.get('priceHistory');
    final all = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    final list = (all[productId] as List? ?? const []).toList();
    if (list.isEmpty) {
      list.add({'price': oldPrice, 'at': DateTime.now().toIso8601String()});
    }
    list.add({'price': newPrice, 'at': DateTime.now().toIso8601String()});
    all[productId] = list;
    _box.put('priceHistory', all);
  }

  /// পুরোনো থেকে নতুন দাম ({price, at})।
  static List<({double price, DateTime at})> priceHistory(String productId) {
    final raw = _box.get('priceHistory');
    if (raw is! Map) return const [];
    final list = raw[productId];
    if (list is! List) return const [];
    return [
      for (final e in list.whereType<Map>())
        (
          price: (e['price'] as num?)?.toDouble() ?? 0,
          at: DateTime.tryParse('${e['at']}') ?? DateTime.now(),
        ),
    ];
  }

  // ---------- তালিকা ----------
  static List<BazarList> lists() {
    if (!Hive.isBoxOpen('bazar')) return [];
    final raw = _box.get('lists');
    if (raw is! List) return [];
    final out = raw.whereType<Map>().map(BazarList.fromJson).toList();
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  static void saveList(BazarList list) {
    final all = lists();
    final idx = all.indexWhere((l) => l.id == list.id);
    if (idx >= 0) {
      all[idx] = list;
    } else {
      all.add(list);
    }
    _box.put('lists', all.map((l) => l.toJson()).toList());
  }

  static void deleteList(String id) {
    final all = lists()..removeWhere((l) => l.id == id);
    _box.put('lists', all.map((l) => l.toJson()).toList());
  }

  static BazarList newList({String? title, DateTime? date}) {
    final now = DateTime.now();
    final d = date ?? now;
    return BazarList(
      id: 'bazar-${now.microsecondsSinceEpoch}',
      title: (title == null || title.trim().isEmpty)
          ? '${bazarBnDate(d)} বাজার'
          : title.trim(),
      date: d,
      items: [],
      createdAt: now,
    );
  }

  /// আগের তালিকা copy — নতুন তারিখ/title, কেনা tick মুছে, Money link ছাড়া।
  static BazarList copyList(BazarList from, {String? title, DateTime? date}) {
    final now = DateTime.now();
    final d = date ?? now;
    final copy = BazarList(
      id: 'bazar-${now.microsecondsSinceEpoch}',
      title: (title == null || title.trim().isEmpty)
          ? '${bazarBnDate(d)} বাজার'
          : title.trim(),
      date: d,
      items: from.items.map((i) => i.copy(resetBought: true)).toList(),
      createdAt: now,
    );
    saveList(copy);
    return copy;
  }

  /// এই মাসের বাজার মোট (তালিকার তারিখ অনুযায়ী)।
  static double monthTotal(DateTime month) => lists()
      .where((l) => l.date.year == month.year && l.date.month == month.month)
      .fold(0, (s, l) => s + l.total);

  // ---------- পুরোনো data থেকে migration ----------
  // পুরোনো box ('shopping_list', 'prices', 'inventory') মুছা হয় না —
  // শুধু পড়ে বাজারে আনা হয়, যাতে কিছু হারালে পুরোনোটা থেকেই যায়।

  static String _normName(Object? raw) =>
      '${raw ?? ''}'.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// একক → মূল এককের গুণক (হালি = ৪টা, আধা কেজি = ০.৫ কেজি...)।
  static const Map<String, double> _unitFactor = {
    'পিস': 1,
    'টা': 1,
    'টুকরা': 1,
    'হালি': 4,
    'ডজন': 12,
    'জোড়া': 2,
    'আধা ডজন': 6,
    'কুড়ি': 20,
    'শ': 100,
    'কেজি': 1,
    'আধা কেজি': 0.5,
    'লিটার': 1,
    'মিটার': 1,
    'প্যাকেট': 1,
    'প্যাক': 1,
    'বোতল': 1,
  };

  static String _unitFamily(String unit) {
    const count = {
      'পিস',
      'টা',
      'টুকরা',
      'হালি',
      'ডজন',
      'জোড়া',
      'আধা ডজন',
      'কুড়ি',
      'শ',
    };
    if (count.contains(unit)) return 'count';
    if (unit == 'কেজি' || unit == 'আধা কেজি') return 'weight';
    if (unit == 'প্যাকেট' || unit == 'প্যাক') return 'pack';
    return unit;
  }

  /// [fromUnit]-এর এক এককের দাম [toUnit]-এর এক এককের দামে বদলানো।
  /// একই ধরনের একক না হলে null (যেমন প্যাকেট → কেজি বোঝা যায় না)।
  static double? _priceBetween(double price, String fromUnit, String toUnit) {
    if (fromUnit == toUnit) return price;
    if (_unitFamily(fromUnit) != _unitFamily(toUnit)) return null;
    final from = _unitFactor[fromUnit];
    final to = _unitFactor[toUnit];
    if (from == null || to == null || from <= 0) return null;
    return price / from * to;
  }

  static String _normUnit(String unit) {
    switch (unit.trim()) {
      case 'টা':
      case 'টুকরা':
        return 'পিস';
      case 'প্যাক':
        return 'প্যাকেট';
      case 'আধা কেজি':
        return 'কেজি';
      case '':
        return 'পিস';
      default:
        return unit.trim();
    }
  }

  static BazarProduct? _findProduct(String name) {
    final n = _normName(name);
    for (final p in products()) {
      if (_normName(p.name) == n) return p;
    }
    return null;
  }

  static BazarProduct? _findProductById(String id) {
    for (final p in products()) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// বাজারে নেই এমন পুরোনো পণ্য — নির্দিষ্ট id দিয়ে custom পণ্য বানানো,
  /// যাতে migration আবার চললেও একই পণ্য দুবার না হয়।
  static BazarProduct _legacyProduct(String name, String unit, double price) {
    final existing = _findProduct(name);
    if (existing != null) return existing;
    final p = BazarProduct(
      id: 'legacy-${_normName(name)}-${_normUnit(unit)}',
      name: _normName(name),
      price: price,
      unit: _normUnit(unit),
      icon: marketEmoji(name),
      category: 'অন্যান্য',
      custom: true,
    );
    _saveProducts([p]);
    return p;
  }

  /// পুরোনো data বাজারে আনা।
  ///
  /// - Shopping List: একবারই (flag দিয়ে), 'পুরোনো কেনাকাটার তালিকা'
  ///   নামে একটা বাজার তালিকা হয়; done → কেনা tick।
  /// - Price History ('prices' box): নোট থেকে এখনো নতুন দাম ঢোকে বলে
  ///   প্রতিবার merge হয়, কিন্তু পুরোনো entry-র id ধরে dedup — একই
  ///   দাম দুবার ওঠে না। একক বদলানো না গেলে সেই entry বাদ (পুরোনো
  ///   box-এ থেকেই যায়)।
  /// - Inventory: data সরানো হয় না; কম-স্টক বাজারের পর্দা থেকে
  ///   তালিকায় যোগ করা যায় ([addStockItemToBazar])।
  static BazarMigrationResult migrateLegacy({DateTime? now}) {
    final at = now ?? DateTime.now();
    var priceEntries = 0;
    var priceSkipped = 0;

    // ১) দামের ইতিহাস আগে — তাহলে shopping item-এর দামও মিলবে।
    if (Hive.isBoxOpen('prices')) {
      final raw = _box.get('priceHistory');
      final all = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{};
      final latest = <String, ({double price, DateTime at})>{};
      final entries = Hive.box('prices').values.whereType<Map>().toList()
        ..sort(
          (a, b) =>
              ((a['time'] as num?) ?? 0).compareTo((b['time'] as num?) ?? 0),
        );
      for (final e in entries) {
        final name = _normName(e['item']);
        final qty = (e['qty'] as num?)?.toDouble() ?? 0;
        final total = (e['total'] as num?)?.toDouble() ?? 0;
        final unit = '${e['unit'] ?? 'পিস'}'.trim();
        if (name.isEmpty || qty <= 0 || total <= 0) {
          priceSkipped++;
          continue;
        }
        final perUnit = total / qty;
        var product = _findProduct(name);
        double? converted;
        if (product == null) {
          converted = _priceBetween(perUnit, unit, _normUnit(unit));
          product = _legacyProduct(name, unit, converted ?? perUnit);
        } else {
          converted = _priceBetween(perUnit, unit, product.unit);
        }
        if (converted == null) {
          priceSkipped++;
          continue;
        }
        final timeMs = (e['time'] as num?)?.toInt() ?? 0;
        final when = timeMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(timeMs)
            : at;
        final legacyId = '${e['id'] ?? ''}';
        final list = (all[product.id] as List? ?? const []).toList();
        final duplicate = list.whereType<Map>().any(
          (h) =>
              (legacyId.isNotEmpty && '${h['legacyId'] ?? ''}' == legacyId) ||
              ((h['price'] as num?)?.toDouble() == converted &&
                  '${h['at']}' == when.toIso8601String()),
        );
        if (!duplicate) {
          list.add({
            'price': converted,
            'at': when.toIso8601String(),
            if (legacyId.isNotEmpty) 'legacyId': legacyId,
          });
          list.sort(
            (a, b) => '${(a as Map)['at']}'.compareTo('${(b as Map)['at']}'),
          );
          all[product.id] = list;
          priceEntries++;
        }
        final prev = latest[product.id];
        if (prev == null || !when.isBefore(prev.at)) {
          latest[product.id] = (price: converted, at: when);
        }
      }
      if (priceEntries > 0) _box.put('priceHistory', all);
      // সবচেয়ে নতুন পুরোনো দামই পণ্যের বর্তমান দাম — তবে বাজারে নিজে
      // বদলানো দাম (ইতিহাসে তার চেয়ে নতুন) থাকলে সেটাই থাকবে।
      for (final entry in latest.entries) {
        final product = _findProductById(entry.key);
        if (product == null || product.price == entry.value.price) continue;
        final history = priceHistory(product.id);
        final lastAt = history.isEmpty ? null : history.last.at;
        if (lastAt == null || !entry.value.at.isBefore(lastAt)) {
          product.price = entry.value.price;
          _saveProducts([product]);
        }
      }
    }

    // ২) Shopping List — একবারই।
    var shoppingImported = false;
    var shoppingItems = 0;
    if (_box.get(_legacyShoppingFlag) != true &&
        Hive.isBoxOpen('shopping_list')) {
      final items =
          Hive.box('shopping_list').values
              .whereType<Map>()
              .where((m) => _normName(m['name']).isNotEmpty)
              .toList()
            ..sort((a, b) {
              final ad = a['done'] == true;
              final bd = b['done'] == true;
              if (ad != bd) return ad ? 1 : -1;
              return ((a['addedAt'] as num?) ?? 0).compareTo(
                (b['addedAt'] as num?) ?? 0,
              );
            });
      if (items.isNotEmpty &&
          !lists().any((l) => l.id == legacyShoppingListId)) {
        var latestAt = at;
        var seenAdded = false;
        final bazarItems = <BazarItem>[];
        for (final m in items) {
          final name = _normName(m['name']);
          final unit = '${m['unit'] ?? 'পিস'}'.trim();
          final product = _legacyProduct(name, unit, 0);
          final addedMs = (m['addedAt'] as num?)?.toInt() ?? 0;
          if (addedMs > 0) {
            final added = DateTime.fromMillisecondsSinceEpoch(addedMs);
            if (!seenAdded || added.isAfter(latestAt)) latestAt = added;
            seenAdded = true;
          }
          bazarItems.add(
            BazarItem(
              productId: product.id,
              name: product.name,
              icon: product.icon,
              category: product.category,
              unit: unit.isEmpty ? product.unit : unit,
              qty: (m['qty'] as num?)?.toDouble() ?? 1,
              price: _priceBetween(product.price, product.unit, unit) ?? 0,
              bought: m['done'] == true,
            ),
          );
        }
        saveList(
          BazarList(
            id: legacyShoppingListId,
            title: 'পুরোনো কেনাকাটার তালিকা',
            date: latestAt,
            items: bazarItems,
            createdAt: latestAt,
          ),
        );
        shoppingItems = bazarItems.length;
      }
      _box.put(_legacyShoppingFlag, true);
      shoppingImported = true;
    }

    return BazarMigrationResult(
      shoppingImported: shoppingImported,
      shoppingItems: shoppingItems,
      priceEntries: priceEntries,
      priceSkipped: priceSkipped,
      inventoryLow: stockItems().where((s) => s.low).length,
    );
  }

  // ---------- স্টক (পুরোনো Inventory, বাজারের ভেতরে) ----------
  static bool isLowStock(double stock, String unit) {
    if (stock <= 0) return true;
    final countable =
        unit != 'কেজি' &&
        unit != 'আধা কেজি' &&
        unit != 'লিটার' &&
        unit != 'মিটার';
    return countable ? stock <= 1 : stock <= 0.5;
  }

  static List<BazarStockItem> stockItems() {
    if (!Hive.isBoxOpen('inventory')) return const [];
    final box = Hive.box('inventory');
    final out = <BazarStockItem>[];
    for (final key in box.keys) {
      final v = box.get(key);
      if (v is! Map) continue;
      final name = _normName(v['name']);
      if (name.isEmpty) continue;
      out.add(
        BazarStockItem(
          key: key as Object,
          name: name,
          stock: (v['stock'] as num?)?.toDouble() ?? 0,
          unit: '${v['unit'] ?? 'টা'}',
        ),
      );
    }
    out.sort((a, b) {
      if (a.low != b.low) return a.low ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    return out;
  }

  static void setStock(Object key, double stock) {
    if (!Hive.isBoxOpen('inventory')) return;
    final box = Hive.box('inventory');
    final v = box.get(key);
    if (v is! Map) return;
    box.put(key, {
      ...v,
      'stock': stock < 0 ? 0 : stock,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// কম-স্টক পণ্য আজকের 'স্টক থেকে বাজার' তালিকায় যোগ (থাকলে পরিমাণ +১)।
  static BazarList addStockItemToBazar({
    required String name,
    required String unit,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final id =
        'stock-${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')}';
    var list = lists().where((l) => l.id == id).firstOrNull;
    list ??= BazarList(
      id: id,
      title: 'স্টক থেকে বাজার',
      date: at,
      items: [],
      createdAt: at,
    );
    final product = _legacyProduct(name, unit, 0);
    final existing = list.items
        .where((i) => i.productId == product.id && !i.bought)
        .firstOrNull;
    if (existing != null) {
      existing.qty += 1;
    } else {
      list.items.add(
        BazarItem(
          productId: product.id,
          name: product.name,
          icon: product.icon,
          category: product.category,
          unit: product.unit,
          qty: 1,
          price: product.price,
        ),
      );
    }
    saveList(list);
    return list;
  }

  /// Money-তে খরচ যোগ। একই তালিকা দুবার যোগ হয় না।
  /// ফেরত: যোগ হলে খরচের id, আগেই থাকলে null।
  static String? addToMoney(BazarList list) {
    if (list.inMoney || list.total <= 0) return null;
    final id = 'bazar-${list.id}';
    final box = Hive.box<Expense>('expenses');
    if (box.values.any((e) => e.id == id)) {
      list.moneyExpenseId = id;
      saveList(list);
      return null;
    }
    box.add(
      Expense(
        id: id,
        title: 'বাজার — ${list.title}',
        amount: list.total,
        category: 'food',
        date: list.date,
        note: 'বাজার তালিকা থেকে (${list.items.length}টা পণ্য)',
      ),
    );
    list.moneyExpenseId = id;
    saveList(list);
    return id;
  }
}

const List<String> _bnMonths = [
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

String bazarBnDate(DateTime d) =>
    '${TextNormalizer.banglaDigits('${d.day}')} ${_bnMonths[d.month - 1]}';

String bazarBnNum(double v) =>
    TextNormalizer.banglaDigits(v == v.roundToDouble() ? '${v.toInt()}' : '$v');

String bazarTk(double v) => '${bazarBnNum(v.roundToDouble())}৳';

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

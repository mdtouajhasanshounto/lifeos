/// Typed Hive box-এ নিরাপদ প্রবেশ।
///
/// মূল bug: অ্যাপ `notes`/`tasks`/`expenses`/`habits`/`inbox` box
/// typed আকারে খোলে (`Box<Note>` ইত্যাদি), কিন্তু sync code
/// `Hive.box<dynamic>(name)` দিয়ে পড়তে যেত। Hive ভেতরে
/// `valueType == E` exact মেলায়, তাই typed box-এ dynamic চাইলে
/// HiveError ছোড়ে — প্রথম backup প্রতিবার snapshot ধাপেই আটকে
/// `sync_unexpected` দেখাত। Test-এ box dynamic খোলা হতো বলে
/// ধরা পড়েনি।
///
/// এখানে আগে dynamic, না হলে আসল type ধরে খোলা হয় — box যেভাবে
/// খোলা ছিল সেভাবেই পাওয়া যায়। কোন type-এ দেখা গেছে মনে রাখা
/// হয়, যাতে বন্ধ করে আবার খুললে (snapshot/restore) type না বদলায়।
/// লেখার সময় typed box-এ model-ই দিতে হবে।
library;

import 'package:hive/hive.dart';

import '../../models/expense.dart';
import '../../models/habit.dart';
import '../../models/inbox_item.dart';
import '../../models/note.dart';
import '../../models/task.dart';

const Set<String> _typedBoxes = {
  'tasks',
  'notes',
  'expenses',
  'habits',
  'inbox',
};

/// box → typed আকারে দেখা গেছে কিনা।
final Map<String, bool> _seenTyped = <String, bool>{};

Box<dynamic> _typedBox(String name) => switch (name) {
  'tasks' => Hive.box<Task>(name),
  'notes' => Hive.box<Note>(name),
  'expenses' => Hive.box<Expense>(name),
  'habits' => Hive.box<Habit>(name),
  'inbox' => Hive.box<InboxItem>(name),
  _ => Hive.box<dynamic>(name),
};

Future<Box<dynamic>> _openTypedBox(String name) => switch (name) {
  'tasks' => Hive.openBox<Task>(name),
  'notes' => Hive.openBox<Note>(name),
  'expenses' => Hive.openBox<Expense>(name),
  'habits' => Hive.openBox<Habit>(name),
  'inbox' => Hive.openBox<InboxItem>(name),
  _ => Hive.openBox<dynamic>(name),
};

/// খোলা user box, যেভাবে খোলা আছে সেভাবে। Box খোলা না থাকলে HiveError।
Box<dynamic> hiveUserBox(String name) {
  try {
    final box = Hive.box<dynamic>(name);
    _seenTyped[name] = false;
    return box;
  } on HiveError {
    if (!_typedBoxes.contains(name)) rethrow;
    final box = _typedBox(name);
    _seenTyped[name] = true;
    return box;
  }
}

/// User box খোলে — আগে যেভাবে দেখা গেছে সেভাবে, নইলে production
/// type ধরে (typed boxগুলো অ্যাপ typed আকারেই খোলে)।
Future<Box<dynamic>> openHiveUserBox(String name) async {
  if (Hive.isBoxOpen(name)) return hiveUserBox(name);
  final seenTyped = _seenTyped[name];
  if (seenTyped == false) return Hive.openBox<dynamic>(name);
  return _openTypedBox(name);
}

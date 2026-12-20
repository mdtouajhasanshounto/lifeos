import 'package:hive_flutter/hive_flutter.dart';

/// ব্যবহারকারীর নিজের নাম — Settings থেকে বসানো যায়।
///
/// আগে মূল পর্দার শুভেচ্ছায় একজনের নাম hardcode করা ছিল; অ্যাপ অন্য
/// কাউকে দিলে তার পর্দায়ও ওই নামই দেখাত। এখন নাম না বসালে সাধারণ
/// শুভেচ্ছা দেখায়, কারও নাম নয়। নাম settings box-এ থাকে ও sync হয়।
class UserName {
  static const key = 'user_name';

  static String get name {
    final raw = Hive.box('settings').get(key);
    return raw is String ? raw.trim() : '';
  }

  static Future<void> save(String value) async {
    final trimmed = value.trim();
    final box = Hive.box('settings');
    if (trimmed.isEmpty) {
      await box.delete(key);
    } else {
      await box.put(key, trimmed);
    }
  }

  /// মূল পর্দার শুভেচ্ছা: নাম থাকলে নামসহ, না থাকলে সাধারণ।
  static String greeting([String? name]) {
    final n = (name ?? UserName.name).trim();
    return n.isEmpty ? 'আসসালামু আলাইকুম' : 'আসসালামু আলাইকুম, $n';
  }
}


import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// একাধিক Hive box-এর যেকোনো একটা বদলালেই আবার build করে।
///
/// অনেক পর্দা এক box-এর data দেখায় কিন্তু আরেক box-এর meta
/// (যেমন নোটের তালিকা `notes` + `note_meta`-র private/tag) পড়ে।
/// শুধু একটা box শুনলে অন্য box-এ বদল (ব্যক্তিগত নোট চালু,
/// নাম বদল, শিবির চালু) সঙ্গে সঙ্গে দেখায় না — back দিয়ে আবার
/// এলে তখন দেখায়। এই widget সেই stale UI আটকায়।
class MultiBoxListenable extends StatelessWidget {
  final List<Listenable> listenables;
  final WidgetBuilder builder;

  const MultiBoxListenable({
    super.key,
    required this.listenables,
    required this.builder,
  });

  /// box নাম ধরে — box খোলা না থাকলে সেইটা বাদ (crash নয়)।
  factory MultiBoxListenable.boxes({
    Key? key,
    required List<String> names,
    Map<String, List<dynamic>> keys = const {},
    required WidgetBuilder builder,
  }) {
    return MultiBoxListenable(
      key: key,
      listenables: [
        for (final name in names)
          if (Hive.isBoxOpen(name)) Hive.box(name).listenable(keys: keys[name]),
      ],
      builder: builder,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (listenables.isEmpty) return builder(context);
    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) => builder(context),
    );
  }
}

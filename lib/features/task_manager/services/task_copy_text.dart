import 'package:flutter/services.dart';

import '../../../../models/task.dart';

/// কাজের লেখা clipboard-এ নেওয়ার জন্য সাধারণ লেখা বানায়।
///
/// আগে কাজের পর্দায় copy করার কোনো পথই ছিল না (শুধু backup JSON
/// copy ছিল), তাই শিরোনাম/বর্ণনা/তালিকা কোথাও পাঠাতে গেলে হাতে
/// লিখতে হতো। এখানে তিন রূপ: শুধু লেখা, বিস্তারিত, পুরো তালিকা।

String _date(DateTime? d) {
  if (d == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year}';
}

String _priority(int p) => switch (p) {
  >= 2 => 'জরুরি',
  1 => 'মাঝারি',
  _ => 'হালকা',
};

/// শুধু কাজের লেখা: শিরোনাম, থাকলে বর্ণনা।
String taskPlainText(Task task) {
  final desc = (task.description ?? '').trim();
  return desc.isEmpty ? task.title : '${task.title}\n$desc';
}

/// বিস্তারিত: অবস্থা, ডেডলাইন, অগ্রাধিকার, জায়গা, tag, আইটেম,
/// সাব-কাজসহ।
String taskDetailText(Task task, {List<Task> children = const []}) {
  final lines = <String>[
    '${task.isCompleted ? '☑' : '☐'} ${task.title}',
  ];
  final desc = (task.description ?? '').trim();
  if (desc.isNotEmpty) lines.add(desc);
  if (task.deadline != null) lines.add('ডেডলাইন: ${_date(task.deadline)}');
  lines.add('অগ্রাধিকার: ${_priority(task.priority)}');
  if ((task.location ?? '').trim().isNotEmpty) {
    lines.add('জায়গা: ${task.location!.trim()}');
  }
  final tags = task.tags ?? const <String>[];
  if (tags.isNotEmpty) lines.add('Tag: ${tags.map((t) => '#$t').join(' ')}');
  final items = task.itemList;
  if (items.isNotEmpty) {
    lines.add('আইটেম:');
    for (final item in items) {
      final qty = item.qtyText;
      lines.add('  • ${item.name}${qty.isEmpty ? '' : ' — $qty'}');
    }
  }
  if (children.isNotEmpty) {
    lines.add('সাব-কাজ:');
    for (final child in children) {
      lines.add('  ${child.isCompleted ? '☑' : '☐'} ${child.title}');
    }
  }
  return lines.join('\n');
}

/// পুরো তালিকা: শিরোনামসহ প্রতিটা কাজ এক লাইনে, বর্ণনা থাকলে নিচে।
String taskListText(String listName, List<Task> tasks) {
  final lines = <String>[listName];
  for (final task in tasks) {
    final deadline = task.deadline == null
        ? ''
        : ' (${_date(task.deadline)})';
    lines.add('${task.isCompleted ? '☑' : '☐'} ${task.title}$deadline');
    final desc = (task.description ?? '').trim();
    if (desc.isNotEmpty) lines.add('   $desc');
  }
  return lines.join('\n');
}

Future<void> copyTaskText(String text) =>
    Clipboard.setData(ClipboardData(text: text));

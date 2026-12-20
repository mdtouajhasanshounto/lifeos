import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/services/task_copy_text.dart';
import 'package:lifeos/models/task.dart';

void main() {
  final task = Task(
    id: 't1',
    title: 'বাজার করা',
    description: 'সন্ধ্যায় যাব',
    priority: 2,
    createdAt: DateTime(2026, 12, 20),
    deadline: DateTime(2026, 12, 21),
    location: 'মাগুরা বাজার',
    tags: ['বাজার'],
    items: [
      {'name': 'আলু', 'qty': 2, 'unit': 'কেজি', 'emoji': '🥔'},
    ],
  );
  final child = Task(
    id: 't2',
    title: 'তেল কেনা',
    createdAt: DateTime(2026, 12, 20),
    isCompleted: true,
    parentId: 't1',
  );

  test('লেখা কপি: শিরোনাম ও বর্ণনা', () {
    expect(taskPlainText(task), 'বাজার করা\nসন্ধ্যায় যাব');
    expect(taskPlainText(child), 'তেল কেনা');
  });

  test('বিস্তারিত কপি: সব তথ্য', () {
    final text = taskDetailText(task, children: [child]);
    expect(text, contains('☐ বাজার করা'));
    expect(text, contains('ডেডলাইন: 21/12/2026'));
    expect(text, contains('অগ্রাধিকার: জরুরি'));
    expect(text, contains('আলু'));
    expect(text, contains('☑ তেল কেনা'));
  });

  test('তালিকা কপি', () {
    final text = taskListText('আজকের কাজ', [task, child]);
    expect(text, startsWith('আজকের কাজ'));
    expect(text, contains('☐ বাজার করা (21/12/2026)'));
    expect(text, contains('☑ তেল কেনা'));
  });
}

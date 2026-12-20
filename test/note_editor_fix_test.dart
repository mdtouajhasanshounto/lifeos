import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/services/note_ai.dart';

void main() {
  test('সব ভুল একবারে ঠিক', () {
    const text = 'shanto dhaka jabe. ami ভূল করছি, ইনশাল্লাহ ঠিক হবে।';
    final issues = NoteAi.checkOffline(text);
    expect(issues.length, greaterThanOrEqualTo(3));
    final (fixed, count) = NoteAi.applyAllIssues(text, issues);
    expect(count, issues.length);
    expect(fixed, contains('Shanto'));
    expect(fixed, contains('Dhaka'));
    expect(fixed, contains('ভুল'));
    expect(fixed, contains('ইনশাআল্লাহ'));
    expect(fixed, isNot(contains('ভূল')));
  });

  test('বদলে যাওয়া লেখায় ভুল বসে না', () {
    const text = 'shanto';
    final issues = NoteAi.checkOffline(text);
    final (fixed, count) = NoteAi.applyAllIssues('xxxxx', issues);
    expect(count, 0);
    expect(fixed, 'xxxxx');
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/features/task_manager/services/task_snapshot.dart';
import 'package:lifeos/models/task.dart';

import '../features/task_manager/task_manager_test_harness.dart';

/// Records the adapter's write calls in order. The Task adapter only uses
/// `writeByte` and `write`, so the remaining members can stay unimplemented.
class _RecordingWriter implements BinaryWriter {
  final List<Object?> events = <Object?>[];

  @override
  void writeByte(int byte) => events.add(byte);

  @override
  void write<T>(T value, {bool writeTypeId = true}) => events.add(value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Replays the events produced by [_RecordingWriter] (or a handcrafted legacy
/// field list) through [BinaryReader]'s two adapter-facing methods.
class _PlaybackReader implements BinaryReader {
  _PlaybackReader(this.events);

  final List<Object?> events;
  int _index = 0;

  @override
  int readByte() => events[_index++] as int;

  @override
  dynamic read([int? typeId]) => events[_index++];

  @override
  int get availableBytes => events.length - _index;

  @override
  int get usedBytes => _index;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final DateTime _created = DateTime.utc(2026, 1, 1, 8, 30);
final DateTime _deadline = DateTime.utc(2026, 2, 1, 18);
final DateTime _completedAt = DateTime.utc(2026, 2, 2, 9);
final DateTime _updatedAt = DateTime.utc(2026, 2, 3, 10, 15);

Task _fullyPopulatedTask() => Task(
  id: 'task-1',
  title: 'সব ফিল্ড',
  description: 'description',
  priority: 2,
  createdAt: _created,
  deadline: _deadline,
  isCompleted: true,
  estimatedMinutes: 45,
  actualMinutes: 30,
  category: 'Study',
  parentId: 'parent-1',
  order: 7,
  items: [
    {'name': 'milk', 'qty': 1.5, 'unit': 'L', 'emoji': '🥛'},
  ],
  expectedCost: 125.5,
  completedAt: _completedAt,
  location: 'ঢাকা',
  archived: true,
  recurrence: {
    'unit': 'weekly',
    'interval': 2,
    'weekdays': [1, 3],
  },
  history: [
    {'at': '2026-02-02T09:00:00.000Z', 'action': 'done', 'detail': 'ok'},
  ],
  expenseSaved: true,
  listId: 'list-1',
  status: 'in_progress',
  tags: ['urgent', 'study'],
  updatedAt: _updatedAt,
  seriesId: 'series-1',
  dependencyIds: ['task-0', 'task-2'],
  templateId: 'template-1',
);

/// A record written by the 20-field Task schema (fields 0-19 only).
List<Object?> _legacyEvents({bool includeLegacyDefaults = true}) {
  final fields = <Object?>[
    0,
    'legacy-1',
    1,
    'পুরোনো কাজ',
    2,
    'old description',
    3,
    1,
    4,
    _created,
    5,
    _deadline,
    6,
    true,
    7,
    15,
    8,
    10,
    9,
    'Study',
    10,
    'parent-legacy',
    if (includeLegacyDefaults) ...<Object?>[11, 3],
    12,
    [
      {'name': 'চাল', 'qty': 2, 'unit': 'kg'},
    ],
    13,
    99.5,
    14,
    _completedAt,
    15,
    'বাসা',
    if (includeLegacyDefaults) ...<Object?>[16, true],
    17,
    {'unit': 'daily', 'interval': 1},
    18,
    [
      {'at': '2026-01-01T09:00:00.000Z', 'action': 'created'},
    ],
    if (includeLegacyDefaults) ...<Object?>[19, true],
  ];
  return <Object?>[fields.length ~/ 2, ...fields];
}

void main() {
  group('Task Hive adapter compatibility', () {
    test('legacy 20-field payload keeps every old value', () {
      final task = TaskAdapter().read(_PlaybackReader(_legacyEvents()));

      expect(task.id, 'legacy-1');
      expect(task.title, 'পুরোনো কাজ');
      expect(task.description, 'old description');
      expect(task.priority, 1);
      expect(task.createdAt, _created);
      expect(task.deadline, _deadline);
      expect(task.isCompleted, isTrue);
      expect(task.estimatedMinutes, 15);
      expect(task.actualMinutes, 10);
      expect(task.category, 'Study');
      expect(task.parentId, 'parent-legacy');
      expect(task.order, 3);
      expect(task.items, [
        {'name': 'চাল', 'qty': 2, 'unit': 'kg'},
      ]);
      expect(task.expectedCost, 99.5);
      expect(task.completedAt, _completedAt);
      expect(task.location, 'বাসা');
      expect(task.archived, isTrue);
      expect(task.recurrence, {'unit': 'daily', 'interval': 1});
      expect(task.history, [
        {'at': '2026-01-01T09:00:00.000Z', 'action': 'created'},
      ]);
      expect(task.expenseSaved, isTrue);
    });

    test('legacy payload leaves new fields null and falls back updatedAt', () {
      final task = TaskAdapter().read(_PlaybackReader(_legacyEvents()));

      expect(task.listId, isNull);
      expect(task.status, isNull);
      expect(task.tags, isNull);
      expect(task.seriesId, isNull);
      expect(task.dependencyIds, isNull);
      expect(task.templateId, isNull);
      expect(task.updatedAt, _created);
    });

    test('legacy payload without order/archived/expenseSaved is tolerated', () {
      final task = TaskAdapter().read(
        _PlaybackReader(_legacyEvents(includeLegacyDefaults: false)),
      );

      expect(task.order, 0);
      expect(task.archived, isFalse);
      expect(task.expenseSaved, isFalse);
      expect(task.updatedAt, _created);
    });

    test('adapter writes 27 fields at stable indices 0-26', () {
      final writer = _RecordingWriter();
      TaskAdapter().write(writer, _fullyPopulatedTask());

      final events = writer.events;
      expect(events.first, 27);

      final written = <int, Object?>{};
      for (var i = 1; i < events.length; i += 2) {
        written[events[i] as int] = events[i + 1];
      }

      expect(written.keys.toSet(), List<int>.generate(27, (i) => i).toSet());
      expect(written[0], 'task-1');
      expect(written[11], 7);
      expect(written[16], isTrue);
      expect(written[19], isTrue);
      expect(written[20], 'list-1');
      expect(written[21], 'in_progress');
      expect(written[22], ['urgent', 'study']);
      expect(written[23], _updatedAt);
      expect(written[24], 'series-1');
      expect(written[25], ['task-0', 'task-2']);
      expect(written[26], 'template-1');
    });

    test('new fields survive an adapter write/read round trip', () {
      final task = _fullyPopulatedTask();
      final writer = _RecordingWriter();
      TaskAdapter().write(writer, task);

      final restored = TaskAdapter().read(_PlaybackReader(writer.events));

      expect(restored.listId, 'list-1');
      expect(restored.status, 'in_progress');
      expect(restored.tags, ['urgent', 'study']);
      expect(restored.updatedAt, _updatedAt);
      expect(restored.seriesId, 'series-1');
      expect(restored.dependencyIds, ['task-0', 'task-2']);
      expect(restored.templateId, 'template-1');
    });
  });

  group('TaskSnapshot compatibility', () {
    test('old snapshot without Taskflow keys restores old data', () {
      final restored = TaskSnapshot.fromMap(<String, dynamic>{
        'id': 'legacy-snapshot',
        'title': 'পুরোনো ব্যাকআপ',
        'priority': 2,
        'createdAt': _created.toIso8601String(),
        'isCompleted': true,
        'category': 'Study',
        'order': 4,
        'items': [
          {'name': 'ডাল', 'qty': 1},
        ],
        'archived': true,
        'expenseSaved': true,
      });

      expect(restored.id, 'legacy-snapshot');
      expect(restored.title, 'পুরোনো ব্যাকআপ');
      expect(restored.priority, 2);
      expect(restored.createdAt, _created);
      expect(restored.isCompleted, isTrue);
      expect(restored.order, 4);
      expect(restored.items, [
        {'name': 'ডাল', 'qty': 1},
      ]);
      expect(restored.archived, isTrue);
      expect(restored.expenseSaved, isTrue);
      expect(restored.updatedAt, _created);
      expect(restored.listId, isNull);
    });

    test('new Taskflow fields round-trip through a snapshot', () {
      final task = _fullyPopulatedTask();
      final restored = TaskSnapshot.fromMap(TaskSnapshot.toMap(task));

      expect(restored.listId, task.listId);
      expect(restored.status, task.status);
      expect(restored.tags, task.tags);
      expect(restored.updatedAt, task.updatedAt);
      expect(restored.seriesId, task.seriesId);
      expect(restored.dependencyIds, task.dependencyIds);
      expect(restored.templateId, task.templateId);
      expect(restored.title, task.title);
      expect(restored.items, task.items);
    });

    test('malformed Taskflow values degrade safely', () {
      final restored = TaskSnapshot.fromMap(<String, dynamic>{
        'id': 'bad-snapshot',
        'title': 'x',
        'tags': 'not-a-list',
        'dependencyIds': <String, dynamic>{},
        'updatedAt': 'not-a-date',
      });

      expect(restored.tags, isNull);
      expect(restored.dependencyIds, isNull);
      expect(restored.updatedAt, restored.createdAt);
    });
  });

  group('Task Hive persistence', () {
    final harness = TaskManagerTestHarness();

    setUp(harness.setUp);
    tearDown(harness.tearDown);

    test('new fields survive a real Hive write/read', () async {
      await harness.tasks.add(_fullyPopulatedTask());

      final stored = harness.tasks.values.single;
      expect(stored.id, 'task-1');
      expect(stored.order, 7);
      expect(stored.archived, isTrue);
      expect(stored.expenseSaved, isTrue);
      expect(stored.listId, 'list-1');
      expect(stored.status, 'in_progress');
      expect(stored.tags, ['urgent', 'study']);
      expect(stored.updatedAt, _updatedAt);
      expect(stored.seriesId, 'series-1');
      expect(stored.dependencyIds, ['task-0', 'task-2']);
      expect(stored.templateId, 'template-1');
      expect(stored.recurrence, {
        'unit': 'weekly',
        'interval': 2,
        'weekdays': [1, 3],
      });
    });
  });
}

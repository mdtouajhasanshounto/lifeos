import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/conflict/merge_rules.dart';

import '_conflict_fixtures.dart';

MergeSuccess expectSuccess(MergeResult result) {
  expect(result, isA<MergeSuccess>(), reason: result.toString());
  return result as MergeSuccess;
}

MergeFailure expectFailure(MergeResult result) {
  expect(result, isA<MergeFailure>(), reason: result.toString());
  return result as MergeFailure;
}

void main() {
  group('threeWayScalar', () {
    test('local unchanged takes remote and remote unchanged takes local', () {
      final toRemote = ThreeWayScalarRule.merge(
        field: 'favorite',
        base: false,
        local: false,
        remote: true,
        baseAvailable: true,
      );
      expect(expectSuccess(toRemote).value, isTrue);

      final toLocal = ThreeWayScalarRule.merge(
        field: 'favorite',
        base: true,
        local: false,
        remote: true,
        baseAvailable: true,
      );
      expect(expectSuccess(toLocal).value, isFalse);
    });

    test('true/false race is a conflict, not OR (MR-03, MR-04)', () {
      for (final field in <String>['favorite', 'archived']) {
        final result = ThreeWayScalarRule.merge(
          field: field,
          base: null,
          local: true,
          remote: false,
          baseAvailable: true,
        );
        expect(expectFailure(result).reason, 'same_field_changed_differently');
      }
    });

    test('absent base is never auto-merged', () {
      final result = ThreeWayScalarRule.merge(
        field: 'rating',
        base: 3,
        local: 4,
        remote: 5,
        baseAvailable: false,
      );
      expect(expectFailure(result).reason, 'base_missing');
    });
  });

  group('eventState', () {
    test('completion on one side wins when peer is unchanged (MR-01)', () {
      final base = const EventState(isCompleted: false);
      final local = EventState(
        isCompleted: true,
        completedAt: '2026-11-30T09:00:00Z',
        events: const <CompletionEvent>[
          CompletionEvent(
            id: 'e-complete',
            type: CompletionEvent.complete,
            at: '2026-11-30T09:00:00Z',
          ),
        ],
      );
      final result = EventStateRule.merge(
        field: 'isCompleted',
        base: base,
        local: local,
        remote: base,
        baseAvailable: true,
        at: '2026-11-30T09:40:00Z',
        deviceTag: 'A',
      );
      final merged = expectSuccess(result).value as Map<String, Object?>;
      expect(merged['isCompleted'], isTrue);
      expect(merged['completedAt'], '2026-11-30T09:00:00Z');
    });

    test('uncompletion is preserved and cleared timestamp is journaled', () {
      final complete = CompletionEvent(
        id: 'e0',
        type: CompletionEvent.complete,
        at: '2026-11-29T09:00:00Z',
      );
      final base = EventState(
        isCompleted: true,
        completedAt: '2026-11-29T09:00:00Z',
        events: <CompletionEvent>[complete],
      );
      final local = EventState(
        isCompleted: false,
        events: <CompletionEvent>[
          complete,
          const CompletionEvent(
            id: 'e-uncomplete',
            type: CompletionEvent.uncomplete,
            at: '2026-11-30T09:00:00Z',
          ),
        ],
      );
      final result = EventStateRule.merge(
        field: 'isCompleted',
        base: base,
        local: local,
        remote: base,
        baseAvailable: true,
        at: '2026-11-30T09:40:00Z',
        deviceTag: 'A',
      );
      final success = expectSuccess(result);
      final value = success.value as Map<String, Object?>;
      expect(value['isCompleted'], isFalse);
      expect(value.containsKey('completedAt'), isFalse);
      expect(
        (value['completionEvents'] as List).map((e) => e['type']),
        contains(CompletionEvent.uncomplete),
      );
    });

    test('uncomplete vs re-complete is a race (MR-02)', () {
      final complete0 = CompletionEvent(
        id: 'e0',
        type: CompletionEvent.complete,
        at: '2026-11-29T09:00:00Z',
      );
      final base = EventState(
        isCompleted: true,
        completedAt: '2026-11-29T09:00:00Z',
        events: <CompletionEvent>[complete0],
      );
      final local = EventState(
        isCompleted: false,
        events: <CompletionEvent>[
          complete0,
          const CompletionEvent(
            id: 'e-uncomplete',
            type: CompletionEvent.uncomplete,
            at: '2026-11-30T09:00:00Z',
          ),
        ],
      );
      final remote = EventState(
        isCompleted: true,
        completedAt: '2026-11-30T09:20:00Z',
        events: <CompletionEvent>[
          complete0,
          const CompletionEvent(
            id: 'e-recomplete',
            type: CompletionEvent.complete,
            at: '2026-11-30T09:20:00Z',
          ),
        ],
      );
      final result = EventStateRule.merge(
        field: 'isCompleted',
        base: base,
        local: local,
        remote: remote,
        baseAvailable: true,
        at: '2026-11-30T09:40:00Z',
        deviceTag: 'A',
      );
      final failure = expectFailure(result);
      expect(failure.reason, 'completion_state_race');
      expect(failure.evidence, hasLength(2));
    });

    test('same event id with different payload is rejected', () {
      final result = EventStateRule.merge(
        field: 'isCompleted',
        base: const EventState(isCompleted: false),
        local: EventState(
          isCompleted: true,
          events: const <CompletionEvent>[
            CompletionEvent(id: 'e1', type: CompletionEvent.complete, at: 't1'),
          ],
        ),
        remote: EventState(
          isCompleted: true,
          events: const <CompletionEvent>[
            CompletionEvent(id: 'e1', type: CompletionEvent.complete, at: 't2'),
          ],
        ),
        baseAvailable: true,
        at: 't3',
        deviceTag: 'A',
      );
      expect(expectFailure(result).reason, 'completion_event_id_reused');
    });
  });

  group('threeWaySet', () {
    test('concurrent additions union (CF-03)', () {
      final result = ThreeWaySetRule.merge(
        field: 'tags',
        base: const <String>{'a'},
        local: const <String>{'a', 'x'},
        remote: const <String>{'a', 'y'},
        at: '2026-11-30T09:40:00Z',
        deviceTag: 'A',
      );
      expect(expectSuccess(result).value, <String>['a', 'x', 'y']);
    });

    test('one-sided removal wins and records an event (CF-04, MR-06)', () {
      for (final field in <String>['tags', 'completedDates']) {
        final result = ThreeWaySetRule.merge(
          field: field,
          base: const <String>{'a', 'b'},
          local: const <String>{'b'},
          remote: const <String>{'a', 'b'},
          at: '2026-11-30T09:40:00Z',
          deviceTag: 'A',
        );
        final success = expectSuccess(result);
        expect(success.value, <String>['b']);
        expect(success.removals, hasLength(1));
        expect(success.removals.first.value, 'a');
      }
    });

    test('add vs remove on the same element never silently unions (MR-05)', () {
      final result = ThreeWaySetRule.merge(
        field: 'tags',
        base: const <String>{'x'},
        local: const <String>{'y'},
        remote: const <String>{'x', 'y'},
        at: '2026-11-30T09:40:00Z',
        deviceTag: 'A',
      );
      final success = expectSuccess(result);
      expect(success.value, <String>['y']);
      expect(success.removals.map((event) => event.value), contains('x'));
    });
  });

  group('sessionUnion', () {
    test(
      'startedAt collision with distinct ids keeps both sessions (MR-07)',
      () {
        final result = SessionUnionRule.merge(
          field: 'sessions',
          base: const <FocusSession>[],
          local: <FocusSession>[session('s1', 25, startedAt: 'same')],
          remote: <FocusSession>[session('s2', 5, startedAt: 'same')],
          legacyManualMinutes: 0,
        );
        final success = expectSuccess(result);
        expect((success.value as List).length, 2);
        expect(success.derived['totalMinutes'], 30);
      },
    );

    test('same id with different payload is a conflict (MR-08)', () {
      final result = SessionUnionRule.merge(
        field: 'sessions',
        base: const <FocusSession>[],
        local: <FocusSession>[session('s1', 30)],
        remote: <FocusSession>[session('s1', 40)],
        legacyManualMinutes: 0,
      );
      expect(expectFailure(result).reason, 'session_diverged');
    });

    test('minutes are derived from unique sessions, never MAX (MR-09)', () {
      final result = SessionUnionRule.merge(
        field: 'sessions',
        base: <FocusSession>[session('s1', 30)],
        local: <FocusSession>[session('s1', 30)],
        remote: <FocusSession>[session('s1', 30), session('s2', 10)],
        legacyManualMinutes: 0,
      );
      expect(expectSuccess(result).derived['totalMinutes'], 40);
    });

    test('legacy manual minutes are added once (MR-10)', () {
      final result = SessionUnionRule.merge(
        field: 'sessions',
        base: const <FocusSession>[],
        local: <FocusSession>[session('s1', 30)],
        remote: <FocusSession>[session('s1', 30), session('s2', 10)],
        legacyManualMinutes: 5,
      );
      expect(expectSuccess(result).derived['totalMinutes'], 45);
    });

    test('tombstones remove sessions without silent loss', () {
      final result = SessionUnionRule.merge(
        field: 'sessions',
        base: const <FocusSession>[],
        local: <FocusSession>[session('s1', 30)],
        remote: <FocusSession>[session('s1', 30), session('s2', 10)],
        legacyManualMinutes: 0,
        tombstones: const <SessionTombstone>[
          SessionTombstone(sessionId: 's2', deletedAt: '2026-11-30T09:40:00Z'),
        ],
      );
      final success = expectSuccess(result);
      expect((success.value as List).length, 1);
      expect(success.derived['totalMinutes'], 30);
    });

    test('negative totals clamp to zero', () {
      final result = SessionUnionRule.merge(
        field: 'sessions',
        base: const <FocusSession>[],
        local: const <FocusSession>[],
        remote: const <FocusSession>[],
        legacyManualMinutes: -99,
      );
      expect(expectSuccess(result).derived['totalMinutes'], 0);
    });
  });

  group('keyUnion', () {
    test('same key changed differently is a conflict (CF-12)', () {
      final result = KeyUnionRule.merge(
        field: 'settings',
        base: const <String, Object?>{'theme': 'dark'},
        local: const <String, Object?>{'theme': 'light'},
        remote: const <String, Object?>{'theme': 'blue'},
        baseAvailable: true,
        at: '2026-11-30T09:40:00Z',
        deviceTag: 'A',
      );
      expect(expectFailure(result).reason, 'same_key_changed_differently');
    });

    test('disjoint keys merge without overwriting', () {
      final result = KeyUnionRule.merge(
        field: 'settings',
        base: const <String, Object?>{},
        local: const <String, Object?>{'a': 1},
        remote: const <String, Object?>{'b': 2},
        baseAvailable: true,
        at: '2026-11-30T09:40:00Z',
        deviceTag: 'A',
      );
      expect(expectSuccess(result).value, <String, Object?>{'a': 1, 'b': 2});
    });
  });
}

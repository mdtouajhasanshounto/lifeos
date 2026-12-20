import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/habit.dart';
import 'package:lifeos/models/inbox_item.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/models/task.dart';

RecordOutcome encode(String box, Object key, Object raw) {
  final spec = ModuleRegistry.specOf(box);
  expect(spec, isNotNull, reason: '$box must be registered');
  return spec!.encoder(key, raw);
}

RecordDraft draft(String box, Object key, Object raw) {
  final outcome = encode(box, key, raw);
  expect(outcome, isA<RecordDraft>(), reason: '$box should encode $key');
  return outcome as RecordDraft;
}

RecordOutcome excluded(String box, Object key, Object raw) {
  final outcome = encode(box, key, raw);
  expect(
    outcome,
    isA<RecordExcluded>(),
    reason: '$box/$key should be excluded',
  );
  return outcome;
}

bool hasExclusion(RecordDraft value, String path) =>
    value.excluded.any((item) => item.path == path);

void main() {
  group('registry coverage', () {
    test('every syncable box is registered and accounted for', () {
      expect(ModuleRegistry.unregisteredSyncableBoxes, isEmpty);
      expect(
        ModuleRegistry.specs.map((spec) => spec.box).toSet(),
        SyncModules.syncableBoxes.toSet(),
      );
      expect(PrivacyPolicy.excludedBoxes, SyncModules.localOnly);
      expect(ModuleRegistry.deferredSpecs, isEmpty);
    });

    test('deferred boxes are never treated as exportable', () {
      for (final spec in ModuleRegistry.deferredSpecs) {
        expect(spec.isExportable, isFalse);
        expect(spec.deferredReason, isNotNull);
      }
    });
  });

  group('money module', () {
    test('typed expense exports allowlisted fields only', () {
      final value = draft(
        'expenses',
        0,
        Expense(
          id: 'e1',
          title: 'Bazar',
          amount: 250.5,
          category: 'food',
          date: DateTime.utc(2026, 11, 14, 9),
          isIncome: false,
          note: 'weekly',
        ),
      );
      expect(value.data['id'], 'e1');
      expect(value.data['amount'], 250.5);
      expect(value.data['date'], DateTime.utc(2026, 11, 14, 9));
      expect(value.updatedAt, '2026-11-14T09:00:00.000Z');
    });

    test('map record drops unknown and forbidden fields', () {
      final value = draft('shopping_list', 1, <String, Object?>{
        'id': 's1',
        'name': 'milk',
        'qty': 2,
        'unit': 'L',
        'futureField': 'nope',
        'path': '/tmp/leak',
      });
      expect(
        value.data.keys,
        containsAll(<String>['id', 'name', 'qty', 'unit']),
      );
      expect(value.data.containsKey('futureField'), isFalse);
      expect(value.data.containsKey('path'), isFalse);
      expect(hasExclusion(value, 'path'), isTrue);
    });

    test('aggregate settings drop unknown keys explicitly', () {
      expect(
        excluded('money_settings', 'unknown_setting', 1),
        isA<RecordExcluded>(),
      );
      final value = draft('money_settings', 'budgets', {'food': 100.0});
      expect(value.data['key'], 'budgets');
      expect(value.data['value'], {'food': 100.0});
    });
  });

  group('tasks module', () {
    test('typed task keeps allowlisted fields and parent link', () {
      final value = draft(
        'tasks',
        0,
        Task(
          id: 't1',
          title: 'Plan',
          description: 'details',
          createdAt: DateTime.utc(2026, 1, 1),
          parentId: 'p1',
          items: [
            {'name': 'milk', 'qty': 1.0},
          ],
          location: 'বাসা',
        ),
      );
      expect(value.data['id'], 't1');
      expect(value.data['parentId'], 'p1');
      expect(value.data['items'], isA<List<Object?>>());
      expect(value.links['parentId'], 'p1');
    });

    test('map task drops unknown fields (PRV-07)', () {
      final value = draft('tasks', 0, <String, Object?>{
        'id': 't2',
        'title': 'New',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'brandNewField': true,
      });
      expect(value.data.containsKey('brandNewField'), isFalse);
    });

    test('task profile drops local attachment paths', () {
      final value = draft('task_profiles', 't1', <String, Object?>{
        'taskId': 't1',
        'tags': ['a'],
        'attachments': [
          {'name': 'doc.pdf', 'path': '/data/user/doc.pdf', 'kind': 'file'},
        ],
      });
      expect(value.data.containsKey('attachments'), isFalse);
      expect(value.data['tags'], ['a']);
      expect(hasExclusion(value, 'attachments'), isTrue);
    });

    test('task cover drops the local image path', () {
      final value = draft('task_covers', 't1', <String, Object?>{
        'taskId': 't1',
        'mode': 'custom',
        'imagePath': '/data/user/cover.jpg',
        'styleKey': 'minimal',
      });
      expect(value.data.containsKey('imagePath'), isFalse);
      expect(value.data['styleKey'], 'minimal');
      expect(hasExclusion(value, 'imagePath'), isTrue);
    });

    test('task versions decode the double-encoded JSON string', () {
      final encoded = jsonEncode([
        {
          'at': '2026-02-02T10:00:00.000Z',
          'data': {'id': 't1', 'title': 'before'},
        },
      ]);
      final value = draft('task_versions', 't1', encoded);
      expect(value.data['taskId'], 't1');
      final versions = value.data['versions'] as List<Object?>;
      expect(versions, hasLength(1));
      expect(value.updatedAt, '2026-02-02T10:00:00.000Z');
    });

    test('task trash scrubs nested profile/cover paths', () {
      final value = draft('task_trash', 'trash1', <String, Object?>{
        'id': 'trash1',
        'deletedAt': '2026-03-03T00:00:00.000Z',
        'schema': 1,
        'tasks': [
          {'id': 't1', 'title': 'gone'},
        ],
        'profiles': [
          {
            'taskId': 't1',
            'attachments': [
              {'path': '/secret'},
            ],
          },
        ],
        'covers': [
          {'taskId': 't1', 'imagePath': '/secret.jpg'},
        ],
      });
      final profiles = value.data['profiles'] as List<Object?>;
      final covers = value.data['covers'] as List<Object?>;
      expect((profiles.first as Map).containsKey('attachments'), isFalse);
      expect((covers.first as Map).containsKey('imagePath'), isFalse);
      expect(hasExclusion(value, 'profiles[0].attachments'), isTrue);
      expect(hasExclusion(value, 'covers[0].imagePath'), isTrue);
    });
  });

  group('notes module', () {
    test('typed note exports content and tags', () {
      final value = draft(
        'notes',
        0,
        Note(
          id: 'n1',
          title: 'Title',
          content: 'Body 🙂',
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 2),
          tags: const ['a'],
        ),
      );
      expect(value.data['content'], 'Body 🙂');
      expect(value.data['tags'], ['a']);
      expect(value.updatedAt, '2026-01-02T00:00:00.000Z');
    });

    test('note_meta excludes the vault PIN', () {
      final value = draft('note_meta', 'n1', <String, Object?>{
        'tags': ['a'],
        'private': true,
        '_vault': {'pin': 'deadbeef'},
      });
      expect(value.data, {
        'tags': ['a'],
        'private': true,
      });
      expect(hasExclusion(value, '_vault'), isTrue);
      expect(PrivacyPolicy.firstForbiddenPath(value.data), isNull);
    });

    test('notes_versions keeps the version stack', () {
      final value = draft('notes_versions', 'n1', [
        {'title': 'old', 'content': 'v1', 'at': '2026-01-01T00:00:00.000Z'},
      ]);
      expect(value.data['noteId'], 'n1');
      expect((value.data['versions'] as List).length, 1);
    });

    test('clipboard-derived ai_trees are excluded', () {
      final outcome = excluded('ai_trees', 'c_123', <String, Object?>{
        'title': 'clip',
      });
      expect(
        (outcome as RecordExcluded).reason,
        PrivacyPolicy.reasonClipboardTree,
      );
    });

    test('notes_media metadata serializes without the local path', () {
      final spec = ModuleRegistry.specOf('notes_media');
      expect(spec, isNotNull);
      expect(spec!.isExportable, isTrue);
      final value = draft('notes_media', 'n1', <Object?>[
        <String, Object?>{
          'type': 'voice',
          'path': '/data/user/0/app/voice.m4a',
          'sha256': 'a' * 64,
        },
      ]);
      expect(value.data['noteId'], 'n1');
      final items = value.data['items'] as List;
      final item = items.single as Map;
      expect(item['type'], 'voice');
      expect(item['name'], 'voice.m4a');
      expect(item['sha256'], 'a' * 64);
      expect(item.containsKey('path'), isFalse);
    });
  });

  group('habits module', () {
    test('completed dates are exported as UTC ISO strings', () {
      final value = draft(
        'habits',
        0,
        Habit(
          id: 'h1',
          name: 'Walk',
          icon: '🚶',
          completedDates: [DateTime.parse('2026-05-01T18:00:00+06:00')],
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      );
      expect(value.data['completedDates'], ['2026-05-01T12:00:00.000Z']);
    });
  });

  group('inbox module', () {
    test('unprocessed items are never exported', () {
      final outcome = excluded(
        'inbox',
        0,
        InboxItem(
          id: 'i1',
          text: 'draft',
          receivedAt: DateTime.utc(2026, 1, 1),
          processed: false,
        ),
      );
      expect(
        (outcome as RecordExcluded).reason,
        PrivacyPolicy.reasonUnprocessedInbox,
      );
    });

    test('processed items are exported without the local path', () {
      final value = draft(
        'inbox',
        0,
        InboxItem(
          id: 'i2',
          path: '/data/user/photo.jpg',
          text: 'saved',
          receivedAt: DateTime.utc(2026, 1, 1),
          processed: true,
        ),
      );
      expect(value.data.containsKey('path'), isFalse);
      expect(value.data['processed'], isTrue);
      expect(hasExclusion(value, 'path'), isTrue);
    });
  });

  group('deen module', () {
    test('precise location fields are excluded', () {
      for (final key in <String>['lat', 'lng', 'location_name']) {
        final outcome = excluded('deen_settings', key, 23.8);
        expect(
          (outcome as RecordExcluded).reason,
          key == 'location_name'
              ? PrivacyPolicy.reasonLocationName
              : PrivacyPolicy.reasonPreciseLocation,
        );
      }
    });

    test('method and calculation settings are exported', () {
      final value = draft('deen_settings', 'method', 'karachi');
      expect(value.data, {'key': 'method', 'value': 'karachi'});
    });

    test('salah log keeps the calendar date as a key', () {
      final value = draft('salah_log', '2026-11-14', <String, Object?>{
        'fajr': {'mode': 'jamaat', 'ts': '2026-11-14T05:10:00.000Z'},
      });
      expect(value.data['date'], '2026-11-14');
      expect((value.data['prayers'] as Map).containsKey('fajr'), isTrue);
    });

    test('memorization is keyed by its stable item id', () {
      final value = draft('memorization', 'surah_1', <String, Object?>{
        'level': 2,
        'nextReview': '2026-11-15T00:00:00.000Z',
        'streak': 3,
        'wrong': 1,
        'lastReview': '2026-11-14T00:00:00.000Z',
        'unknownField': true,
      });
      expect(value.data['itemId'], 'surah_1');
      expect(value.data.containsKey('unknownField'), isFalse);
      expect(value.links['parentId'], 'surah_1');
    });
  });

  group('collections module', () {
    test('item drops cover path and design image paths', () {
      final value = draft('collection_items', 'c1', <String, Object?>{
        'id': 'c1',
        'title': 'Book',
        'coverImagePath': '/data/cover.jpg',
        'cardDesign': {
          'id': 'd1',
          'backgroundImagePath': '/data/bg.jpg',
          'layers': [
            {'id': 'l1', 'imagePath': '/data/layer.png', 'text': 'hi'},
          ],
        },
      });
      expect(value.data.containsKey('coverImagePath'), isFalse);
      final design = value.data['cardDesign'] as Map;
      expect(design.containsKey('backgroundImagePath'), isFalse);
      final layer = (design['layers'] as List).first as Map;
      expect(layer.containsKey('imagePath'), isFalse);
      expect(hasExclusion(value, 'coverImagePath'), isTrue);
      expect(hasExclusion(value, 'cardDesign.backgroundImagePath'), isTrue);
      expect(hasExclusion(value, 'cardDesign.layers[0].imagePath'), isTrue);
    });

    test('metadata URL query secrets are redacted', () {
      final value = draft('collection_items', 'c2', <String, Object?>{
        'id': 'c2',
        'metadata': {
          'homepage_url': 'https://example.test/x?token=secret&id=4',
          'pages': 120,
        },
      });
      final metadata = value.data['metadata'] as Map;
      expect(metadata['homepage_url'], 'https://example.test/x?id=4');
      expect(metadata['pages'], 120);
      expect(hasExclusion(value, 'metadata.homepage_url'), isTrue);
    });

    test('collection_meta only exports the schema version', () {
      expect(excluded('collection_meta', 'other', 'x'), isA<RecordExcluded>());
      final value = draft('collection_meta', 'schema_version', 1);
      expect(value.data, {'key': 'schema_version', 'value': 1});
    });
  });

  group('taskflow entities', () {
    test('typed task exports new fields and reference links', () {
      final value = draft(
        'tasks',
        0,
        Task(
          id: 't1',
          title: 'Plan',
          createdAt: DateTime.utc(2026, 1, 1),
          listId: 'list-1',
          status: 'in_progress',
          tags: const ['a', 'b'],
          updatedAt: DateTime.utc(2026, 1, 2),
          seriesId: 'series-1',
          dependencyIds: const ['t0', 't2'],
          templateId: 'template-1',
        ),
      );

      expect(value.data['listId'], 'list-1');
      expect(value.data['status'], 'in_progress');
      expect(value.data['tags'], ['a', 'b']);
      expect(value.data['updatedAt'], DateTime.utc(2026, 1, 2));
      expect(value.data['seriesId'], 'series-1');
      expect(value.data['dependencyIds'], ['t0', 't2']);
      expect(value.data['templateId'], 'template-1');
      expect(value.links['listId'], 'list-1');
      expect(value.links['seriesId'], 'series-1');
      expect(value.links['dependencyIds'], ['t0', 't2']);
      expect(value.links['templateId'], 'template-1');
    });

    test('map task keeps new allowlisted fields and drops unknown ones', () {
      final value = draft('tasks', 0, <String, Object?>{
        'id': 't2',
        'title': 'New',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'listId': 'list-2',
        'status': 'todo',
        'tags': ['x'],
        'updatedAt': '2026-01-02T00:00:00.000Z',
        'seriesId': 'series-2',
        'dependencyIds': ['t1'],
        'templateId': 'template-2',
        'futureField': 'nope',
      });

      expect(value.data['listId'], 'list-2');
      expect(value.data['status'], 'todo');
      expect(value.data['tags'], ['x']);
      expect(value.data['updatedAt'], '2026-01-02T00:00:00.000Z');
      expect(value.data['dependencyIds'], ['t1']);
      expect(value.data['templateId'], 'template-2');
      expect(value.data.containsKey('futureField'), isFalse);
      expect(value.links['dependencyIds'], ['t1']);
    });

    test('new entity maps export only their closed allowlists', () {
      final list = draft('task_lists', 'l1', <String, Object?>{
        'id': 'l1',
        'name': 'Work',
        'description': 'd',
        'parentListId': 'l0',
        'order': 2,
        'archived': false,
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-02T00:00:00.000Z',
        'schema': 1,
        'futureField': true,
      });
      final goal = draft('goals', 'g1', <String, Object?>{
        'id': 'g1',
        'title': 'Health',
        'description': 'd',
        'parentGoalId': 'g0',
        'status': 'active',
        'targetDate': '2026-06-01T00:00:00.000Z',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-02T00:00:00.000Z',
        'schema': 1,
        'futureField': true,
      });
      final project = draft('projects', 'p1', <String, Object?>{
        'id': 'p1',
        'name': 'Taskflow',
        'goalId': 'g1',
        'status': 'active',
        'startAt': '2026-01-01T00:00:00.000Z',
        'targetDate': '2026-06-01T00:00:00.000Z',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-02T00:00:00.000Z',
        'schema': 1,
        'futureField': true,
      });
      final focus = draft('focus_sessions', 'f1', <String, Object?>{
        'id': 'f1',
        'taskId': 't1',
        'startedAt': '2026-01-01T00:00:00.000Z',
        'endedAt': '2026-01-01T00:25:00.000Z',
        'minutes': 25,
        'mode': 'focus',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-01T00:25:00.000Z',
        'schema': 1,
        'futureField': true,
      });
      final activity = draft('activity_events', 'a1', <String, Object?>{
        'id': 'a1',
        'taskId': 't1',
        'at': '2026-01-01T00:00:00.000Z',
        'action': 'completed',
        'detail': 'done',
        'actor': 'user',
        'schema': 1,
        'futureField': true,
      });
      final reminder = draft('reminder_records', 'r1', <String, Object?>{
        'id': 'r1',
        'taskId': 't1',
        'scheduledAt': '2026-01-01T09:00:00.000Z',
        'status': 'pending',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-01T00:00:00.000Z',
        'schema': 1,
        'futureField': true,
      });

      expect(list.data.containsKey('futureField'), isFalse);
      expect(list.links['parentListId'], 'l0');
      expect(goal.data.containsKey('futureField'), isFalse);
      expect(goal.links['parentGoalId'], 'g0');
      expect(project.data.containsKey('futureField'), isFalse);
      expect(project.links['goalId'], 'g1');
      expect(focus.data.containsKey('futureField'), isFalse);
      expect(focus.links['taskId'], 't1');
      expect(activity.data.containsKey('futureField'), isFalse);
      expect(activity.links['taskId'], 't1');
      expect(reminder.data.containsKey('futureField'), isFalse);
      expect(reminder.links['taskId'], 't1');
    });

    test('ai plan preview is deferred instead of synced', () {
      final value = draft('ai_plan_drafts', 'd1', <String, Object?>{
        'id': 'd1',
        'taskId': 't1',
        'source': 'ai',
        'status': 'draft',
        'summary': 'draft',
        'preview': {
          'steps': ['one'],
          'apiKey': 'secret',
          'path': '/data/user/plan.json',
        },
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-02T00:00:00.000Z',
        'schema': 1,
      });

      expect(value.data.containsKey('preview'), isFalse);
      expect(value.data['summary'], 'draft');
      expect(
        value.excluded.any(
          (item) =>
              item.path == 'preview' &&
              item.reason == PrivacyPolicy.reasonAIPreview,
        ),
        isTrue,
      );
      expect(PrivacyPolicy.firstForbiddenPath(value.data), isNull);
    });

    test('entity payloads drop local paths and secrets', () {
      final boxes = <String>[
        'task_lists',
        'goals',
        'projects',
        'focus_sessions',
        'activity_events',
        'ai_plan_drafts',
        'reminder_records',
      ];

      for (final box in boxes) {
        final value = draft(box, 'id-1', <String, Object?>{
          'id': 'id-1',
          'name': 'safe',
          'title': 'safe',
          'createdAt': '2026-01-01T00:00:00.000Z',
          'updatedAt': '2026-01-02T00:00:00.000Z',
          'imagePath': '/data/user/image.jpg',
          'attachments': [
            {'path': '/data/user/doc.pdf'},
          ],
          'apiKey': 'secret-key',
          'token': 'secret-token',
          'passphrase': 'secret-passphrase',
        });

        expect(value.data.containsKey('imagePath'), isFalse);
        expect(value.data.containsKey('attachments'), isFalse);
        expect(value.data.containsKey('apiKey'), isFalse);
        expect(value.data.containsKey('token'), isFalse);
        expect(value.data.containsKey('passphrase'), isFalse);
        expect(PrivacyPolicy.firstForbiddenPath(value.data), isNull);
      }
    });

    test('new boxes are registered under the existing tasks module', () {
      final boxes = <String>[
        'task_lists',
        'goals',
        'projects',
        'focus_sessions',
        'activity_events',
        'ai_plan_drafts',
        'reminder_records',
      ];

      for (final box in boxes) {
        expect(SyncModules.boxModules[box], 'tasks');
        expect(SyncModules.syncableBoxes, contains(box));
        expect(ModuleRegistry.specOf(box)?.module, 'tasks');
      }
    });
  });

  group('settings module', () {
    test('clipboard text is excluded', () {
      final outcome = excluded('settings', 'last_clipboard_text', 'secret');
      expect((outcome as RecordExcluded).reason, PrivacyPolicy.reasonClipboard);
    });

    test('theme preference is exported', () {
      final value = draft('settings', 'theme_index', 2);
      expect(value.data, {'key': 'theme_index', 'value': 2});
    });

    test('unknown settings keys are reported, not guessed', () {
      expect(excluded('settings', 'mystery', true), isA<RecordExcluded>());
    });
  });
}

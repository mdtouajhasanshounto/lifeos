import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/models/task_category.dart';
import 'package:lifeos/features/task_manager/models/task_cover_config.dart';
import 'package:lifeos/features/task_manager/services/task_cover_service.dart';
import 'package:lifeos/models/task.dart';

void main() {
  Task task({
    String id = 't1',
    String title = 'English Grammar',
    String? category = 'Study',
  }) {
    return Task(
      id: id,
      title: title,
      createdAt: DateTime(2026, 1, 1),
      category: category,
    );
  }

  group('deterministic auto cover', () {
    test('same title + category always resolves to the same style', () {
      final first = TaskCoverService.styleFor(task(), null);
      final second = TaskCoverService.styleFor(task(), null);
      final withBlankConfig = TaskCoverService.styleFor(
        task(),
        TaskCoverConfig.blank('t1'),
      );

      expect(first.key, second.key);
      expect(first.key, withBlankConfig.key);
    });

    test(
      'different titles may pick different art but stay in the catalogue',
      () {
        final styles = TaskCoverService.stylesFor(task());
        final keys = styles.map((e) => e.key).toSet();

        final cover = TaskCoverService.styleFor(
          task(title: 'আলাদা একটা কাজ'),
          null,
        );

        expect(keys, contains(cover.key));
        expect(styles, hasLength(7));
      },
    );

    test('category art is used when the title has no keyword', () {
      final coverTask = task(title: 'ZZZ', category: 'Exercise');
      expect(TaskCoverService.iconKeyFor(coverTask), 'fitness');
      expect(TaskCoverService.stylesFor(coverTask).first.iconKey, 'fitness');
    });

    test('title keyword art overrides category art', () {
      final coverTask = task(title: 'Quran Reading', category: 'Work');
      expect(TaskCoverService.iconKeyFor(coverTask), 'deen');
    });

    test('custom category keeps its own name and generic art', () {
      final coverTask = task(title: 'ZZZ', category: 'গবেষণা');
      final spec = TaskCategoryCatalog.resolve('গবেষণা');
      expect(spec.label, 'গবেষণা');
      expect(TaskCoverService.iconKeyFor(coverTask), spec.iconKey);
    });
  });

  group('saved cover config', () {
    test('a saved style wins over automatic selection', () {
      final coverTask = task();
      final styles = TaskCoverService.stylesFor(coverTask);
      final desired = styles.last;
      final config = TaskCoverConfig(
        taskId: coverTask.id,
        mode: TaskCoverConfig.modeStyle,
        styleKey: desired.key,
      );

      final resolved = TaskCoverService.styleFor(coverTask, config);
      expect(resolved.key, desired.key);
    });

    test('unknown saved key degrades to auto instead of an empty cover', () {
      final coverTask = task();
      final auto = TaskCoverService.styleFor(coverTask, null);

      final resolved = TaskCoverService.styleFor(
        coverTask,
        TaskCoverConfig(
          taskId: coverTask.id,
          mode: TaskCoverConfig.modeStyle,
          styleKey: 'missing:99',
        ),
      );

      expect(resolved.key, auto.key);
    });

    test('custom image mode never overwrites the stored configuration', () {
      final coverTask = task();
      final config = TaskCoverConfig(
        taskId: coverTask.id,
        mode: TaskCoverConfig.modeCustom,
        imagePath: '/data/covers/custom.jpg',
      );

      // The custom file is rendered by the widget; the service only decides
      // fallback art and must not mutate the config.
      TaskCoverService.styleFor(coverTask, config);

      expect(config.mode, TaskCoverConfig.modeCustom);
      expect(config.imagePath, '/data/covers/custom.jpg');
      expect(config.hasCustomImage, isTrue);
    });

    test('cover config round-trips without touching task metadata', () {
      final config = TaskCoverConfig(
        taskId: 'stable-id',
        mode: TaskCoverConfig.modeStyle,
        styleKey: 'study:2',
      );
      final restored = TaskCoverConfig.fromMap(config.toMap());

      expect(restored.taskId, 'stable-id');
      expect(restored.mode, TaskCoverConfig.modeStyle);
      expect(restored.styleKey, 'study:2');
      expect(restored.imagePath, isNull);
    });
  });
}

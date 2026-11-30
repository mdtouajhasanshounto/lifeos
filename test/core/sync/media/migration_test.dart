import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/media/media_hasher.dart';
import 'package:lifeos/core/sync/media/media_index.dart';
import 'package:lifeos/core/sync/media/media_migrator.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_media_fakes.dart';

String join(String base, String child) =>
    '$base${Platform.pathSeparator}$child';

void main() {
  const hasher = MediaHasher();

  Future<String> shaOf(List<int> bytes) =>
      hasher.hashBytes(bytes).then((digest) => digest.sha256);

  MediaRefTarget target({
    required String refKey,
    required Object key,
    required String sha,
    required int bytes,
    String ext = 'jpg',
    MediaSourceKind sourceKind = MediaSourceKind.image,
  }) => MediaRefTarget(
    refKey: refKey,
    box: 'notes',
    key: key,
    pathField: 'imagePath',
    shaField: 'imageSha256',
    ext: ext,
    mime: 'image/jpeg',
    sourceKind: sourceKind,
    expectedSha: sha,
    bytes: bytes,
  );

  group('Phase 12 verified migration', () {
    test(
      'happy path publishes, revalidates, indexes and guards deletion',
      () async {
        final h = MigrationHarness();
        try {
          final bytes = utf8.encode('verified-media-bytes');
          final sha = await shaOf(bytes);
          final source = h.createSource(['cache', 'original.jpg'], bytes);
          h.refs.put('notes', 1, <String, Object?>{'imagePath': source});
          final item = target(
            refKey: 'note-1-image',
            key: 1,
            sha: sha,
            bytes: bytes.length,
          );

          final migrator = h.buildMigrator(
            isCachePath: (path) => path == source,
            hasOtherRefs: (_) async => false,
          );
          final report = await migrator.migrate(<MediaRefTarget>[item]);

          expect(report.enabled, isTrue);
          expect(report.ok, isTrue);
          expect(report.migrated, 1);
          expect(report.results.single.status, MediaMigrationStatus.migrated);
          expect(report.results.single.sha256, sha);

          final durable = MediaPaths.durablePath(h.root, sha: sha, ext: 'jpg');
          expect(h.refs.record('notes', 1)['imagePath'], durable);
          expect(h.refs.record('notes', 1)['imageSha256'], sha);

          final entry = h.index.bySha(sha);
          expect(entry, isNotNull);
          expect(entry!.refs, <String>{'note-1-image'});
          expect(entry.refCount, 1);
          expect(entry.remotePath, MediaPaths.remoteBlobPath(sha));
          expect(entry.uploadState, MediaUploadState.pending);

          final journalEntry = await h.journal.findByRef(item.refKey);
          expect(journalEntry?.state, MediaJournalState.committed);
          expect(journalEntry?.sha256, sha);
          expect(journalEntry?.ext, 'jpg');
          expect(
            jsonEncode(journalEntry!.toMap()),
            isNot(contains(h.base.path)),
          );

          expect(
            h.deleter.deletions.map((deletion) => deletion.kind),
            <MediaDeletionKind>[MediaDeletionKind.original],
          );
          expect(h.deleter.deletions.single.path, source);
          expect(await File(source).readAsBytes(), bytes);
          expect(await File(durable).readAsBytes(), bytes);
          expect(h.durableCount, 1);
          expect(jsonEncode(report.toMap()), isNot(contains(h.base.path)));
        } finally {
          await h.dispose();
        }
      },
    );

    test(
      'staged hash mismatch fails closed and preserves the source',
      () async {
        final h = MigrationHarness();
        try {
          final bytes = utf8.encode('mismatch-media-bytes');
          final sha = await shaOf(bytes);
          final source = h.createSource(['cache', 'mismatch.jpg'], bytes);
          h.refs.put('notes', 2, <String, Object?>{'imagePath': source});
          final item = target(
            refKey: 'note-2-image',
            key: 2,
            sha: sha,
            bytes: bytes.length,
          );

          final report = await h
              .buildMigrator(
                port: FaultyHashFilePort(corruptStagedCopy: true),
                isCachePath: (_) => true,
                hasOtherRefs: (_) async => false,
              )
              .migrate(<MediaRefTarget>[item]);

          expect(report.ok, isFalse);
          expect(report.failed, 1);
          expect(report.results.single.status, MediaMigrationStatus.failed);
          expect(report.issues.single.code, SyncErrorCodes.corruptRecord);
          expect(h.refs.record('notes', 2)['imagePath'], source);
          expect(h.index.length, 0);
          expect(
            (await h.journal.findByRef(item.refKey))?.state,
            MediaJournalState.failed,
          );
          expect(h.deleter.partCount, 1);
          expect(h.deleter.originalCount, 0);
          expect(await File(source).readAsBytes(), bytes);
          expect(h.durableCount, 0);
        } finally {
          await h.dispose();
        }
      },
    );

    test('crash after every step resumes idempotently', () async {
      for (final crashStep in MediaMigrationStep.values) {
        final h = MigrationHarness();
        try {
          final bytes = utf8.encode('crash-${crashStep.name}');
          final sha = await shaOf(bytes);
          final source = h.createSource(['cache', 'crash.jpg'], bytes);
          final key = 'crash-${crashStep.name}';
          h.refs.put('notes', key, <String, Object?>{'imagePath': source});
          final item = target(
            refKey: key,
            key: key,
            sha: sha,
            bytes: bytes.length,
          );

          final interrupted = h.buildMigrator(
            stepHook: (step, refKey, digest) async {
              if (step == crashStep) throw MediaInterruptedException(step);
            },
          );
          await expectLater(
            interrupted.migrate(<MediaRefTarget>[item]),
            throwsA(
              isA<MediaInterruptedException>().having(
                (error) => error.details?['step'],
                'step',
                crashStep.name,
              ),
            ),
          );

          final resumed = await h.buildMigrator().migrate(<MediaRefTarget>[
            item,
          ]);
          expect(resumed.ok, isTrue, reason: 'resume after ${crashStep.name}');
          expect(
            resumed.results.single.status,
            isIn(<MediaMigrationStatus>[
              MediaMigrationStatus.migrated,
              MediaMigrationStatus.alreadyMigrated,
            ]),
          );

          final durable = MediaPaths.durablePath(h.root, sha: sha, ext: 'jpg');
          expect(h.refs.record('notes', key)['imagePath'], durable);
          expect(h.refs.record('notes', key)['imageSha256'], sha);
          expect(
            (await h.journal.findByRef(item.refKey))?.state,
            MediaJournalState.committed,
          );
          expect(h.index.length, 1);
          expect(h.durableCount, 1);
          expect(await File(durable).readAsBytes(), bytes);
          expect(await File(source).readAsBytes(), bytes);
          expect(h.deleter.originalCount, 0);
        } finally {
          await h.dispose();
        }
      }
    });

    test(
      'disk-full probe aborts before staging and journals failure',
      () async {
        final h = MigrationHarness();
        try {
          final bytes = utf8.encode('disk-full-media-bytes');
          final sha = await shaOf(bytes);
          final source = h.createSource(['cache', 'diskfull.jpg'], bytes);
          h.refs.put('notes', 3, <String, Object?>{'imagePath': source});
          final item = target(
            refKey: 'note-3-image',
            key: 3,
            sha: sha,
            bytes: bytes.length,
          );

          final report = await h
              .buildMigrator(freeSpace: (_) async => 0)
              .migrate(<MediaRefTarget>[item]);

          expect(report.ok, isFalse);
          expect(report.failed, 1);
          expect(report.issues.single.code, SyncErrorCodes.payloadTooLarge);
          expect(
            (await h.journal.findByRef(item.refKey))?.state,
            MediaJournalState.failed,
          );
          expect(h.deleter.deletions, isEmpty);
          expect(h.index.length, 0);
          expect(h.durableCount, 0);
          expect(await File(source).readAsBytes(), bytes);
        } finally {
          await h.dispose();
        }
      },
    );

    test('duplicate content produces one durable file with two refs', () async {
      final h = MigrationHarness();
      try {
        final bytes = utf8.encode('duplicate-media-bytes');
        final sha = await shaOf(bytes);
        final sourceA = h.createSource(['cache', 'a.jpg'], bytes);
        final sourceB = h.createSource(['cache', 'b.jpg'], bytes);
        h.refs.put('notes', 'a', <String, Object?>{'imagePath': sourceA});
        h.refs.put('notes', 'b', <String, Object?>{'imagePath': sourceB});
        final items = <MediaRefTarget>[
          target(refKey: 'a', key: 'a', sha: sha, bytes: bytes.length),
          target(refKey: 'b', key: 'b', sha: sha, bytes: bytes.length),
        ];

        final report = await h
            .buildMigrator(
              isCachePath: (_) => true,
              hasOtherRefs: (_) async => false,
            )
            .migrate(items);

        expect(report.ok, isTrue);
        expect(report.migrated, 2);
        final durable = MediaPaths.durablePath(h.root, sha: sha, ext: 'jpg');
        expect(h.refs.record('notes', 'a')['imagePath'], durable);
        expect(h.refs.record('notes', 'b')['imagePath'], durable);
        final entry = h.index.bySha(sha);
        expect(entry, isNotNull);
        expect(entry!.refs, <String>{'a', 'b'});
        expect(entry.refCount, 2);
        expect(h.durableCount, 1);
        expect(h.deleter.partCount, 1);
        expect(h.deleter.originalCount, 2);
        expect(await File(sourceA).exists(), isTrue);
        expect(await File(sourceB).exists(), isTrue);
      } finally {
        await h.dispose();
      }
    });

    test('one hundred files migrate then rerun with no new work', () async {
      final h = MigrationHarness();
      try {
        final items = <MediaRefTarget>[];
        for (var i = 0; i < 100; i++) {
          final bytes = utf8.encode('payload-$i');
          final sha = await shaOf(bytes);
          final source = h.createSource(['cache', 'file-$i.jpg'], bytes);
          final key = 'key-$i';
          h.refs.put('notes', key, <String, Object?>{'imagePath': source});
          items.add(
            target(refKey: key, key: key, sha: sha, bytes: bytes.length),
          );
        }

        final first = await h.buildMigrator().migrate(items);
        expect(first.ok, isTrue);
        expect(first.migrated, 100);
        expect(h.index.length, 100);
        expect(h.durableCount, 100);
        final partsAfterFirst = h.deleter.partCount;

        final second = await h.buildMigrator().migrate(items);
        expect(second.ok, isTrue);
        expect(second.alreadyMigrated, 100);
        expect(second.migrated, 0);
        expect(h.index.length, 100);
        expect(h.durableCount, 100);
        expect(h.deleter.partCount, partsAfterFirst);
        expect(h.deleter.originalCount, 0);
      } finally {
        await h.dispose();
      }
    });

    test('disabled migrator reads and writes nothing', () async {
      final h = MigrationHarness();
      try {
        final bytes = Uint8List.fromList(utf8.encode('disabled-media-bytes'));
        final sha = await shaOf(bytes);
        final source = h.createSource(['cache', 'disabled.jpg'], bytes);
        h.refs.put('notes', 4, <String, Object?>{'imagePath': source});
        final item = target(
          refKey: 'note-4-image',
          key: 4,
          sha: sha,
          bytes: bytes.length,
        );

        final report = await h.buildMigrator(enabled: false).migrate(
          <MediaRefTarget>[item],
        );

        expect(report.enabled, isFalse);
        expect(report.results.single.status, MediaMigrationStatus.disabled);
        expect(h.index.length, 0);
        expect(h.deleter.deletions, isEmpty);
        expect(Directory(h.root).existsSync(), isFalse);
        expect(await File(source).readAsBytes(), bytes);
      } finally {
        await h.dispose();
      }
    });
  });
}

class MigrationHarness {
  MigrationHarness()
    : base = Directory.systemTemp.createTempSync('lifeos-media-migration-'),
      port = const IoMediaFilePort(),
      refs = FakeRefPort(),
      index = MediaIndex(),
      journal = InMemoryMediaJournal(),
      deleter = RecordingDeleter();

  final Directory base;
  final IoMediaFilePort port;
  final FakeRefPort refs;
  final MediaIndex index;
  final InMemoryMediaJournal journal;
  final RecordingDeleter deleter;

  String get root => join(base.path, 'lifeos_media');

  MediaMigrator buildMigrator({
    bool enabled = true,
    MediaFilePort? port,
    MediaFreeSpaceProbe? freeSpace,
    bool Function(String oldPath)? isCachePath,
    Future<bool> Function(String oldPath)? hasOtherRefs,
    MediaOpenProbe? openProbe,
    Future<void> Function(
      MediaMigrationStep step,
      String refKey,
      String sha256,
    )?
    stepHook,
  }) => MediaMigrator(
    root: root,
    files: port ?? this.port,
    refs: refs,
    index: index,
    journal: journal,
    delete: deleter.call,
    freeSpace: freeSpace,
    isCachePath: isCachePath,
    hasOtherRefs: hasOtherRefs,
    openProbe: openProbe,
    stepHook: stepHook,
    enabled: enabled,
  );

  String createSource(List<String> segments, List<int> bytes) {
    var path = base.path;
    for (final segment in segments) {
      path = join(path, segment);
    }
    final file = File(path);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
    return file.path;
  }

  int get durableCount {
    final directory = Directory(root);
    if (!directory.existsSync()) return 0;
    return directory.listSync().whereType<File>().length;
  }

  Future<void> dispose() async {
    if (await base.exists()) await base.delete(recursive: true);
  }
}

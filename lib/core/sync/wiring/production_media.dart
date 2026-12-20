/// Production media wiring: [MediaManager] enabled, backed by the GitHub
/// transport, with the local index persisted in the `sync_metadata` sidecar.
///
/// Flow per sync cycle:
/// 1. Scan `notes_media` for local files, hash them, register in the index
///    and stamp the sha back into the Hive entry (so the metadata record
///    that syncs carries the sha the other phone needs).
/// 2. Upload missing/chunked blobs + encrypted index shards.
/// 3. On download/restore, fetch the shas referenced by `notes_media`
///    metadata and rewrite each entry's path to this phone's durable path.
library;

import '../hive_box_access.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

import '../media/media_hasher.dart';
import '../media/media_index.dart';
import '../media/media_manager.dart';
import '../security/encryption_service.dart';
import '../sync_boxes.dart';
import '../sync_status.dart';
import '../transport/remote_transport.dart';
import 'passphrase_upload_key_gate.dart';

/// [MediaRemotePort] over the GitHub transport. Path→sha resolution uses
/// one recursive tree read, cached until the next publish.
class GitHubMediaRemotePort
    implements MediaRemotePort, MediaRemoteExistencePort {
  GitHubMediaRemotePort(this._transport);

  final RemoteTransport _transport;
  Map<String, String>? _pathToSha;

  Future<Map<String, String>> _tree() async {
    final cached = _pathToSha;
    if (cached != null) return cached;
    final ref = await _transport.readRef();
    final commit = await _transport.readCommit(ref.sha);
    final tree = await _transport.readTree(commit.treeSha);
    final map = <String, String>{
      for (final entry in tree.entries)
        if (entry.type == 'blob') entry.path: entry.sha,
    };
    _pathToSha = map;
    return map;
  }

  @override
  Future<List<MediaRemoteIndexBlob>> readIndex() async {
    final tree = await _tree();
    final blobs = <MediaRemoteIndexBlob>[];
    final paths =
        tree.keys
            .where(
              (path) =>
                  path.startsWith('lifeos/media/index/') &&
                  path.endsWith('.json.enc'),
            )
            .toList()
          ..sort();
    for (final path in paths) {
      final blob = await _transport.readBlob(tree[path]!);
      blobs.add(MediaRemoteIndexBlob(canonicalPath: path, bytes: blob.bytes));
    }
    return blobs;
  }

  @override
  Future<Uint8List?> readBlob(String remotePath) async {
    final tree = await _tree();
    final sha = tree[remotePath];
    if (sha == null) return null;
    final blob = await _transport.readBlob(sha);
    return blob.bytes;
  }

  @override
  Future<bool> exists(String remotePath) async =>
      (await _tree()).containsKey(remotePath);

  @override
  Future<void> publish(Iterable<MediaRemoteChange> changes) async {
    final list = changes.toList(growable: false);
    if (list.isEmpty) return;
    final ref = await _transport.readRef();
    final commit = await _transport.readCommit(ref.sha);
    await _transport.publish(
      RemotePublishRequest(
        message: 'LifeOS media backup',
        parentSha: ref.sha,
        baseTreeSha: commit.treeSha,
        changes: <RemoteChange>[
          for (final change in list)
            RemoteChange.blob(path: change.path, bytes: change.bytes),
        ],
      ),
    );
    _pathToSha = null; // tree moved; re-read on next access
  }
}

const String _mediaIndexMetaKey = 'media_index_local_v1';

String _mimeFor(String ext, String type) => switch (ext) {
  'jpg' || 'jpeg' => 'image/jpeg',
  'png' => 'image/png',
  'webp' => 'image/webp',
  'gif' => 'image/gif',
  'mp4' => 'video/mp4',
  'mov' => 'video/quicktime',
  'm4a' => 'audio/mp4',
  'mp3' => 'audio/mpeg',
  'aac' => 'audio/aac',
  'wav' => 'audio/wav',
  'ogg' => 'audio/ogg',
  _ => switch (type) {
    'image' => 'image/jpeg',
    'video' => 'video/mp4',
    'voice' || 'audio' => 'audio/mp4',
    _ => 'application/octet-stream',
  },
};

MediaSourceKind _kindFor(String type) => switch (type) {
  'image' => MediaSourceKind.image,
  'video' => MediaSourceKind.video,
  'voice' || 'audio' => MediaSourceKind.audio,
  _ => MediaSourceKind.file,
};

/// Owns the enabled [MediaManager] plus index persistence and the
/// notes_media scan/rewrite bridges.
class ProductionMediaService {
  ProductionMediaService({
    required this.manager,
    required this.index,
    required this.root,
  });

  final MediaManager manager;
  final MediaIndex index;
  final String root;

  /// Builds the service for an unlocked [keyGate]. [documentsDir] is
  /// injectable for tests; production uses the app documents directory.
  static Future<ProductionMediaService> create({
    required RemoteTransport transport,
    required EncryptionService encryption,
    required PassphraseUploadKeyGate keyGate,
    Directory? documentsDir,
    MediaRemotePort? remoteOverride,
    int chunkBytes = mediaChunkBytes,
  }) async {
    final docs = documentsDir ?? await getApplicationDocumentsDirectory();
    final root = MediaPaths.durableRoot(docs.path);
    await Directory(root).create(recursive: true);
    await Directory(MediaPaths.incomingDir(root)).create(recursive: true);

    final index = _loadIndex();
    final manager = MediaManager(
      root: root,
      index: index,
      files: const IoMediaFilePort(),
      remote: remoteOverride ?? GitHubMediaRemotePort(transport),
      encrypt: (plaintext, canonicalPath) {
        final material = keyGate.current();
        if (material == null) {
          throw const SyncException(
            SyncErrorCodes.encryptionKeyInvalid,
            'Unlock backup before media upload.',
          );
        }
        return encryption.encryptFile(
          plaintext: plaintext,
          keyring: material.keyring,
          masterKey: material.masterKey,
          canonicalPath: canonicalPath,
          formatVersion: 1,
        );
      },
      decrypt: (bytes, canonicalPath) {
        final material = keyGate.current();
        if (material == null) {
          throw const SyncException(
            SyncErrorCodes.encryptionKeyInvalid,
            'Unlock backup before media download.',
          );
        }
        return encryption.decryptFile(
          bytes: bytes,
          keyring: material.keyring,
          masterKey: material.masterKey,
          canonicalPath: canonicalPath,
          formatVersion: 1,
        );
      },
      // Production wiring: media sync is ON whenever backup is set up.
      enabled: true,
      chunkBytes: chunkBytes,
    );
    return ProductionMediaService(manager: manager, index: index, root: root);
  }

  static MediaIndex _loadIndex() {
    try {
      if (!SyncBoxes.isOpen) return MediaIndex();
      final raw = SyncBoxes.box(SyncBoxes.metadata).get(_mediaIndexMetaKey);
      if (raw is Map) {
        return MediaIndex.fromLocalSnapshot(raw.cast<String, Object?>());
      }
    } catch (_) {
      // Corrupt local index: rebuild from notes_media scan; remote dedupe
      // by sha makes this safe (no duplicate uploads).
    }
    return MediaIndex();
  }

  Future<void> _persistIndex() async {
    if (!SyncBoxes.isOpen) return;
    await SyncBoxes.box(SyncBoxes.metadata)
        .put(_mediaIndexMetaKey, index.toLocalSnapshot());
  }

  /// Durable path for a metadata item on this device, or the placeholder
  /// until its blob has been downloaded.
  String pathForItem(Map<String, Object?> item) {
    final sha = item['sha256']?.toString();
    if (sha == null) return mediaMissingPlaceholder;
    final entry = index.bySha(sha);
    if (entry != null && File(entry.durablePath).existsSync()) {
      return entry.durablePath;
    }
    final ext = item['ext']?.toString() ?? 'bin';
    try {
      final durable = MediaPaths.durablePath(root, sha: sha, ext: ext);
      if (File(durable).existsSync()) return durable;
    } on SyncException {
      return mediaMissingPlaceholder;
    }
    return mediaMissingPlaceholder;
  }

  /// Hashes every local file referenced by `notes_media`, registers it and
  /// stamps `sha256`/`bytes`/`name` back into the Hive entry so the synced
  /// metadata can point at the blob. Returns how many files were scanned.
  Future<int> scanNotesMedia() async {
    if (!Hive.isBoxOpen('notes_media')) return 0;
    final box = hiveUserBox('notes_media');
    const files = IoMediaFilePort();
    var scanned = 0;
    for (final key in box.keys.toList()) {
      final raw = box.get(key);
      if (raw is! List) continue;
      var changed = false;
      final updated = <Map<String, String>>[];
      for (final entry in raw) {
        if (entry is! Map) continue;
        final map = <String, String>{
          for (final e in entry.entries) '${e.key}': '${e.value}',
        };
        final path = map['path'];
        if (path != null &&
            path.isNotEmpty &&
            path != mediaMissingPlaceholder &&
            await files.exists(path)) {
          try {
            final digest = await files.hash(path);
            final ext = MediaPaths.extensionOf(path);
            final type = map['type'] ?? 'file';
            index.register(
              MediaIndexEntry(
                sha256: digest.sha256,
                bytes: digest.bytes,
                mime: _mimeFor(ext, type),
                ext: ext,
                durablePath: path,
                remotePath: MediaPaths.remoteBlobPath(digest.sha256),
                refs: <String>{'notes_media:$key'},
                refCount: 1,
                createdAt: DateTime.now().toUtc().toIso8601String(),
                lastSeenAt: DateTime.now().toUtc().toIso8601String(),
                sourceKind: _kindFor(type),
              ),
            );
            if (map['sha256'] != digest.sha256) {
              map['sha256'] = digest.sha256;
              changed = true;
            }
            map['name'] ??= path.split(RegExp(r'[\\/]')).last;
            scanned++;
          } catch (_) {
            // Unreadable file: metadata still syncs, blob is skipped.
          }
        }
        updated.add(map);
      }
      if (changed) await box.put(key, updated);
    }
    await _persistIndex();
    return scanned;
  }

  /// Scan + upload missing blobs/chunks. Safe to call every cycle.
  Future<MediaUploadReport> uploadAll() async {
    await scanNotesMedia();
    final report = await manager.upload();
    await _persistIndex();
    return report;
  }

  /// Downloads blobs referenced by `notes_media` metadata and rewrites
  /// placeholder paths to durable local paths.
  Future<MediaRestoreReport> restoreReferenced() async {
    if (!Hive.isBoxOpen('notes_media')) {
      return MediaRestoreReport(enabled: true);
    }
    final box = hiveUserBox('notes_media');
    final shas = <String>{};
    for (final key in box.keys) {
      final raw = box.get(key);
      if (raw is! List) continue;
      for (final entry in raw) {
        if (entry is Map && entry['sha256'] is String) {
          shas.add(entry['sha256'] as String);
        }
      }
    }
    final report = await manager.restore(shas);
    await _persistIndex();
    // Rewrite paths now that blobs may have landed.
    for (final key in box.keys.toList()) {
      final raw = box.get(key);
      if (raw is! List) continue;
      var changed = false;
      final updated = <Map<String, String>>[];
      for (final entry in raw) {
        if (entry is! Map) continue;
        final map = <String, String>{
          for (final e in entry.entries) '${e.key}': '${e.value}',
        };
        final sha = map['sha256'];
        if (sha != null) {
          final resolved = pathForItem(<String, Object?>{
            'sha256': sha,
            'ext': map['name'] == null
                ? 'bin'
                : MediaPaths.extensionOf(map['name']!),
          });
          if (resolved != mediaMissingPlaceholder && map['path'] != resolved) {
            map['path'] = resolved;
            changed = true;
          }
        }
        updated.add(map);
      }
      if (changed) await box.put(key, updated);
    }
    return report;
  }
}

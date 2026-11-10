import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Copies user-picked images into the app's private storage.
///
/// Only file paths are stored in Hive (never byte arrays), which keeps boxes
/// small and lets the OS reclaim space. Every read path tolerates a missing
/// file so a deleted cache never breaks the UI.
class CollectionImageStore {
  CollectionImageStore._();

  static const _rootFolder = 'collection_studio';
  static const _coversFolder = 'covers';
  static const _exportsFolder = 'exports';

  static Directory? _cachedRoot;

  static Future<Directory> _root() async {
    if (_cachedRoot != null) return _cachedRoot!;
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory('${docs.path}${Platform.pathSeparator}$_rootFolder');
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    _cachedRoot = root;
    return root;
  }

  static Future<Directory> coversDirectory() async {
    final dir = Directory(
      '${(await _root()).path}${Platform.pathSeparator}$_coversFolder',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<Directory> exportsDirectory() async {
    final dir = Directory(
      '${(await _root()).path}${Platform.pathSeparator}$_exportsFolder',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Imports an image picked by `image_picker`.
  ///
  /// Returns the absolute path of the stored copy, or `null` when the picker
  /// gave nothing or the copy failed. Never throws.
  static Future<String?> importPickedFile(XFile? file) async {
    if (file == null) return null;
    try {
      final dir = await coversDirectory();
      final ext = _extensionOf(file.path) ?? 'jpg';
      final target = File(
        '${dir.path}${Platform.pathSeparator}${const Uuid().v4()}.$ext',
      );
      final bytes = await file.readAsBytes();
      await target.writeAsBytes(bytes, flush: true);
      return target.path;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> exists(String? path) async {
    if (path == null || path.isEmpty) return false;
    try {
      return await File(path).exists();
    } catch (_) {
      return false;
    }
  }

  /// Deletes a cover that is no longer referenced.
  static Future<void> deleteIfOrphan(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // A locked/missing file is not an error for the user.
    }
  }

  /// Copies an external image into the covers folder (used by import).
  static Future<String?> importFromPath(String sourcePath) async {
    try {
      final source = File(sourcePath);
      if (!await source.exists()) return null;
      final dir = await coversDirectory();
      final ext = _extensionOf(sourcePath) ?? 'jpg';
      final target = File(
        '${dir.path}${Platform.pathSeparator}${const Uuid().v4()}.$ext',
      );
      await source.copy(target.path);
      return target.path;
    } catch (_) {
      return null;
    }
  }

  static String? _extensionOf(String path) {
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot == path.length - 1) return null;
    final ext = path.substring(dot + 1).toLowerCase();
    if (ext == 'jpg' || ext == 'jpeg') return 'jpg';
    if (ext == 'png' || ext == 'webp') return ext;
    return null;
  }
}

import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Copies user-picked images into app-private storage and stores only paths.
/// Missing files never break the UI (the cover widget falls back to art).
class TaskCoverStore {
  TaskCoverStore._();

  static const _rootFolder = 'task_manager';
  static const _coversFolder = 'covers';
  static const _attachmentsFolder = 'attachments';
  static const _exportsFolder = 'exports';

  static Directory? _cachedRoot;

  static Future<Directory> _root() async {
    if (_cachedRoot != null) return _cachedRoot!;
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory('${docs.path}${Platform.pathSeparator}$_rootFolder');
    if (!await root.exists()) await root.create(recursive: true);
    _cachedRoot = root;
    return root;
  }

  static Future<Directory> coversDirectory() => _folder(_coversFolder);

  static Future<Directory> attachmentsDirectory() =>
      _folder(_attachmentsFolder);

  static Future<Directory> exportsDirectory() => _folder(_exportsFolder);

  static Future<Directory> _folder(String name) async {
    final dir = Directory(
      '${(await _root()).path}${Platform.pathSeparator}$name',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<String?> importCover(XFile? file) =>
      _import(file, coversDirectory);

  static Future<String?> importAttachment(XFile? file) =>
      _import(file, attachmentsDirectory);

  static Future<String?> _import(
    XFile? file,
    Future<Directory> Function() folder,
  ) async {
    if (file == null) return null;
    try {
      final dir = await folder();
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

  static Future<void> deleteIfOrphan(String? path) async {
    if (path == null || path.isEmpty) return;
    final file = File(path);
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Locked/missing files are not fatal for the user.
    }
  }

  static String? _extensionOf(String path) {
    final name = path.split(Platform.pathSeparator).last;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return null;
    final ext = name.substring(dot + 1).toLowerCase();
    if (ext.length > 5) return null;
    return ext;
  }
}

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import 'collection_image_store.dart';

/// Captures the rendered card, writes PNG/JPG files and hands them to the
/// Android share sheet.
///
/// Rendering always comes from the **saved** card design (the export view is
/// built from the same data as the editor preview), so what the user shares is
/// exactly what was stored.
class CardExportService {
  CardExportService._();

  static const MethodChannel _channel = MethodChannel('lifeos/collection');

  /// Captures [boundaryKey]'s widget tree into PNG bytes.
  static Future<Uint8List?> capturePng(
    GlobalKey boundaryKey, {
    double pixelRatio = 3,
  }) async {
    final context = boundaryKey.currentContext;
    if (context == null) return null;
    final boundary = context.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    // Keep exports affordable on low-end devices.
    final ratio = pixelRatio.clamp(1.0, 4.0);
    ui.Image? image;
    try {
      final captured = await boundary.toImage(pixelRatio: ratio);
      image = captured;
      final data = await captured.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
    }
  }

  static Future<File?> savePng(Uint8List bytes, {String? fileName}) async {
    try {
      final dir = await CollectionImageStore.exportsDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}${_name(fileName, 'png')}');
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// Converts the captured PNG into a JPG (quality 92) off the UI isolate.
  static Future<File?> saveJpg(Uint8List pngBytes, {String? fileName}) async {
    try {
      final jpgBytes = await compute(_encodeJpg, pngBytes);
      if (jpgBytes == null) return null;
      final dir = await CollectionImageStore.exportsDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}${_name(fileName, 'jpg')}');
      await file.writeAsBytes(jpgBytes, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// Opens the Android share sheet for [file].
  ///
  /// Falls back to `false` when the channel is unavailable (e.g. tests,
  /// desktop), so callers can show a "saved to ..." message instead.
  static Future<bool> shareImage(File file, {String mimeType = 'image/png'}) async {
    try {
      // The Android FileProvider in the manifest only exposes the cache
      // directory, so share a cache copy instead of the documents original.
      final cache = await getTemporaryDirectory();
      final ext = file.path.split('.').last;
      final copy = File(
        '${cache.path}${Platform.pathSeparator}'
        'lifeos_share_${DateTime.now().millisecondsSinceEpoch}.$ext',
      );
      await file.copy(copy.path);
      final ok = await _channel.invokeMethod<bool>('shareImage', <String, dynamic>{
        'path': copy.path,
        'mimeType': mimeType,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> shareText(String text) async {
    try {
      final ok = await _channel.invokeMethod<bool>('shareText', <String, dynamic>{
        'text': text,
        'subject': 'LifeOS Collection',
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static String _name(String? fileName, String extension) {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final base = (fileName == null || fileName.trim().isEmpty)
        ? 'collection_card_$stamp'
        : fileName.trim().replaceAll(RegExp(r'[^A-Za-z0-9_\-\u0980-\u09FF]'), '_');
    return '$base.$extension';
  }
}

Uint8List? _encodeJpg(Uint8List pngBytes) {
  final decoded = img.decodePng(pngBytes);
  if (decoded == null) return null;
  return Uint8List.fromList(img.encodeJpg(decoded, quality: 92));
}

import 'package:flutter/services.dart';
import 'package:lifeos/services/clipboard_store.dart';

/// অ্যাপের বাইরে copy ধরা — native accessibility service দিয়ে।
///
/// Android ১০+ থেকে বন্ধ অ্যাপ clipboard পড়তে পারে না; accessibility
/// অনুমতি থাকলে "Copy" চাপা ধরে লেখা জমা হয় আর notification-এ জানায়।
/// অনুমতি না থাকলে fallback: অ্যাপে ঢুকলেই system clipboard থেকে জমা।
class ClipboardCapture {
  ClipboardCapture._();

  static const _ch = MethodChannel('lifeos/clipboard');

  static Future<bool> accessibilityEnabled() async {
    try {
      return await _ch.invokeMethod<bool>('accessibilityEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openAccessibilitySettings() async {
    try {
      await _ch.invokeMethod('openAccessibilitySettings');
    } catch (_) {}
  }

  /// বাইরে জমা হওয়া লেখাগুলো এনে store-এ ঢোকায়। কয়টা নতুন এলো।
  static Future<int> pollCaptured() async {
    try {
      final list = await _ch.invokeMethod<List>('pollCaptured');
      if (list == null) return 0;
      var added = 0;
      for (final item in list) {
        if (item is String && ClipboardStore.add(item, source: 'outside')) {
          added++;
        }
      }
      return added;
    } catch (_) {
      return 0;
    }
  }

  static Future<bool> openUrl(String url) async {
    try {
      return await _ch.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> dial(String number) async {
    try {
      return await _ch.invokeMethod<bool>('dial', {'number': number}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> shareText(String text) async {
    try {
      return await _ch.invokeMethod<bool>('shareText', {'text': text}) ?? false;
    } catch (_) {
      return false;
    }
  }
}

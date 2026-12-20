import 'package:flutter/services.dart';
import 'package:lifeos/theme/theme_pack.dart';

/// App Lock PIN পর্দা (native LockActivity) theme অনুযায়ী বদলায়:
/// খাতা pack → খাতা ধাঁচ, কালো বিন্দু pack → কালো বিন্দু ধাঁচ,
/// হালকা Glass theme → গ্লাস হালকা,
/// গাঢ় theme → অ্যাপল গাঢ়।
///
/// Flutter theme বদলালেই পছন্দটা native SharedPreferences-এ লিখে
/// দেওয়া হয়; LockActivity খোলার সময় পড়ে সেই ধাঁচে আঁকে।
abstract final class LockThemeBridge {
  static const _channel = MethodChannel('lifeos/lock_theme');
  static String? _lastSent;

  /// কোন ধাঁচ দেখাবে — খাঁটি হিসাব, test করা যায়।
  static String styleFor(DesignPack pack, {required bool isLightTheme}) {
    if (pack == DesignPack.notebook) return 'notebook';
    if (pack == DesignPack.dot) return 'dot';
    return isLightTheme ? 'glass' : 'dark';
  }

  /// Theme বদলালে native-এ জানাও। একই মান বারবার পাঠায় না,
  /// ব্যর্থ হলে চুপচাপ এড়িয়ে যায় (lock পর্দা আগের ধাঁচেই থাকবে)।
  static void push(DesignSettings design, {required bool isLightTheme}) {
    final style = styleFor(design.pack, isLightTheme: isLightTheme);
    final payload = <String, Object?>{
      'style': style,
      'paper': design.paper.toARGB32(),
      'ink': design.ink.toARGB32(),
      'margin': design.margin.toARGB32(),
    };
    final signature = payload.toString();
    if (signature == _lastSent) return;
    _lastSent = signature;
    _channel.invokeMethod<void>('setLockTheme', payload).catchError((_) {});
  }
}

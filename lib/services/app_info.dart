import 'package:android_intent_plus/android_intent.dart';

/// অ্যাপের পরিচয় এক জায়গায় — version, GitHub repo, website, privacy।
///
/// ⚠️ Publish-এর সময় repo-র নাম অন্য কিছু হলে শুধু এখানে
/// [githubRepo] বদলালেই update check, About-এর সব link বদলে যাবে।
/// Website (GitHub Pages) এখনো বানানো হয়নি; ধরা হয়েছে repo-র
/// Pages ঠিকানাই হবে website, privacy পেজ তার ভেতরে `privacy.html`।
class AppInfo {
  AppInfo._();

  static const String appName = 'LifeOS';

  /// pubspec.yaml-এর `version:`-এর সঙ্গে মিলিয়ে রাখতে হবে
  /// (build number ছাড়া অংশটা)। Update check এই সংখ্যার সঙ্গে
  /// GitHub release-এর tag মেলায়।
  static const String version = '1.5.0';

  static const String githubOwner = 'mdtouajhasanshounto';
  static const String githubRepo = 'LifeOS';

  static const String githubUrl = 'https://github.com/$githubOwner/$githubRepo';
  static const String releasesUrl = '$githubUrl/releases';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';

  static const String websiteUrl =
      'https://$githubOwner.github.io/$githubRepo/';
  static const String privacyUrl = '${websiteUrl}privacy.html';

  /// বাইরের link browser-এ খোলে (অ্যাপের অন্য জায়গার মতোই
  /// AndroidIntent VIEW; নতুন package লাগে না)।
  static Future<void> openUrl(String url) async {
    try {
      await AndroidIntent(
        action: 'android.intent.action.VIEW',
        data: url,
      ).launch();
    } catch (_) {
      // Browser না থাকলে চুপচাপ — link খোলা না গেলে অ্যাপ আটকাবে না।
    }
  }
}

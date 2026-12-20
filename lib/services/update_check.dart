import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:lifeos/services/app_info.dart';

/// GitHub release থেকে নতুন সংস্করণ আছে কিনা দেখা।
///
/// - নিজে থেকে দিনে একবারের বেশি নয় (settings-এ শেষ দেখার সময়)।
/// - ব্যর্থ হলে (internet নেই, repo এখনো নেই, rate limit) চুপচাপ
///   null — অ্যাপ খোলা কখনো আটকাবে না, ভুল বার্তাও দেখাবে না।
/// - "এই সংস্করণ বাদ দিন" বেছে নিলে সেই tag আর নিজে থেকে
///   জানাবে না; About থেকে হাতে দেখলে তবু দেখাবে।
class UpdateInfo {
  /// Release tag থেকে পাওয়া সংস্করণ, যেমন `1.5.0`।
  final String version;

  /// Release পেজের ঠিকানা (download সেখান থেকে)।
  final String url;

  /// Release-এর শিরোনাম, থাকলে।
  final String? title;

  const UpdateInfo({required this.version, required this.url, this.title});
}

class UpdateCheck {
  UpdateCheck._();

  static const String _lastCheckKey = 'update_last_check_ms';
  static const String _skippedKey = 'update_skipped_version';

  /// নিজে থেকে আবার দেখার আগে ন্যূনতম ব্যবধান।
  static const Duration autoInterval = Duration(hours: 24);

  /// `1.4.0` ধাঁচের দুটো সংস্করণ তুলনা: a বড় হলে ধনাত্মক।
  /// সামনে `v` থাকলেও চলে, পেছনে `+build` থাকলে বাদ যায়।
  static int compareVersions(String a, String b) {
    List<int> parts(String v) {
      var s = v.trim();
      if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
      s = s.split('+').first.split('-').first;
      return [for (final p in s.split('.')) int.tryParse(p.trim()) ?? 0];
    }

    final pa = parts(a);
    final pb = parts(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  /// GitHub API-র JSON থেকে update বের করে; নতুন না হলে null।
  static UpdateInfo? parseRelease(
    Object? json, {
    String currentVersion = AppInfo.version,
  }) {
    if (json is! Map) return null;
    final tag = json['tag_name'];
    if (tag is! String || tag.trim().isEmpty) return null;
    if (json['draft'] == true || json['prerelease'] == true) return null;
    var version = tag.trim();
    if (version.startsWith('v') || version.startsWith('V')) {
      version = version.substring(1);
    }
    if (compareVersions(version, currentVersion) <= 0) return null;
    final url = json['html_url'];
    return UpdateInfo(
      version: version,
      url: url is String && url.isNotEmpty ? url : AppInfo.releasesUrl,
      title: json['name'] is String ? json['name'] as String : null,
    );
  }

  /// এখনই GitHub-এ দেখে। [client] test-এ mock দেওয়া যায়।
  static Future<UpdateInfo?> fetchLatest({http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final r = await c
          .get(
            Uri.parse(AppInfo.latestReleaseApiUrl),
            headers: const {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return null;
      return parseRelease(jsonDecode(r.body));
    } catch (_) {
      return null;
    } finally {
      if (client == null) c.close();
    }
  }

  /// নিজে থেকে দেখা উচিত কিনা (দিনে একবার)।
  static bool dueForAutoCheck(Box<dynamic> settings, {DateTime? now}) {
    final last = settings.get(_lastCheckKey);
    if (last is! num) return true;
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return at - last.toInt() >= autoInterval.inMilliseconds;
  }

  static Future<void> markChecked(
    Box<dynamic> settings, {
    DateTime? now,
  }) async {
    await settings.put(
      _lastCheckKey,
      (now ?? DateTime.now()).millisecondsSinceEpoch,
    );
  }

  static String? skippedVersion(Box<dynamic> settings) {
    final v = settings.get(_skippedKey);
    return v is String && v.isNotEmpty ? v : null;
  }

  static Future<void> skipVersion(Box<dynamic> settings, String version) async {
    await settings.put(_skippedKey, version);
  }

  /// অ্যাপ খোলার সময়ের check: সময় হলে দেখে, বাদ দেওয়া সংস্করণ
  /// হলে জানায় না। যেকোনো ব্যর্থতায় null।
  static Future<UpdateInfo?> autoCheck(
    Box<dynamic> settings, {
    http.Client? client,
    DateTime? now,
  }) async {
    if (!dueForAutoCheck(settings, now: now)) return null;
    await markChecked(settings, now: now);
    final info = await fetchLatest(client: client);
    if (info == null) return null;
    if (info.version == skippedVersion(settings)) return null;
    return info;
  }
}

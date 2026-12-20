import 'package:hive/hive.dart';

import '../core/sync/auth/token_store.dart';

/// নিজের AI API key — শুধু ফোনের সুরক্ষিত জায়গায় (OS keystore)।
/// Hive/backup/sync-এ কখনো যায় না: settings serializer-এর allowlist-এ
/// এই key নেই, আর আসল মান Hive-এ রাখাই হয় না।
class AiKeyStore {
  AiKeyStore._();

  static SecureStorageBackend _backend = const FlutterSecureStorageBackend();

  /// Test-এ আসল keystore ছোঁয়া যাবে না — mock বসানো যায়।
  static void useBackendForTest(SecureStorageBackend backend) =>
      _backend = backend;

  static String _storageKey(String provider) =>
      'lifeos.ai.$provider.api_key.v1';

  static Future<String> read(String provider) async {
    try {
      return (await _backend.read(_storageKey(provider)))?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<bool> hasKey(String provider) async =>
      (await read(provider)).isNotEmpty;

  static Future<void> save(String provider, String key) =>
      _backend.write(_storageKey(provider), key.trim());

  static Future<void> delete(String provider) =>
      _backend.delete(_storageKey(provider));

  /// পর্দায় দেখানোর জন্য শেষ ৪ অক্ষর — পুরো key নয়।
  static String masked(String key) {
    final k = key.trim();
    if (k.isEmpty) return '';
    final tail = k.length <= 4 ? k : k.substring(k.length - 4);
    return '•••••••••••• $tail';
  }
}

/// Token ব্যবহারের হিসাব — শুধু সংখ্যা, লেখা/key নয়।
/// settings box-এ থাকে কিন্তু sync allowlist-এ নেই, তাই backup-এ যায় না।
class AiUsageEntry {
  final DateTime at;
  final String provider;
  final String task;
  final int inputTokens;
  final int outputTokens;
  final int totalTokens;
  final bool estimated;

  const AiUsageEntry({
    required this.at,
    required this.provider,
    required this.task,
    required this.inputTokens,
    required this.outputTokens,
    required this.totalTokens,
    this.estimated = false,
  });

  Map<String, Object?> toMap() => {
    'at': at.toIso8601String(),
    'provider': provider,
    'task': task,
    'in': inputTokens,
    'out': outputTokens,
    'total': totalTokens,
    'est': estimated,
  };

  static AiUsageEntry? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse('${raw['at']}');
    if (at == null) return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    return AiUsageEntry(
      at: at,
      provider: '${raw['provider'] ?? ''}',
      task: '${raw['task'] ?? 'অন্যান্য'}',
      inputTokens: n(raw['in']),
      outputTokens: n(raw['out']),
      totalTokens: n(raw['total']),
      estimated: raw['est'] == true,
    );
  }
}

class AiUsageSummary {
  final int totalTokens;
  final int inputTokens;
  final int outputTokens;
  final int calls;
  final Map<String, int> byTask;
  final Map<String, int> byProvider;
  final bool hasEstimated;

  const AiUsageSummary({
    required this.totalTokens,
    required this.inputTokens,
    required this.outputTokens,
    required this.calls,
    required this.byTask,
    required this.byProvider,
    required this.hasEstimated,
  });
}

class AiUsageStore {
  AiUsageStore._();

  static const _key = 'ai_usage_log_v1';
  static const _maxEntries = 1000;

  static Box<dynamic>? get _box {
    try {
      return Hive.box('settings');
    } catch (_) {
      return null;
    }
  }

  static List<AiUsageEntry> entries() {
    final raw = _box?.get(_key);
    if (raw is! List) return const [];
    return raw.map(AiUsageEntry.fromMap).whereType<AiUsageEntry>().toList()
      ..sort((a, b) => b.at.compareTo(a.at));
  }

  static Future<void> record(AiUsageEntry entry) async {
    final box = _box;
    if (box == null) return;
    final list = entries().reversed.toList()..add(entry);
    final trimmed = list.length > _maxEntries
        ? list.sublist(list.length - _maxEntries)
        : list;
    await box.put(_key, trimmed.map((e) => e.toMap()).toList());
  }

  static Future<void> clear() async => _box?.delete(_key);

  /// [range]: today | month | all
  static AiUsageSummary summary(String range, {DateTime? now}) {
    final n = now ?? DateTime.now();
    bool inRange(DateTime at) => switch (range) {
      'today' => at.year == n.year && at.month == n.month && at.day == n.day,
      'month' => at.year == n.year && at.month == n.month,
      _ => true,
    };
    var total = 0, input = 0, output = 0, calls = 0;
    var estimated = false;
    final byTask = <String, int>{};
    final byProvider = <String, int>{};
    for (final e in entries().where((e) => inRange(e.at))) {
      total += e.totalTokens;
      input += e.inputTokens;
      output += e.outputTokens;
      calls++;
      estimated = estimated || e.estimated;
      byTask[e.task] = (byTask[e.task] ?? 0) + e.totalTokens;
      byProvider[e.provider] = (byProvider[e.provider] ?? 0) + e.totalTokens;
    }
    return AiUsageSummary(
      totalTokens: total,
      inputTokens: input,
      outputTokens: output,
      calls: calls,
      byTask: byTask,
      byProvider: byProvider,
      hasEstimated: estimated,
    );
  }
}

import 'dart:convert';
import 'dart:io';

import 'ai_fix_store.dart';
import 'ai_key_store.dart';
import 'ai_settings.dart';
import 'emoji_intent.dart';
import 'text_normalizer.dart';
import 'tree_text_parser.dart';

/// AiEnhancer — offline নিয়ম-ইঞ্জিন + নিজের key দিয়ে online (Gemini/ChatGPT)।
/// Key আসে AiKeyStore (OS keystore) থেকে; পুরোনো dart-define key থাকলে
/// সেটাও চলবে। প্রতিটি online কলের token হিসাব AiUsageStore-এ জমে।
class EnhanceResult {
  final NormalizedText normalized;
  final TreeBlueprint tree;
  final bool usedOnline;
  final String? source;

  const EnhanceResult({
    required this.normalized,
    required this.tree,
    required this.usedOnline,
    this.source,
  });
}

abstract class AiProvider {
  Future<EnhanceResult> enhance(String raw);
}

class OfflineAiProvider implements AiProvider {
  const OfflineAiProvider();

  @override
  Future<EnhanceResult> enhance(String raw) async {
    final learned = AiFixStore.ready
        ? AiFixStore.learnedWords
        : const <String, String>{};
    final learnedEmoji = AiFixStore.ready
        ? AiFixStore.learnedEmoji
        : const <String, String>{};
    final n = TextNormalizer.run(raw, learned: learned);
    final tree = TreeTextParser.build(n, learnedEmoji: learnedEmoji);
    return EnhanceResult(
      normalized: n,
      tree: tree,
      usedOnline: false,
      source: 'offline',
    );
  }
}

/// একটা online কলের ফল — লেখা + token হিসাব।
class AiCallResult {
  final String text;
  final String provider;
  final int inputTokens;
  final int outputTokens;
  final int totalTokens;
  final bool estimated;

  const AiCallResult({
    required this.text,
    required this.provider,
    required this.inputTokens,
    required this.outputTokens,
    required this.totalTokens,
    this.estimated = false,
  });
}

class AiCallException implements Exception {
  final String message;
  const AiCallException(this.message);
  @override
  String toString() => message;
}

/// HTTP পাঠানোর পথ — test-এ mock বসানো যায়, আসল key/নেট লাগে না।
typedef AiHttpPost = Future<(int, String)> Function(
  Uri uri,
  Map<String, String> headers,
  String body,
);

class AiTransport {
  AiTransport._();
  static AiHttpPost? overrideForTest;

  static Future<(int, String)> post(
    Uri uri,
    Map<String, String> headers,
    String body,
  ) async {
    final mock = overrideForTest;
    if (mock != null) return mock(uri, headers, body);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      headers.forEach(req.headers.set);
      req.write(body);
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join();
      return (res.statusCode, text);
    } on SocketException {
      throw const AiCallException('ইন্টারনেট সংযোগ পাওয়া যাচ্ছে না।');
    } on HttpException {
      throw const AiCallException('সার্ভারের সঙ্গে যোগাযোগ হয়নি।');
    } catch (e) {
      if (e is AiCallException) rethrow;
      throw const AiCallException('সংযোগে সমস্যা হয়েছে — আবার চেষ্টা করুন।');
    } finally {
      client.close(force: true);
    }
  }
}

String _banglaHttpError(int status, String providerName) {
  if (status == 400 || status == 401 || status == 403) {
    return '$providerName key ঠিক মনে হচ্ছে না — key আবার বসিয়ে পরীক্ষা করুন।';
  }
  if (status == 429) {
    return '$providerName-এর সীমা শেষ (quota) — কিছুক্ষণ পরে আবার চেষ্টা করুন।';
  }
  if (status >= 500) return '$providerName সার্ভারে সমস্যা — পরে চেষ্টা করুন।';
  return '$providerName উত্তর দেয়নি (code $status)।';
}

int _estimateTokens(String text) => (text.length / 3).ceil().clamp(1, 1 << 30);

/// Gemini/ChatGPT — একটাই ডাকার পথ, usageসহ।
class AiCaller {
  AiCaller._();

  static const geminiEndpoint =
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-lite-latest:generateContent';
  static const openAiEndpoint = 'https://api.openai.com/v1/chat/completions';
  static const openAiModel = 'gpt-4o-mini';

  static Future<AiCallResult> call({
    required String provider,
    required String apiKey,
    required String system,
    required String prompt,
    required String task,
    bool jsonMode = false,
    double temperature = 0.35,
  }) async {
    final result = provider == AiSettings.openai
        ? await _openAi(apiKey, system, prompt, jsonMode, temperature)
        : await _gemini(apiKey, system, prompt, jsonMode, temperature);
    await AiUsageStore.record(
      AiUsageEntry(
        at: DateTime.now(),
        provider: provider,
        task: task,
        inputTokens: result.inputTokens,
        outputTokens: result.outputTokens,
        totalTokens: result.totalTokens,
        estimated: result.estimated,
      ),
    );
    return result;
  }

  static Future<AiCallResult> _gemini(
    String apiKey,
    String system,
    String prompt,
    bool jsonMode,
    double temperature,
  ) async {
    final uri = Uri.parse(
      '$geminiEndpoint?key=${Uri.encodeQueryComponent(apiKey)}',
    );
    final (status, body) = await AiTransport.post(
      uri,
      const {},
      jsonEncode({
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': '$system\n---\n$prompt'},
            ],
          },
        ],
        'generationConfig': {
          'temperature': temperature,
          if (jsonMode) 'responseMimeType': 'application/json',
        },
      }),
    );
    if (status != 200)
      throw AiCallException(_banglaHttpError(status, 'Gemini'));
    final decoded = jsonDecode(body);
    final text = decoded['candidates']?[0]?['content']?['parts']?[0]?['text'];
    if (text is! String || text.trim().isEmpty) {
      throw const AiCallException('Gemini খালি উত্তর দিয়েছে।');
    }
    final usage = decoded['usageMetadata'];
    final input = (usage?['promptTokenCount'] as num?)?.toInt();
    final output = (usage?['candidatesTokenCount'] as num?)?.toInt();
    final total = (usage?['totalTokenCount'] as num?)?.toInt();
    final estimated = total == null;
    final inT = input ?? _estimateTokens(system + prompt);
    final outT = output ?? _estimateTokens(text);
    return AiCallResult(
      text: _stripFence(text),
      provider: AiSettings.gemini,
      inputTokens: inT,
      outputTokens: outT,
      totalTokens: total ?? inT + outT,
      estimated: estimated,
    );
  }

  static Future<AiCallResult> _openAi(
    String apiKey,
    String system,
    String prompt,
    bool jsonMode,
    double temperature,
  ) async {
    final (status, body) = await AiTransport.post(
      Uri.parse(openAiEndpoint),
      {'Authorization': 'Bearer $apiKey'},
      jsonEncode({
        'model': openAiModel,
        'messages': [
          {'role': 'system', 'content': system},
          {'role': 'user', 'content': prompt},
        ],
        'temperature': temperature,
        if (jsonMode) 'response_format': {'type': 'json_object'},
      }),
    );
    if (status != 200) {
      throw AiCallException(_banglaHttpError(status, 'ChatGPT'));
    }
    final decoded = jsonDecode(body);
    final text = decoded['choices']?[0]?['message']?['content'];
    if (text is! String || text.trim().isEmpty) {
      throw const AiCallException('ChatGPT খালি উত্তর দিয়েছে।');
    }
    final usage = decoded['usage'];
    final input = (usage?['prompt_tokens'] as num?)?.toInt();
    final output = (usage?['completion_tokens'] as num?)?.toInt();
    final total = (usage?['total_tokens'] as num?)?.toInt();
    final estimated = total == null;
    final inT = input ?? _estimateTokens(system + prompt);
    final outT = output ?? _estimateTokens(text);
    return AiCallResult(
      text: _stripFence(text),
      provider: AiSettings.openai,
      inputTokens: inT,
      outputTokens: outT,
      totalTokens: total ?? inT + outT,
      estimated: estimated,
    );
  }

  static String _stripFence(String raw) {
    var out = raw.trim();
    if (out.startsWith('```')) {
      out = out
          .replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '')
          .replaceFirst(RegExp(r'```\s*$'), '')
          .trim();
    }
    return out;
  }
}

const _treeSystemGemini = '''
তুমি একজন বাংলা লেখা গোছানোর সহকারী। ইনপুট বাংলা/বাংলিশ টেক্সট। আউটপুট শুধু JSON:
{
  "title": "সংক্ষিপ্ত শিরোনাম",
  "title_emoji": "একটি এমোজি",
  "nodes": [
    {"text": "লাইনের লেখা", "emoji": "এমোজি", "children": [{"text": "...", "emoji": "...", "children": []}]}
  ],
  "fixes": [["ভুল শব্দ", "শুদ্ধ শব্দ"]],
  "learned_emoji": [["শব্দ", "এমোজি"]]
}
- বানান/বাক্য ঠিক করো, nodes গাছ-মতো গোছাও (মূল বিন্দু → সাব-বিন্দু)।
- কোনো কোড-ফেন্স বা ব্যাখ্যা নয়, শুধু JSON।
''';

const _treeSystemOpenAi = '''
You are a Bengali text tidying assistant. Input is Bangla/Banglish text. Output ONLY JSON:
{
  "title": "short title",
  "title_emoji": "one emoji",
  "nodes": [
    {"text": "line text", "emoji": "emoji", "children": [{"text": "...", "emoji": "...", "children": []}]}
  ],
  "fixes": [["wrong word", "correct word"]],
  "learned_emoji": [["word", "emoji"]]
}
- Fix spelling and sentence casing; arrange nodes as a tree (main point -> sub-points).
- No code fences, no explanations, only JSON.
''';

const _designSystem = '''
তুমি বাংলা নোট ডিজাইনার। ইনপুট বাংলা/বাংলিশ নোট। এটাকে সুন্দর সাজানো মার্কডাউন নোটে বানাও:
- মূল শিরোনাম `#`, সাব-বিষয় `##` / `###` দিয়ে
- পয়েন্টগুলো `-` বুলেট, প্রয়োজনে এমোজি
- বানান/বাক্য ঠিক করো, অপ্রয়োজনীয় পুনরাবৃত্তি বাদ দাও
- দাম/টাকা/আইটেমের হিসাব থাকলে শেষে একটি "## 🧮 হিসাব" অংশে
  প্রতিটা আইটেম `- আইটেম নাম ৳দাম` আকারে দিও
- শুধু ডিজাইন করা নোটটা দাও — কোনো ব্যাখ্যা বা কোড-ফেন্স নয়
''';

/// Online provider (Gemini/ChatGPT) — enhance/design দুটোই।
class OnlineAiProvider implements AiProvider {
  final String provider;
  final String apiKey;

  const OnlineAiProvider({required this.provider, required this.apiKey});

  bool get isConfigured => apiKey.isNotEmpty;

  Future<String> design(String raw) async {
    final t = raw.trim();
    if (!isConfigured || t.isEmpty) return raw;
    try {
      final r = await AiCaller.call(
        provider: provider,
        apiKey: apiKey,
        system: _designSystem,
        prompt: raw,
        task: 'নোট সাজানো',
        temperature: 0.4,
      );
      return r.text.isEmpty ? raw : r.text;
    } catch (_) {
      return raw;
    }
  }

  @override
  Future<EnhanceResult> enhance(String raw) async {
    const offline = OfflineAiProvider();
    if (!isConfigured) return offline.enhance(raw);
    try {
      final r = await AiCaller.call(
        provider: provider,
        apiKey: apiKey,
        system: provider == AiSettings.openai
            ? _treeSystemOpenAi
            : _treeSystemGemini,
        prompt: raw,
        task: 'নোট সাজানো',
        jsonMode: true,
        temperature: 0.3,
      );
      final map = _TreeJson.extract(r.text);
      if (map == null) return await offline.enhance(raw);
      final tree = _TreeJson.treeFromMap(map);
      if (tree == null) return await offline.enhance(raw);
      final fixes = (map['fixes'] is List)
          ? (map['fixes'] as List)
                .whereType<List>()
                .where((e) => e.length >= 2 && e[0] is String && e[1] is String)
                .map((e) => TextFix(e[0] as String, e[1] as String))
                .toList()
          : <TextFix>[];
      final learnedEmoji = (map['learned_emoji'] is List)
          ? (map['learned_emoji'] as List)
                .whereType<List>()
                .where((e) => e.length >= 2 && e[0] is String && e[1] is String)
                .map((e) => MapEntry(e[0] as String, e[1] as String))
                .toList()
          : <MapEntry<String, String>>[];
      if (fixes.isNotEmpty) await AiFixStore.rememberFixes(fixes);
      if (learnedEmoji.isNotEmpty) {
        await AiFixStore.rememberEmojis(learnedEmoji);
      }
      final n = TextNormalizer.run(raw, learned: AiFixStore.learnedWords);
      return EnhanceResult(
        normalized: n,
        tree: tree,
        usedOnline: true,
        source: provider,
      );
    } catch (_) {
      return await offline.enhance(raw);
    }
  }
}

/// পুরোনো নাম — অন্য জায়গায় ব্যবহার থাকলে যেন না ভাঙে।
typedef OnlineGeminiAiProvider = OnlineAiProvider;
typedef OnlineOpenAiProvider = OnlineAiProvider;

class _TreeJson {
  const _TreeJson._();

  static Map<String, dynamic>? extract(String raw) {
    var t = raw.trim();
    if (t.startsWith('```')) {
      t = t
          .replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '')
          .replaceFirst(RegExp(r'```\s*$'), '');
    }
    final start = t.indexOf('{');
    final end = t.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final d = jsonDecode(t.substring(start, end + 1));
      return d is Map<String, dynamic> ? d : null;
    } catch (_) {
      return null;
    }
  }

  static TreeBlueprint? treeFromMap(Map<String, dynamic>? map) {
    if (map == null) return null;
    final title = (map['title'] as String?)?.trim() ?? '';
    final titleEmoji = (map['title_emoji'] as String?) ?? '📌';
    return TreeBlueprint(
      title: title.isEmpty ? 'নোট' : title,
      titleEmoji: titleEmoji.isEmpty ? '📌' : titleEmoji,
      nodes: nodesFromList(map['nodes']),
      fixCount: 0,
      wasEmpty: false,
    );
  }

  static List<TreeNode> nodesFromList(dynamic list) {
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map<TreeNode?>((m) {
          final text = (m['text'] as String?)?.trim() ?? '';
          if (text.isEmpty) return null;
          final emo = m['emoji'] as String?;
          final emoji = (emo == null || emo.isEmpty)
              ? EmojiIntent.pick(text)
              : emo;
          return TreeNode(
            text: text,
            emoji: emoji,
            children: nodesFromList(m['children']),
          );
        })
        .whereType<TreeNode>()
        .toList();
  }
}

/// AI ব্যবহারের প্রস্তুতি — পর্দায় বার্তা দেখাতে।
enum AiReadiness { ready, onlineOff, noKey }

class AiEnhancer {
  AiEnhancer._();

  static const _geminiEnv = String.fromEnvironment('LIFEOS_GEMINI_KEY');
  static const _openAiEnv = String.fromEnvironment('LIFEOS_OPENAI_KEY');

  static String providerName(String provider) =>
      provider == AiSettings.openai ? 'ChatGPT' : 'Gemini';

  /// Key-এর উৎস: সরাসরি দেওয়া → সুরক্ষিত জায়গা → পুরোনো build key।
  static Future<String> resolveKey(String provider, {String? explicit}) async {
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final stored = await AiKeyStore.read(provider);
    if (stored.isNotEmpty) return stored;
    return provider == AiSettings.openai ? _openAiEnv : _geminiEnv;
  }

  static Future<AiReadiness> readiness() async {
    if (!AiSettings.onlineEnabled) return AiReadiness.onlineOff;
    final key = await resolveKey(AiSettings.provider);
    return key.isEmpty ? AiReadiness.noKey : AiReadiness.ready;
  }

  static Future<EnhanceResult> enhance(
    String raw, {
    bool allowOnline = false,
    String? geminiKey,
    String? openAiKey,
  }) async {
    await AiFixStore.init();
    if (allowOnline && AiSettings.onlineEnabled) {
      final provider = AiSettings.provider;
      final key = await resolveKey(
        provider,
        explicit: provider == AiSettings.openai ? openAiKey : geminiKey,
      );
      if (key.isNotEmpty) {
        return OnlineAiProvider(provider: provider, apiKey: key).enhance(raw);
      }
    }
    return const OfflineAiProvider().enhance(raw);
  }

  static Future<String> design(
    String raw, {
    String? geminiKey,
    String? openAiKey,
  }) async {
    await AiFixStore.init();
    if (AiSettings.onlineEnabled) {
      final provider = AiSettings.provider;
      final key = await resolveKey(
        provider,
        explicit: provider == AiSettings.openai ? openAiKey : geminiKey,
      );
      if (key.isNotEmpty) {
        return OnlineAiProvider(provider: provider, apiKey: key).design(raw);
      }
    }
    return raw;
  }

  /// যেকোনো কাজের জন্য লেখা-উত্তর। প্রস্তুত না থাকলে null,
  /// ব্যর্থ হলে AiCallException (বাংলা বার্তাসহ)।
  static Future<AiCallResult?> completeText(
    String system,
    String prompt, {
    required String task,
    bool jsonMode = false,
    double temperature = 0.35,
  }) async {
    if (!AiSettings.onlineEnabled) return null;
    final provider = AiSettings.provider;
    final key = await resolveKey(provider);
    if (key.isEmpty) return null;
    return AiCaller.call(
      provider: provider,
      apiKey: key,
      system: system,
      prompt: prompt,
      task: task,
      jsonMode: jsonMode,
      temperature: temperature,
    );
  }

  static Future<String?> completeJson(
    String system,
    String prompt, {
    String? geminiKey,
    String? openAiKey,
    String task = 'অন্যান্য AI কাজ',
  }) async {
    await AiFixStore.init();
    if (!AiSettings.onlineEnabled) return null;
    final provider = AiSettings.provider;
    final key = await resolveKey(
      provider,
      explicit: provider == AiSettings.openai ? openAiKey : geminiKey,
    );
    if (key.isEmpty) return null;
    try {
      final r = await AiCaller.call(
        provider: provider,
        apiKey: key,
        system: system,
        prompt: prompt,
        task: task,
        jsonMode: true,
      );
      return r.text;
    } catch (_) {
      return null;
    }
  }

  /// সংযোগ পরীক্ষা — ছোট্ট একটা ডাক। সফল হলে null, ব্যর্থ হলে বাংলা কারণ।
  static Future<String?> testConnection(String provider, {String? key}) async {
    final k = await resolveKey(provider, explicit: key);
    if (k.isEmpty) {
      return '${providerName(provider)} key বসানো হয়নি — আগে key বসান।';
    }
    try {
      await AiCaller.call(
        provider: provider,
        apiKey: k,
        system: 'Reply with only: OK',
        prompt: 'OK?',
        task: 'সংযোগ পরীক্ষা',
        temperature: 0,
      );
      return null;
    } on AiCallException catch (e) {
      return e.message;
    } catch (_) {
      return 'সংযোগ পরীক্ষা হয়নি — আবার চেষ্টা করুন।';
    }
  }
}

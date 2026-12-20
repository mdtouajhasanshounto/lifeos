import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../services/ai_enhancer.dart';
import '../models/collection_item.dart';
import '../models/metadata_keys.dart';

/// লিংক/QR/লেখা থেকে দ্রুত আইটেম বানানোর খসড়া।
///
/// সব parse logic pure function — নেট ছাড়াই test করা যায়। আসল fetch
/// শুধু [CollectionQuickAdd.fetchLink] করে, ব্যর্থ হলে খসড়া তবু থাকে।
class QuickAddDraft {
  const QuickAddDraft({
    required this.title,
    this.subtitle,
    this.description,
    this.imageUrl,
    this.externalUrl,
    this.suggestedCategoryId,
    this.tags = const <String>[],
    this.metadata = const <String, dynamic>{},
    this.source = 'manual',
  });

  final String title;
  final String? subtitle;
  final String? description;

  /// দূরের ছবির লিংক — সংরক্ষণের সময় ডাউনলোড করে cover বানানো হয়।
  final String? imageUrl;
  final String? externalUrl;

  /// builtin category id (`book`, `movie`, ...) — নিশ্চিত না হলে null।
  final String? suggestedCategoryId;
  final List<String> tags;
  final Map<String, dynamic> metadata;

  /// `link | scan | ai | text`
  final String source;

  QuickAddDraft copyWith({
    String? title,
    String? subtitle,
    String? description,
    String? imageUrl,
    String? suggestedCategoryId,
    List<String>? tags,
    Map<String, dynamic>? metadata,
  }) => QuickAddDraft(
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    description: description ?? this.description,
    imageUrl: imageUrl ?? this.imageUrl,
    externalUrl: externalUrl,
    suggestedCategoryId: suggestedCategoryId ?? this.suggestedCategoryId,
    tags: tags ?? this.tags,
    metadata: metadata ?? this.metadata,
    source: source,
  );
}

/// একই জিনিস আগে থেকে আছে কিনা তার প্রমাণ।
class DuplicateHit {
  const DuplicateHit(this.item, this.reason, this.score);

  final CollectionItem item;

  /// `url | isbn | barcode | title`
  final String reason;

  /// 0..1 — 1 মানে হুবহু একই।
  final double score;
}

class CollectionQuickAdd {
  CollectionQuickAdd._();

  static final _urlPattern = RegExp(r'https?://[^\s<>"\)\]]+');
  static final _isbnPattern = RegExp(
    r'\b97[89][-\s]?(?:\d[-\s]?){9}\d\b|\b\d{9}[\dXx]\b',
  );

  // ---------------------------------------------------------------------------
  // লিংক চেনা
  // ---------------------------------------------------------------------------

  /// লেখার ভেতর থেকে প্রথম লিংক বের করে।
  static String? extractUrl(String text) {
    final match = _urlPattern.firstMatch(text.trim());
    if (match == null) return null;
    var url = match.group(0)!;
    // বাক্যের শেষের যতিচিহ্ন লিংকের অংশ নয়।
    while (url.isNotEmpty &&
        !RegExp(r'[A-Za-z0-9/_~%#@&=+\-]').hasMatch(url[url.length - 1])) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// YouTube ভিডিও id — watch, youtu.be, shorts, live, embed সব ধরে।
  static String? youtubeId(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (host == 'youtu.be') {
      final id = uri.pathSegments.isEmpty ? '' : uri.pathSegments.first;
      return id.isEmpty ? null : id;
    }
    if (!host.endsWith('youtube.com')) return null;
    final v = uri.queryParameters['v'];
    if (v != null && v.isNotEmpty) return v;
    final parts = uri.pathSegments;
    if (parts.length >= 2 &&
        const {'shorts', 'live', 'embed', 'v'}.contains(parts.first)) {
      return parts[1].isEmpty ? null : parts[1];
    }
    return null;
  }

  static String youtubeThumbnail(String videoId) =>
      'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';

  /// লিংক দেখে category অনুমান — নিশ্চিত না হলে null (ব্যবহারকারী বাছবে)।
  static String? guessCategory(String url) {
    final host = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    if (host.isEmpty) return null;
    if (host.endsWith('youtube.com') || host == 'youtu.be') return 'movie';
    if (host.contains('goodreads.') ||
        host.contains('rokomari.') ||
        host.contains('books.google.') ||
        host.contains('openlibrary.')) {
      return 'book';
    }
    if (host.contains('imdb.') ||
        host.contains('themoviedb.') ||
        host.contains('netflix.')) {
      return 'movie';
    }
    if (host.contains('myanimelist.') || host.contains('anilist.')) {
      return 'anime';
    }
    if (host.contains('spotify.') ||
        host.contains('soundcloud.') ||
        host.contains('music.youtube.')) {
      return 'music';
    }
    if (host.contains('udemy.') ||
        host.contains('coursera.') ||
        host.contains('khanacademy.')) {
      return 'course';
    }
    if (host.contains('store.steampowered.') ||
        host.contains('play.google.') ||
        host.contains('apps.apple.')) {
      return 'game';
    }
    return null;
  }

  /// HTML থেকে OpenGraph / title বের করে। নেট ছাড়া pure parse।
  static QuickAddDraft parseHtml(String html, String url) {
    String? meta(String property) {
      final patterns = [
        RegExp(
          '<meta[^>]+property=["\']$property["\'][^>]+content=["\']([^"\']*)["\']',
          caseSensitive: false,
        ),
        RegExp(
          '<meta[^>]+content=["\']([^"\']*)["\'][^>]+property=["\']$property["\']',
          caseSensitive: false,
        ),
        RegExp(
          '<meta[^>]+name=["\']$property["\'][^>]+content=["\']([^"\']*)["\']',
          caseSensitive: false,
        ),
      ];
      for (final pattern in patterns) {
        final value = pattern.firstMatch(html)?.group(1)?.trim();
        if (value != null && value.isNotEmpty) return _decodeEntities(value);
      }
      return null;
    }

    var title = meta('og:title') ?? meta('twitter:title');
    if (title == null) {
      final raw = RegExp(
        r'<title[^>]*>([^<]*)</title>',
        caseSensitive: false,
      ).firstMatch(html)?.group(1);
      if (raw != null && raw.trim().isNotEmpty) {
        title = _decodeEntities(raw.trim());
      }
    }
    final site = meta('og:site_name');
    if (title != null && site != null) {
      var cleanTitle = title;
      // "নাম | YouTube" ধরনের শেষের site নাম কেটে ফেলা হয়।
      for (final sep in [' | ', ' - ', ' – ', ' — ']) {
        final suffix = '$sep$site';
        if (cleanTitle.toLowerCase().endsWith(suffix.toLowerCase())) {
          cleanTitle = cleanTitle
              .substring(0, cleanTitle.length - suffix.length)
              .trim();
          title = cleanTitle;
          break;
        }
      }
    }

    var image = meta('og:image') ?? meta('twitter:image');
    if (image != null) {
      image = Uri.tryParse(url)?.resolve(image).toString() ?? image;
    }
    final yt = youtubeId(url);
    image ??= yt == null ? null : youtubeThumbnail(yt);

    return QuickAddDraft(
      title: (title == null || title.isEmpty) ? _hostTitle(url) : title,
      subtitle: site,
      description: meta('og:description') ?? meta('description'),
      imageUrl: image,
      externalUrl: url,
      suggestedCategoryId: guessCategory(url),
      metadata: {MetadataKeys.externalUrl: url},
      source: 'link',
    );
  }

  static String _hostTitle(String url) {
    final host = Uri.tryParse(url)?.host ?? url;
    return host.replaceFirst(RegExp(r'^www\.'), '');
  }

  static String _decodeEntities(String raw) => raw
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// লিংক fetch করে খসড়া বানায়। নেট না থাকলে/ব্যর্থ হলে শুধু লিংক
  /// থেকেই খসড়া ফেরত আসে — যোগ করা আটকায় না।
  static Future<QuickAddDraft> fetchLink(
    String url, {
    http.Client? client,
  }) async {
    final yt = youtubeId(url);
    final fallback = QuickAddDraft(
      title: _hostTitle(url),
      imageUrl: yt == null ? null : youtubeThumbnail(yt),
      externalUrl: url,
      suggestedCategoryId: guessCategory(url),
      metadata: {MetadataKeys.externalUrl: url},
      source: 'link',
    );
    try {
      final response = await (client ?? http.Client())
          .get(
            Uri.parse(url),
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/120 Mobile Safari/537.36',
              'Accept-Language': 'bn,en;q=0.8',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 400) {
        return fallback;
      }
      final html = utf8.decode(response.bodyBytes, allowMalformed: true);
      // পুরো পাতা parse করার দরকার নেই — head অংশই যথেষ্ট।
      final head = html.length > 200000 ? html.substring(0, 200000) : html;
      return parseHtml(head, url);
    } catch (_) {
      return fallback;
    }
  }

  // ---------------------------------------------------------------------------
  // QR / barcode
  // ---------------------------------------------------------------------------

  /// Scan করা লেখা থেকে খসড়া: লিংক হলে লিংক-খসড়া, ISBN হলে বই,
  /// নইলে লেখাটাই শিরোনাম।
  static QuickAddDraft fromScan(String raw) {
    final text = raw.trim();
    final url = extractUrl(text);
    if (url != null && url.length >= text.length - 2) {
      final yt = youtubeId(url);
      return QuickAddDraft(
        title: _hostTitle(url),
        imageUrl: yt == null ? null : youtubeThumbnail(yt),
        externalUrl: url,
        suggestedCategoryId: guessCategory(url),
        metadata: {MetadataKeys.externalUrl: url},
        source: 'scan',
      );
    }
    final isbn = extractIsbn(text);
    if (isbn != null) {
      return QuickAddDraft(
        title: 'ISBN $isbn',
        suggestedCategoryId: 'book',
        metadata: {MetadataKeys.isbn: isbn, 'barcode': text},
        source: 'scan',
      );
    }
    final digits = text.replaceAll(RegExp(r'[\s-]'), '');
    if (RegExp(r'^\d{8,14}$').hasMatch(digits)) {
      return QuickAddDraft(
        title: 'বারকোড $digits',
        metadata: {'barcode': digits},
        source: 'scan',
      );
    }
    return QuickAddDraft(title: text, source: 'scan');
  }

  static String? extractIsbn(String text) {
    final match = _isbnPattern.firstMatch(text);
    if (match == null) return null;
    final cleaned = match.group(0)!.replaceAll(RegExp(r'[-\s]'), '');
    return cleaned.length == 10 || cleaned.length == 13 ? cleaned : null;
  }

  // ---------------------------------------------------------------------------
  // এলোমেলো লেখা → সাজানো খসড়া (AI, না হলে local নিয়ম)
  // ---------------------------------------------------------------------------

  /// Local নিয়মে সাজানো: লিংক, #ট্যাগ, বছর, প্রথম লাইন শিরোনাম।
  static QuickAddDraft organizeLocally(String raw) {
    final text = raw.trim();
    final url = extractUrl(text);
    final tags = RegExp(r'#([^\s#]+)')
        .allMatches(text)
        .map((m) => m.group(1)!)
        .toSet()
        .toList();
    var body = text.replaceAll(RegExp(r'#[^\s#]+'), '');
    if (url != null) body = body.replaceAll(url, '');
    final lines = body
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    var title = lines.isEmpty ? 'শিরোনামহীন' : lines.first;
    final rest = lines.length > 1 ? lines.sublist(1).join('\n') : null;

    final metadata = <String, dynamic>{};
    if (url != null) metadata[MetadataKeys.externalUrl] = url;
    final isbn = extractIsbn(text);
    if (isbn != null) metadata[MetadataKeys.isbn] = isbn;
    final asciiText = text.replaceAllMapped(
      RegExp(r'[০-৯]'),
      (m) => '${'০১২৩৪৫৬৭৮৯'.indexOf(m.group(0)!)}',
    );
    final year = RegExp(r'\b(19|20)\d{2}\b').firstMatch(asciiText)?.group(0);
    if (year != null) metadata[MetadataKeys.releaseYear] = int.parse(year);

    // "নাম — লেখক" ধরনের লেখায় দ্বিতীয় অংশ subtitle।
    String? subtitle;
    for (final sep in [' — ', ' – ', ' - ']) {
      final at = title.indexOf(sep);
      if (at > 0 && title.length - at - sep.length >= 2) {
        subtitle = title.substring(at + sep.length).trim();
        title = title.substring(0, at).trim();
        break;
      }
    }

    return QuickAddDraft(
      title: title,
      subtitle: subtitle,
      description: rest,
      externalUrl: url,
      imageUrl: url == null
          ? null
          : (youtubeId(url) == null ? null : youtubeThumbnail(youtubeId(url)!)),
      suggestedCategoryId: isbn != null
          ? 'book'
          : (url == null ? null : guessCategory(url)),
      tags: tags,
      metadata: metadata,
      source: 'text',
    );
  }

  static const _aiSystem = '''
You organize messy text into one personal-collection item for a Bengali app.
Return ONLY one JSON object, no markdown:
{"title":"...","subtitle":"...","category":"book|movie|series|game|anime|music|course|document|gadget|place|memory|null","tags":["..."],"description":"২-৩ বাক্যের বাংলা বর্ণনা"}
Rules: title from the text, never invent facts; tags max 5, short; omit unknown fields with null.
''';

  /// AI দিয়ে সাজানো; AI বন্ধ/ব্যর্থ হলে local নিয়মেই খসড়া আসে।
  static Future<QuickAddDraft> organizeWithAi(String raw) async {
    final local = organizeLocally(raw);
    try {
      final answer = await AiEnhancer.completeJson(_aiSystem, raw.trim(), task: 'Collection যোগ');
      if (answer == null) return local;
      final parsed = parseAiOrganize(answer, local);
      return parsed ?? local;
    } catch (_) {
      return local;
    }
  }

  /// AI উত্তর যাচাই — ভুল আকার হলে null (local খসড়াই থাকবে)।
  static QuickAddDraft? parseAiOrganize(String raw, QuickAddDraft local) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    Map<String, dynamic> map;
    try {
      final decoded = jsonDecode(raw.substring(start, end + 1));
      if (decoded is! Map<String, dynamic>) return null;
      map = decoded;
    } catch (_) {
      return null;
    }
    String? clean(dynamic v, int max) {
      if (v is! String) return null;
      final text = v.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) return null;
      return text.length <= max ? text : text.substring(0, max);
    }

    const known = {
      'book',
      'movie',
      'series',
      'game',
      'anime',
      'music',
      'course',
      'document',
      'gadget',
      'place',
      'memory',
    };
    final category = clean(map['category'], 20);
    final rawTags = map['tags'];
    final tags = rawTags is List
        ? rawTags.map((t) => clean(t, 30)).whereType<String>().take(5).toList()
        : local.tags;
    return QuickAddDraft(
      title: clean(map['title'], 160) ?? local.title,
      subtitle: clean(map['subtitle'], 120) ?? local.subtitle,
      description: clean(map['description'], 1200) ?? local.description,
      imageUrl: local.imageUrl,
      externalUrl: local.externalUrl,
      suggestedCategoryId: (category != null && known.contains(category))
          ? category
          : local.suggestedCategoryId,
      tags: tags.isEmpty ? local.tags : tags,
      metadata: local.metadata,
      source: 'ai',
    );
  }

  // ---------------------------------------------------------------------------
  // Duplicate ধরা
  // ---------------------------------------------------------------------------

  /// শিরোনাম মেলানোর জন্য সরল রূপ: ছোট হাতের, যতিচিহ্ন/অতিরিক্ত ফাঁক বাদ।
  static String normalizeTitle(String title) => title
      .toLowerCase()
      .replaceAll(RegExp(r'[\p{P}\p{S}]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _normalizeUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return url.trim().toLowerCase();
    final yt = youtubeId(url);
    if (yt != null) return 'youtube:$yt';
    final path = uri.path.replaceAll(RegExp(r'/+$'), '');
    return '${uri.host.toLowerCase()}$path';
  }

  /// শব্দ মিলের অনুপাত (Jaccard) — 0..1।
  static double titleSimilarity(String a, String b) {
    final left = normalizeTitle(a)
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toSet();
    final right = normalizeTitle(b)
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toSet();
    if (left.isEmpty || right.isEmpty) return 0;
    final shared = left.intersection(right).length;
    final union = left.union(right).length;
    final jaccard = shared / union;
    // একটা নাম আরেকটার ভেতরে থাকলে (শেষে "বই" যোগের মতো) শক্ত মিল।
    final aNorm = normalizeTitle(a);
    final bNorm = normalizeTitle(b);
    final contained =
        aNorm.length >= 4 &&
        bNorm.length >= 4 &&
        (aNorm.contains(bNorm) || bNorm.contains(aNorm));
    return contained && jaccard < 0.85 ? 0.85 : jaccard;
  }

  /// খসড়া/শিরোনামের সঙ্গে মিলে যাওয়া পুরনো আইটেম, শক্তিশালী মিল আগে।
  static List<DuplicateHit> findDuplicates({
    required Iterable<CollectionItem> items,
    required String title,
    String? externalUrl,
    String? isbn,
    String? barcode,
    String? excludeId,
  }) {
    final hits = <DuplicateHit>[];
    final wantedUrl = externalUrl == null ? null : _normalizeUrl(externalUrl);
    final wantedIsbn = isbn?.replaceAll(RegExp(r'[-\s]'), '');
    for (final item in items) {
      if (item.id == excludeId) continue;
      final itemUrl = item.metadataText(MetadataKeys.externalUrl);
      if (wantedUrl != null &&
          itemUrl != null &&
          _normalizeUrl(itemUrl) == wantedUrl) {
        hits.add(DuplicateHit(item, 'url', 1));
        continue;
      }
      final itemIsbn = item
          .metadataText(MetadataKeys.isbn)
          ?.replaceAll(RegExp(r'[-\s]'), '');
      if (wantedIsbn != null &&
          wantedIsbn.isNotEmpty &&
          itemIsbn == wantedIsbn) {
        hits.add(DuplicateHit(item, 'isbn', 1));
        continue;
      }
      final itemBarcode = item.metadataText('barcode');
      if (barcode != null && barcode.isNotEmpty && itemBarcode == barcode) {
        hits.add(DuplicateHit(item, 'barcode', 1));
        continue;
      }
      if (normalizeTitle(item.title) == normalizeTitle(title) &&
          title.trim().isNotEmpty) {
        hits.add(DuplicateHit(item, 'title', 1));
        continue;
      }
      final score = titleSimilarity(item.title, title);
      if (score >= 0.75) hits.add(DuplicateHit(item, 'title', score));
    }
    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits;
  }

  // ---------------------------------------------------------------------------
  // অগ্রগতি
  // ---------------------------------------------------------------------------

  /// যেকোনো আইটেমের অগ্রগতি শতাংশে (0..100, পূর্ণ সংখ্যা)।
  static int progressPercentOf(CollectionItem item) =>
      (item.progressRatio * 100).round().clamp(0, 100);

  /// শতাংশ বসালে status/completionDate-ও ঠিক হয়। Metadata-তে
  /// `progressPercent` থাকে যাতে সব category-তেই bar দেখায়; বই/সিরিজের
  /// নিজের হিসাব থাকলে সেটাই আগে (progressRatio-র নিয়ম)।
  static void applyProgressPercent(CollectionItem item, double percent) {
    final clamped = percent.clamp(0, 100).toDouble();
    item.setMetadata(MetadataKeys.progressPercent, clamped);
    if (clamped >= 100) {
      item.status = CollectionStatus.completed;
      item.completionDate ??= DateTime.now();
      item.startDate ??= DateTime.now();
    } else if (clamped > 0) {
      if (item.status == CollectionStatus.planned ||
          item.status == CollectionStatus.completed) {
        item.status = CollectionStatus.inProgress;
      }
      item.startDate ??= DateTime.now();
      item.completionDate = null;
    }
    item.touch();
  }
}

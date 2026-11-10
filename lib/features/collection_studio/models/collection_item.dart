import 'card_design.dart';

/// Lifecycle states shared by every category.
///
/// Stored as a stable string key, rendered through a Bengali label map so the
/// UI stays Bengali-first while the data stays language-neutral.
class CollectionStatus {
  CollectionStatus._();

  static const planned = 'planned';
  static const inProgress = 'inProgress';
  static const completed = 'completed';
  static const paused = 'paused';
  static const dropped = 'dropped';

  static const all = <String>[
    planned,
    inProgress,
    completed,
    paused,
    dropped,
  ];

  static String label(String status) {
    switch (status) {
      case inProgress:
        return 'চলছে';
      case completed:
        return 'সম্পন্ন';
      case paused:
        return 'বিরতিতে';
      case dropped:
        return 'বাদ দেওয়া';
      case planned:
      default:
        return 'পরিকল্পিত';
    }
  }

  static bool isFinished(String status) => status == completed;
}

/// A single watch / read / play / listen session.
class CollectionSession {
  final String id;

  /// `watch | read | play | listen | visit | progress`
  final String kind;

  final DateTime at;

  /// Pages read, minutes watched, episodes watched, ...
  final double? amount;

  /// Absolute position after this session (page 184, episode 7, ...).
  final double? position;

  final String? note;

  const CollectionSession({
    required this.id,
    required this.kind,
    required this.at,
    this.amount,
    this.position,
    this.note,
  });

  factory CollectionSession.fromMap(Map<dynamic, dynamic> map) =>
      CollectionSession(
        id: (map['id'] as String?) ?? '',
        kind: (map['kind'] as String?) ?? 'progress',
        at: _date(map['at']),
        amount: (map['amount'] as num?)?.toDouble(),
        position: (map['position'] as num?)?.toDouble(),
        note: map['note'] as String?,
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'kind': kind,
        'at': at.toIso8601String(),
        'amount': amount,
        'position': position,
        'note': note,
      };
}

/// A saved quote / highlight (mainly books and courses).
class CollectionQuote {
  final String id;
  final String text;
  final String? page;
  final DateTime addedAt;

  const CollectionQuote({
    required this.id,
    required this.text,
    this.page,
    required this.addedAt,
  });

  factory CollectionQuote.fromMap(Map<dynamic, dynamic> map) => CollectionQuote(
        id: (map['id'] as String?) ?? '',
        text: (map['text'] as String?) ?? '',
        page: map['page'] as String?,
        addedAt: _date(map['addedAt']),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'text': text,
        'page': page,
        'addedAt': addedAt.toIso8601String(),
      };
}

/// Where an item's metadata came from and whether the user confirmed it.
class MetadataVerification {
  /// `manual | ai | import | web`
  final String source;

  final String? url;
  final DateTime? fetchedAt;
  final bool verified;

  /// 0..1 — AI drafts start below 1.0 until the user confirms.
  final double? confidence;

  final String? note;

  const MetadataVerification({
    this.source = 'manual',
    this.url,
    this.fetchedAt,
    this.verified = false,
    this.confidence,
    this.note,
  });

  factory MetadataVerification.fromMap(Map<dynamic, dynamic> map) =>
      MetadataVerification(
        source: (map['source'] as String?) ?? 'manual',
        url: map['url'] as String?,
        fetchedAt: _dateOrNull(map['fetchedAt']),
        verified: (map['verified'] as bool?) ?? false,
        confidence: (map['confidence'] as num?)?.toDouble(),
        note: map['note'] as String?,
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'source': source,
        'url': url,
        'fetchedAt': fetchedAt?.toIso8601String(),
        'verified': verified,
        'confidence': confidence,
        'note': note,
      };

  MetadataVerification copyWith({bool? verified, double? confidence}) =>
      MetadataVerification(
        source: source,
        url: url,
        fetchedAt: fetchedAt,
        verified: verified ?? this.verified,
        confidence: confidence ?? this.confidence,
        note: note,
      );

  static const manual = MetadataVerification(source: 'manual', verified: true);
}

/// Universal, versioned collection item.
///
/// Every category shares this shape. Category-specific tracking lives in
/// [metadata] (see `MetadataKeys`) plus [sessions] / [quotes], so adding a new
/// category never requires a new model, table or screen.
class CollectionItem {
  static const int schemaVersion = 1;

  final String id;
  String categoryId;

  String title;
  String? subtitle;
  String? description;

  /// Absolute file path of the cover/poster (see `CollectionImageStore`).
  String? coverImagePath;

  /// Category-specific values; keys are `MetadataKeys` or custom field keys.
  Map<String, dynamic> metadata;

  List<String> tags;
  double? rating;
  bool favorite;
  String status;

  DateTime? startDate;
  DateTime? completionDate;

  String? review;
  String? notes;

  final DateTime createdAt;
  DateTime updatedAt;

  String? cardTemplateId;

  /// Inline editable card configuration for this item.
  CardDesign? cardDesign;

  MetadataVerification verification;

  List<CollectionSession> sessions;
  List<CollectionQuote> quotes;

  CollectionItem({
    required this.id,
    required this.categoryId,
    required this.title,
    this.subtitle,
    this.description,
    this.coverImagePath,
    Map<String, dynamic>? metadata,
    List<String>? tags,
    this.rating,
    this.favorite = false,
    this.status = CollectionStatus.planned,
    this.startDate,
    this.completionDate,
    this.review,
    this.notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.cardTemplateId,
    this.cardDesign,
    MetadataVerification? verification,
    List<CollectionSession>? sessions,
    List<CollectionQuote>? quotes,
  })  : metadata = metadata ?? <String, dynamic>{},
        tags = tags ?? <String>[],
        verification = verification ?? MetadataVerification.manual,
        sessions = sessions ?? <CollectionSession>[],
        quotes = quotes ?? <CollectionQuote>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  // ---------------------------------------------------------------------------
  // Serialisation
  // ---------------------------------------------------------------------------

  factory CollectionItem.fromMap(Map<dynamic, dynamic> map) {
    final rawMeta = map['metadata'];
    final rawDesign = map['cardDesign'];
    final rawVerification = map['verification'];
    return CollectionItem(
      id: (map['id'] as String?) ?? '',
      categoryId: (map['categoryId'] as String?) ?? '',
      title: (map['title'] as String?) ?? 'শিরোনামহীন',
      subtitle: map['subtitle'] as String?,
      description: map['description'] as String?,
      coverImagePath: map['coverImagePath'] as String?,
      metadata: rawMeta is Map
          ? rawMeta.map((k, v) => MapEntry('$k', v))
          : <String, dynamic>{},
      tags: _stringList(map['tags']),
      rating: (map['rating'] as num?)?.toDouble(),
      favorite: (map['favorite'] as bool?) ?? false,
      status: (map['status'] as String?) ?? CollectionStatus.planned,
      startDate: _dateOrNull(map['startDate']),
      completionDate: _dateOrNull(map['completionDate']),
      review: map['review'] as String?,
      notes: map['notes'] as String?,
      createdAt: _dateOrNull(map['createdAt']) ?? DateTime.now(),
      updatedAt: _dateOrNull(map['updatedAt']) ?? DateTime.now(),
      cardTemplateId: map['cardTemplateId'] as String?,
      cardDesign: rawDesign is Map
          ? CardDesign.fromMap(rawDesign)
          : null,
      verification: rawVerification is Map
          ? MetadataVerification.fromMap(rawVerification)
          : MetadataVerification.manual,
      sessions: _list(map['sessions'], CollectionSession.fromMap),
      quotes: _list(map['quotes'], CollectionQuote.fromMap),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'schemaVersion': schemaVersion,
        'id': id,
        'categoryId': categoryId,
        'title': title,
        'subtitle': subtitle,
        'description': description,
        'coverImagePath': coverImagePath,
        'metadata': metadata,
        'tags': tags,
        'rating': rating,
        'favorite': favorite,
        'status': status,
        'startDate': startDate?.toIso8601String(),
        'completionDate': completionDate?.toIso8601String(),
        'review': review,
        'notes': notes,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'cardTemplateId': cardTemplateId,
        'cardDesign': cardDesign?.toMap(),
        'verification': verification.toMap(),
        'sessions': sessions.map((s) => s.toMap()).toList(growable: false),
        'quotes': quotes.map((q) => q.toMap()).toList(growable: false),
      };

  // ---------------------------------------------------------------------------
  // Derived values
  // ---------------------------------------------------------------------------

  num? metadataNumber(String key) {
    final v = metadata[key];
    if (v is num) return v;
    if (v is String) return num.tryParse(v);
    return null;
  }

  String? metadataText(String key) {
    final v = metadata[key];
    if (v == null) return null;
    if (v is List) return v.join(', ');
    return v.toString();
  }

  /// Human-readable progress 0..1 for book / series / course / game items.
  ///
  /// Falls back to 1.0 for completed items and 0 otherwise, so the dashboard
  /// never divides by zero or shows `NaN`.
  double get progressRatio {
    final bookTotal = metadataNumber('totalPages');
    final bookCurrent = metadataNumber('currentPage');
    if (bookTotal != null && bookTotal > 0 && bookCurrent != null) {
      return (bookCurrent / bookTotal).clamp(0.0, 1.0);
    }

    final episodeTotal = metadataNumber('totalEpisodes');
    final episodeWatched = metadataNumber('watchedEpisodes');
    if (episodeTotal != null && episodeTotal > 0 && episodeWatched != null) {
      return (episodeWatched / episodeTotal).clamp(0.0, 1.0);
    }

    final lessonsTotal = metadataNumber('totalLessons');
    final lessonsDone = metadataNumber('completedLessons');
    if (lessonsTotal != null && lessonsTotal > 0 && lessonsDone != null) {
      return (lessonsDone / lessonsTotal).clamp(0.0, 1.0);
    }

    final gameProgress = metadataNumber('progressPercent');
    if (gameProgress != null) {
      return (gameProgress / 100).clamp(0.0, 1.0);
    }

    if (status == CollectionStatus.completed) return 1;
    return 0;
  }

  /// Bengali label for the progress bar, e.g. `১৮৪ / ৩২০ পৃষ্ঠা`.
  String? progressLabel(String categoryKey) {
    if (categoryKey == 'book') {
      final total = metadataNumber('totalPages');
      final current = metadataNumber('currentPage');
      if (total != null && current != null) {
        return '${current.toInt()} / ${total.toInt()} পৃষ্ঠা';
      }
    }
    if (categoryKey == 'series' || categoryKey == 'anime') {
      final total = metadataNumber('totalEpisodes');
      final watched = metadataNumber('watchedEpisodes');
      if (total != null && watched != null) {
        return '${watched.toInt()} / ${total.toInt()} পর্ব';
      }
    }
    if (categoryKey == 'game') {
      final p = metadataNumber('progressPercent');
      if (p != null) return '${p.toInt()}% সম্পন্ন';
    }
    if (categoryKey == 'course' || categoryKey == 'document') {
      final total = metadataNumber('totalLessons');
      final done = metadataNumber('completedLessons');
      if (total != null && done != null) {
        return '${done.toInt()} / ${total.toInt()} পাঠ';
      }
    }
    return null;
  }

  /// Total minutes spent from logged sessions (watch / play / listen).
  int get loggedMinutes {
    var total = 0.0;
    for (final s in sessions) {
      if (s.amount == null) continue;
      if (s.kind == 'watch' || s.kind == 'play' || s.kind == 'listen') {
        total += s.amount!;
      }
    }
    return total.round();
  }

  bool get hasCover => coverImagePath != null && coverImagePath!.isNotEmpty;

  // ---------------------------------------------------------------------------
  // Mutation helpers (models are mutable maps of primitives — repositories
  // write `toMap()` back into Hive after calling these).
  // ---------------------------------------------------------------------------

  void touch() => updatedAt = DateTime.now();

  void setMetadata(String key, dynamic value) {
    if (value == null) {
      metadata.remove(key);
    } else {
      metadata[key] = value;
    }
    touch();
  }

  /// Clones this item with a fresh identity (used by "Duplicate").
  CollectionItem duplicate({required String newId}) {
    final clone = CollectionItem.fromMap(toMap());
    return CollectionItem(
      id: newId,
      categoryId: clone.categoryId,
      title: '${clone.title} (কপি)',
      subtitle: clone.subtitle,
      description: clone.description,
      coverImagePath: clone.coverImagePath,
      metadata: Map<String, dynamic>.from(clone.metadata),
      tags: List<String>.from(clone.tags),
      rating: clone.rating,
      favorite: false,
      status: clone.status,
      startDate: clone.startDate,
      completionDate: clone.completionDate,
      review: clone.review,
      notes: clone.notes,
      cardTemplateId: clone.cardTemplateId,
      cardDesign: clone.cardDesign,
      verification: clone.verification,
      sessions: List<CollectionSession>.from(clone.sessions),
      quotes: List<CollectionQuote>.from(clone.quotes),
    );
  }

  CollectionItem copyWith({
    String? categoryId,
    String? title,
    String? subtitle,
    String? description,
    String? coverImagePath,
    bool clearCover = false,
    Map<String, dynamic>? metadata,
    List<String>? tags,
    double? rating,
    bool clearRating = false,
    bool? favorite,
    String? status,
    DateTime? startDate,
    bool clearStartDate = false,
    DateTime? completionDate,
    bool clearCompletionDate = false,
    String? review,
    String? notes,
    String? cardTemplateId,
    CardDesign? cardDesign,
    bool clearCardDesign = false,
    MetadataVerification? verification,
    List<CollectionSession>? sessions,
    List<CollectionQuote>? quotes,
  }) =>
      CollectionItem(
        id: id,
        categoryId: categoryId ?? this.categoryId,
        title: title ?? this.title,
        subtitle: subtitle ?? this.subtitle,
        description: description ?? this.description,
        coverImagePath: clearCover ? null : (coverImagePath ?? this.coverImagePath),
        metadata: metadata ?? Map<String, dynamic>.from(this.metadata),
        tags: tags ?? List<String>.from(this.tags),
        rating: clearRating ? null : (rating ?? this.rating),
        favorite: favorite ?? this.favorite,
        status: status ?? this.status,
        startDate: clearStartDate ? null : (startDate ?? this.startDate),
        completionDate:
            clearCompletionDate ? null : (completionDate ?? this.completionDate),
        review: review ?? this.review,
        notes: notes ?? this.notes,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
        cardTemplateId: cardTemplateId ?? this.cardTemplateId,
        cardDesign: clearCardDesign ? null : (cardDesign ?? this.cardDesign),
        verification: verification ?? this.verification,
        sessions: sessions ?? List<CollectionSession>.from(this.sessions),
        quotes: quotes ?? List<CollectionQuote>.from(this.quotes),
      );
}

// -----------------------------------------------------------------------------
// Private helpers
// -----------------------------------------------------------------------------

DateTime _date(dynamic raw) => _dateOrNull(raw) ?? DateTime.now();

DateTime? _dateOrNull(dynamic raw) {
  if (raw is DateTime) return raw;
  if (raw is String) return DateTime.tryParse(raw);
  if (raw is num) return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
  return null;
}

List<String> _stringList(dynamic raw) => raw is List
    ? raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
    : <String>[];

List<T> _list<T>(dynamic raw, T Function(Map<dynamic, dynamic>) build) =>
    raw is List
        ? raw.whereType<Map>().map(build).toList(growable: true)
        : <T>[];

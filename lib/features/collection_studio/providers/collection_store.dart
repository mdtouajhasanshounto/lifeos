import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/card_design.dart';
import '../models/card_template.dart';
import '../models/category_field.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../models/metadata_keys.dart';
import '../repositories/category_repository.dart';
import '../repositories/item_repository.dart';
import '../repositories/template_repository.dart';
import '../services/collection_image_store.dart';
import '../services/collection_quick_add.dart';
import '../services/collection_stats.dart';

/// Single source of truth for Collection Studio screens.
///
/// Wraps the three Hive repositories, keeps an in-memory snapshot for cheap
/// list building, and exposes the write operations the UI needs. Every mutation
/// goes through the repository so Hive stays authoritative.
class CollectionStore extends ChangeNotifier {
  final CategoryRepository categories;
  final ItemRepository items;
  final TemplateRepository templates;

  late List<CollectionCategory> _categories;
  late List<CollectionItem> _items;
  late List<CardTemplate> _templates;

  bool _disposed = false;

  CollectionStore({
    required this.categories,
    required this.items,
    required this.templates,
  }) {
    _reload();
    categories.changes.addListener(_onStorageChanged);
    items.changes.addListener(_onStorageChanged);
    templates.changes.addListener(_onStorageChanged);
  }

  static Future<CollectionStore> open() async {
    final categoryRepo = await CategoryRepository.open();
    final itemRepo = await ItemRepository.open();
    final templateRepo = await TemplateRepository.open();
    return CollectionStore(
      categories: categoryRepo,
      items: itemRepo,
      templates: templateRepo,
    );
  }

  // ---------------------------------------------------------------------------
  // Read models
  // ---------------------------------------------------------------------------

  List<CollectionCategory> get allCategories =>
      List<CollectionCategory>.unmodifiable(_categories);

  List<CollectionCategory> get visibleCategories =>
      _categories.where((c) => !c.archived).toList(growable: false);

  List<CollectionCategory> get archivedCategories =>
      _categories.where((c) => c.archived).toList(growable: false);

  List<CollectionItem> get allItems =>
      List<CollectionItem>.unmodifiable(_items);

  List<CardTemplate> get allTemplates =>
      List<CardTemplate>.unmodifiable(_templates);

  CollectionStats get stats =>
      CollectionStats.compute(items: _items, categories: _categories);

  CollectionCategory? categoryById(String? id) {
    if (id == null) return null;
    for (final c in _categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  CollectionItem? itemById(String? id) {
    if (id == null) return null;
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  List<CollectionItem> itemsFor(String categoryId) =>
      _items.where((i) => i.categoryId == categoryId).toList(growable: false);

  List<CardTemplate> templatesFor(String categoryId) => _templates
      .where((t) => t.categoryKey == null || t.categoryKey == categoryId)
      .toList(growable: false);

  CardTemplate? templateById(String? id) {
    if (id == null) return null;
    for (final t in _templates) {
      if (t.id == id) return t;
    }
    return null;
  }

  List<CollectionItem> query(CollectionQuery query) => items.query(query);

  // ---------------------------------------------------------------------------
  // Categories
  // ---------------------------------------------------------------------------

  Future<CollectionCategory> createCategory({
    required String name,
    String iconKey = 'folder',
    int colorValue = 0xFFFF3B5C,
    List<CategoryField> fields = const <CategoryField>[],
  }) async {
    final category = CollectionCategory(
      id: const Uuid().v4(),
      name: name.trim().isEmpty ? 'নতুন কালেকশন' : name.trim(),
      iconKey: iconKey,
      colorValue: colorValue,
      sortOrder: CollectionCategory.nextSortOrder(_categories),
      fields: List<CategoryField>.from(fields),
    );
    await categories.save(category);
    _reload();
    return category;
  }

  Future<void> updateCategory(CollectionCategory category) async {
    await categories.save(category);
    _reload();
  }

  Future<void> archiveCategory(String id, {bool archived = true}) async {
    await categories.archive(id, archived);
    _reload();
  }

  Future<void> deleteCategory(String id, {bool deleteItems = false}) async {
    final category = categoryById(id);
    if (category == null) return;
    if (deleteItems) {
      await items.deleteByCategory(id);
    }
    await categories.deleteOrArchive(category);
    _reload();
  }

  Future<void> reorderCategories(List<String> orderedIds) async {
    await categories.reorder(orderedIds);
    _reload();
  }

  // ---------------------------------------------------------------------------
  // Items
  // ---------------------------------------------------------------------------

  Future<CollectionItem> createItem({
    required String categoryId,
    required String title,
    String? subtitle,
    String? coverImagePath,
    String status = CollectionStatus.planned,
    Map<String, dynamic> metadata = const <String, dynamic>{},
    List<String> tags = const <String>[],
    String? cardTemplateId,
  }) async {
    final category = categoryById(categoryId);
    final templateId = cardTemplateId ?? category?.defaultTemplateId;
    final item = await items.create(
      categoryId: categoryId,
      title: title,
      subtitle: subtitle,
      coverImagePath: coverImagePath,
      status: status,
      metadata: metadata,
      tags: tags,
      cardTemplateId: templateId,
    );
    await applyTemplateToItem(item, templateById(templateId), save: false);
    await items.save(item);
    _reload();
    return item;
  }

  Future<void> saveItem(CollectionItem item) async {
    await items.save(item);
    _reload();
  }

  Future<void> deleteItem(String id) async {
    await items.delete(id);
    _reload();
  }

  /// মুছে ফেলা আইটেম ফেরত আনে (undo) — একই id, একই সব তথ্য।
  Future<void> restoreItem(CollectionItem item) async {
    await items.putMap(item.id, item.toMap());
    _reload();
  }

  /// খসড়া/শিরোনামের duplicate খোঁজে — যোগ করার আগেই সতর্ক করতে।
  List<DuplicateHit> duplicatesFor({
    required String title,
    String? externalUrl,
    String? isbn,
    String? barcode,
    String? excludeId,
  }) => CollectionQuickAdd.findDuplicates(
    items: _items,
    title: title,
    externalUrl: externalUrl,
    isbn: isbn,
    barcode: barcode,
    excludeId: excludeId,
  );

  /// Quick-add খসড়া থেকে আইটেম তৈরি: cover ছবি থাকলে ডাউনলোড হয়,
  /// ব্যর্থ হলেও আইটেম তৈরি আটকায় না।
  Future<CollectionItem> createFromDraft({
    required String categoryId,
    required QuickAddDraft draft,
    String? coverImagePath,
  }) async {
    final cover =
        coverImagePath ??
        await CollectionImageStore.importFromUrl(draft.imageUrl);
    final item = await createItem(
      categoryId: categoryId,
      title: draft.title,
      subtitle: draft.subtitle,
      coverImagePath: cover,
      metadata: draft.metadata,
      tags: draft.tags,
    );
    item.description = draft.description;
    item.verification = MetadataVerification(
      source: draft.source == 'ai' ? 'ai' : 'web',
      url: draft.externalUrl,
      fetchedAt: DateTime.now(),
      verified: false,
    );
    await items.save(item);
    _reload();
    return item;
  }

  /// রেটিং বসায়/মোছে (0 বা null = রেটিং নেই)।
  Future<void> setRating(CollectionItem item, double? rating) async {
    item.rating = (rating == null || rating <= 0) ? null : rating.clamp(0, 5);
    item.touch();
    await items.save(item);
    _reload();
  }

  /// যেকোনো category-তে শতাংশ অগ্রগতি; ১০০ হলে শেষ তারিখ বসে।
  Future<void> setProgressPercent(CollectionItem item, double percent) async {
    CollectionQuickAdd.applyProgressPercent(item, percent);
    await items.save(item);
    _reload();
  }

  Future<CollectionItem?> duplicateItem(String id) async {
    final clone = await items.duplicate(id);
    _reload();
    return clone;
  }

  Future<void> toggleFavorite(String id) async {
    final item = itemById(id);
    if (item == null) return;
    await items.setFavorite(id, !item.favorite);
    _reload();
  }

  /// Applies a template's design (a detached copy) to [item].
  ///
  /// Does not save by default — callers that also edit other fields save once.
  Future<void> applyTemplateToItem(
    CollectionItem item,
    CardTemplate? template, {
    bool save = true,
  }) async {
    if (template == null) return;
    item.cardTemplateId = template.id;
    item.cardDesign = template.instantiateDesign();
    if (save) {
      item.touch();
      await items.save(item);
      _reload();
    }
  }

  Future<void> saveItemDesign(CollectionItem item, CardDesign design) async {
    item.cardDesign = design;
    item.cardTemplateId = design.templateId;
    item.touch();
    await items.save(item);
    _reload();
  }

  /// Stores the item's current design as a reusable template.
  Future<CardTemplate> saveAsTemplate({
    required CollectionItem item,
    required String name,
  }) async {
    final design =
        item.cardDesign ?? CardDesign(id: const Uuid().v4(), name: item.title);
    final template = CardTemplate(
      id: const Uuid().v4(),
      name: name.trim().isEmpty ? 'আমার টেমপ্লেট' : name.trim(),
      categoryKey: item.categoryId,
      description: 'আমার তৈরি টেমপ্লেট',
      design: design.detached(templateId: null),
    );
    await templates.save(template);
    _reload();
    return template;
  }

  Future<void> deleteTemplate(CardTemplate template) async {
    await templates.delete(template);
    _reload();
  }

  // ---------------------------------------------------------------------------
  // Tracking
  // ---------------------------------------------------------------------------

  /// Logs a session and folds its progress into the item metadata.
  Future<void> logSession(
    CollectionItem item, {
    required CollectionSession session,
  }) async {
    item.sessions = <CollectionSession>[...item.sessions, session];

    final position = session.position;
    if (position != null) {
      final category = categoryById(item.categoryId);
      final key = category?.id ?? item.categoryId;
      if (session.kind == 'read' || key == 'book' || key == 'document') {
        item.setMetadata(MetadataKeys.currentPage, position.round());
      } else if (session.kind == 'watch' || key == 'series' || key == 'anime') {
        if (item.metadata.containsKey(MetadataKeys.totalEpisodes)) {
          item.setMetadata(MetadataKeys.watchedEpisodes, position.round());
          item.setMetadata(MetadataKeys.currentEpisode, position.round());
        } else {
          item.setMetadata(MetadataKeys.currentEpisode, position.round());
        }
      }
    }

    if (session.kind == 'play' && session.amount != null) {
      final existing =
          item.metadataNumber(MetadataKeys.playtimeMinutes)?.toDouble() ?? 0;
      item.setMetadata(
        MetadataKeys.playtimeMinutes,
        (existing + session.amount!).round(),
      );
    }

    if (item.status == CollectionStatus.planned) {
      item.status = CollectionStatus.inProgress;
      item.startDate ??= DateTime.now();
    }
    item.startDate ??= DateTime.now();

    item.touch();
    await items.save(item);
    _reload();
  }

  Future<void> updateProgress(
    CollectionItem item, {
    double? currentPage,
    double? watchedEpisodes,
    double? currentEpisode,
    double? currentSeason,
    double? progressPercent,
  }) async {
    if (currentPage != null) {
      item.setMetadata(MetadataKeys.currentPage, currentPage.round());
    }
    if (watchedEpisodes != null) {
      item.setMetadata(MetadataKeys.watchedEpisodes, watchedEpisodes.round());
    }
    if (currentEpisode != null) {
      item.setMetadata(MetadataKeys.currentEpisode, currentEpisode.round());
    }
    if (currentSeason != null) {
      item.setMetadata(MetadataKeys.currentSeason, currentSeason.round());
    }
    if (progressPercent != null) {
      item.setMetadata(
        MetadataKeys.progressPercent,
        progressPercent.clamp(0, 100).toDouble(),
      );
    }

    if (item.status == CollectionStatus.planned) {
      item.status = CollectionStatus.inProgress;
      item.startDate ??= DateTime.now();
    }

    if (item.progressRatio >= 1 && item.status != CollectionStatus.completed) {
      item.status = CollectionStatus.completed;
      item.completionDate ??= DateTime.now();
    }
    await items.save(item);
    _reload();
  }

  Future<void> setStatus(CollectionItem item, String status) async {
    item.status = status;
    if (status == CollectionStatus.completed) {
      item.completionDate ??= DateTime.now();
      item.startDate ??= DateTime.now();
    } else if (status == CollectionStatus.inProgress) {
      item.startDate ??= DateTime.now();
    }
    await items.save(item);
    _reload();
  }

  Future<void> addQuote(
    CollectionItem item, {
    required String text,
    String? page,
  }) async {
    item.quotes = <CollectionQuote>[
      ...item.quotes,
      CollectionQuote(
        id: const Uuid().v4(),
        text: text,
        page: page,
        addedAt: DateTime.now(),
      ),
    ];
    await items.save(item);
    _reload();
  }

  Future<void> removeQuote(CollectionItem item, String quoteId) async {
    item.quotes = item.quotes
        .where((q) => q.id != quoteId)
        .toList(growable: true);
    await items.save(item);
    _reload();
  }

  Future<void> addTag(CollectionItem item, String tag) async {
    final clean = tag.trim();
    if (clean.isEmpty || item.tags.contains(clean)) return;
    item.tags = <String>[...item.tags, clean];
    await items.save(item);
    _reload();
  }

  Future<void> removeTag(CollectionItem item, String tag) async {
    item.tags = item.tags.where((t) => t != tag).toList();
    await items.save(item);
    _reload();
  }

  Future<void> renameCategory(CollectionCategory category, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    category.name = clean;
    await updateCategory(category);
  }

  Future<void> updateCategoryFields(
    CollectionCategory category,
    List<CategoryField> fields,
  ) async {
    category.fields = List<CategoryField>.from(fields);
    await updateCategory(category);
  }

  // ---------------------------------------------------------------------------
  // Storage plumbing
  // ---------------------------------------------------------------------------

  void _onStorageChanged() {
    _reload();
  }

  void _reload() {
    if (_disposed) return;
    _categories = categories.all();
    _items = items.all();
    _templates = templates.all();
    notifyListeners();
  }

  /// Re-reads everything (used after import / repair).
  Future<void> refresh() async {
    _reload();
  }

  @override
  void dispose() {
    _disposed = true;
    categories.changes.removeListener(_onStorageChanged);
    items.changes.removeListener(_onStorageChanged);
    templates.changes.removeListener(_onStorageChanged);
    super.dispose();
  }
}

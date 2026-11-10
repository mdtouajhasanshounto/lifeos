import '../models/category_field.dart';
import '../models/collection_category.dart';
import '../models/metadata_keys.dart';
import 'collection_palette.dart';

/// The eleven categories shipped with Collection Studio.
///
/// Ids are stable, semantic strings (`movie`, `book`, ...) because templates,
/// statistics and progress labels all key off them. Custom categories get a
/// UUID instead, so there is no collision.
class BuiltinCategories {
  BuiltinCategories._();

  static const movie = 'movie';
  static const series = 'series';
  static const book = 'book';
  static const game = 'game';
  static const anime = 'anime';
  static const music = 'music';
  static const course = 'course';
  static const document = 'document';
  static const gadget = 'gadget';
  static const place = 'place';
  static const memory = 'memory';

  static const allIds = <String>[
    movie,
    series,
    book,
    game,
    anime,
    music,
    course,
    document,
    gadget,
    place,
    memory,
  ];

  static bool isBuiltinId(String id) => allIds.contains(id);

  static List<CollectionCategory> build() {
    var order = 0;
    CollectionCategory make({
      required String id,
      required String name,
      required String icon,
      required String templateId,
      required List<CategoryField> fields,
    }) {
      final color = CollectionPalette.forCategory(id);
      return CollectionCategory(
        id: id,
        name: name,
        iconKey: icon,
        colorValue: color.toARGB32(),
        isBuiltin: true,
        sortOrder: order++,
        defaultTemplateId: templateId,
        fields: fields,
      );
    }

    return <CollectionCategory>[
      make(
        id: movie,
        name: 'সিনেমা',
        icon: 'movie',
        templateId: 'tpl_movie_cinematic',
        fields: <CategoryField>[
          CategoryField(key: MetadataKeys.director, label: 'পরিচালক'),
          CategoryField.integer(
              key: MetadataKeys.releaseYear, label: 'মুক্তির বছর', min: 1880, max: 2100),
          CategoryField(key: MetadataKeys.genre, label: 'ধরন'),
          CategoryField.integer(
              key: MetadataKeys.runtimeMinutes, label: 'দৈর্ঘ্য (মিনিট)', min: 0),
          CategoryField(key: MetadataKeys.language, label: 'ভাষা'),
          CategoryField(
            key: MetadataKeys.cast,
            label: 'অভিনেতা/অভিনেত্রী',
            type: CategoryFieldType.longText,
            showOnCard: false,
          ),
        ],
      ),
      make(
        id: series,
        name: 'সিরিজ',
        icon: 'series',
        templateId: 'tpl_series_profile',
        fields: <CategoryField>[
          CategoryField.integer(key: MetadataKeys.seasons, label: 'সিজন', min: 1),
          CategoryField.integer(
              key: MetadataKeys.totalEpisodes, label: 'মোট পর্ব', min: 0),
          CategoryField.integer(
              key: MetadataKeys.watchedEpisodes, label: 'দেখা হয়েছে', min: 0),
          CategoryField.integer(
              key: MetadataKeys.currentSeason, label: 'চলমান সিজন', min: 1),
          CategoryField.integer(
              key: MetadataKeys.currentEpisode, label: 'চলমান পর্ব', min: 1),
          CategoryField.integer(
              key: MetadataKeys.releaseYear, label: 'শুরুর বছর', min: 1880, max: 2100),
          CategoryField(key: MetadataKeys.genre, label: 'ধরন'),
        ],
      ),
      make(
        id: book,
        name: 'বই',
        icon: 'book',
        templateId: 'tpl_book_editorial',
        fields: <CategoryField>[
          CategoryField(key: MetadataKeys.author, label: 'লেখক'),
          CategoryField(key: MetadataKeys.publisher, label: 'প্রকাশক'),
          CategoryField.integer(key: MetadataKeys.totalPages, label: 'মোট পৃষ্ঠা', min: 0),
          CategoryField.integer(
              key: MetadataKeys.currentPage, label: 'বর্তমান পৃষ্ঠা', min: 0),
          CategoryField(key: MetadataKeys.isbn, label: 'ISBN', showOnCard: false),
          CategoryField(key: MetadataKeys.genre, label: 'ধরন'),
        ],
      ),
      make(
        id: game,
        name: 'গেম',
        icon: 'game',
        templateId: 'tpl_game_profile',
        fields: <CategoryField>[
          CategoryField.choice(
            key: MetadataKeys.platform,
            label: 'প্ল্যাটফর্ম',
            options: <String>['PC', 'PlayStation', 'Xbox', 'Switch', 'Mobile', 'Other'],
          ),
          CategoryField(key: MetadataKeys.developer, label: 'ডেভেলপার'),
          CategoryField.integer(
              key: MetadataKeys.playtimeMinutes, label: 'প্লেটাইম (মিনিট)', min: 0),
          CategoryField(
            key: MetadataKeys.progressPercent,
            label: 'অগ্রগতি (%)',
            type: CategoryFieldType.number,
            min: 0,
            max: 100,
          ),
          CategoryField(key: MetadataKeys.genre, label: 'ধরন'),
        ],
      ),
      make(
        id: anime,
        name: 'অ্যানিমে',
        icon: 'anime',
        templateId: 'tpl_series_profile',
        fields: <CategoryField>[
          CategoryField.integer(key: MetadataKeys.seasons, label: 'সিজন', min: 1),
          CategoryField.integer(
              key: MetadataKeys.totalEpisodes, label: 'মোট পর্ব', min: 0),
          CategoryField.integer(
              key: MetadataKeys.watchedEpisodes, label: 'দেখা হয়েছে', min: 0),
          CategoryField.integer(
              key: MetadataKeys.currentSeason, label: 'চলমান সিজন', min: 1),
          CategoryField.integer(
              key: MetadataKeys.currentEpisode, label: 'চলমান পর্ব', min: 1),
          CategoryField(key: 'studio', label: 'স্টুডিও'),
          CategoryField(key: MetadataKeys.genre, label: 'ধরন'),
        ],
      ),
      make(
        id: music,
        name: 'সংগীত ও অ্যালবাম',
        icon: 'music',
        templateId: 'tpl_music_album',
        fields: <CategoryField>[
          CategoryField(key: MetadataKeys.artist, label: 'শিল্পী'),
          CategoryField(key: MetadataKeys.album, label: 'অ্যালবাম'),
          CategoryField.integer(
              key: MetadataKeys.releaseYear, label: 'মুক্তির বছর', min: 1880, max: 2100),
          CategoryField(key: MetadataKeys.genre, label: 'ধরন'),
          CategoryField.integer(key: MetadataKeys.trackCount, label: 'ট্র্যাক সংখ্যা', min: 0),
        ],
      ),
      make(
        id: course,
        name: 'কোর্স',
        icon: 'course',
        templateId: 'tpl_universal',
        fields: <CategoryField>[
          CategoryField(key: MetadataKeys.instructor, label: 'প্রশিক্ষক'),
          CategoryField(key: MetadataKeys.institution, label: 'প্রতিষ্ঠান'),
          CategoryField.integer(key: MetadataKeys.totalLessons, label: 'মোট পাঠ', min: 0),
          CategoryField.integer(
              key: MetadataKeys.completedLessons, label: 'সম্পন্ন পাঠ', min: 0),
        ],
      ),
      make(
        id: document,
        name: 'ডকুমেন্ট',
        icon: 'document',
        templateId: 'tpl_universal',
        fields: <CategoryField>[
          CategoryField(key: MetadataKeys.author, label: 'লেখক'),
          CategoryField.integer(key: MetadataKeys.totalPages, label: 'পৃষ্ঠা', min: 0),
          CategoryField.integer(
              key: MetadataKeys.currentPage, label: 'বর্তমান পৃষ্ঠা', min: 0),
          CategoryField(key: MetadataKeys.fileFormat, label: 'ফরম্যাট'),
        ],
      ),
      make(
        id: gadget,
        name: 'গ্যাজেট',
        icon: 'gadget',
        templateId: 'tpl_universal',
        fields: <CategoryField>[
          CategoryField(key: MetadataKeys.brand, label: 'ব্র্যান্ড'),
          CategoryField(key: MetadataKeys.model, label: 'মডেল'),
          CategoryField.date(key: MetadataKeys.purchaseDate, label: 'কেনার তারিখ'),
          CategoryField.date(key: MetadataKeys.warrantyUntil, label: 'ওয়ারেন্টি শেষ'),
        ],
      ),
      make(
        id: place,
        name: 'জায়গা',
        icon: 'place',
        templateId: 'tpl_universal',
        fields: <CategoryField>[
          CategoryField(key: MetadataKeys.city, label: 'শহর'),
          CategoryField(key: MetadataKeys.country, label: 'দেশ'),
          CategoryField.date(key: MetadataKeys.visitedAt, label: 'ভ্রমণের তারিখ'),
          CategoryField(
            key: MetadataKeys.coordinates,
            label: 'কোঅর্ডিনেট',
            showOnCard: false,
          ),
        ],
      ),
      make(
        id: memory,
        name: 'ব্যক্তিগত স্মৃতি',
        icon: 'memory',
        templateId: 'tpl_universal',
        fields: <CategoryField>[
          CategoryField.date(key: 'memoryDate', label: 'তারিখ'),
          CategoryField(key: 'people', label: 'মানুষ'),
          CategoryField(
            key: 'emotion',
            label: 'অনুভূতি',
            type: CategoryFieldType.choice,
            options: <String>['আনন্দ', 'শান্তি', 'কৃতজ্ঞতা', 'বিষাদ', 'গর্ব'],
          ),
        ],
      ),
    ];
  }
}

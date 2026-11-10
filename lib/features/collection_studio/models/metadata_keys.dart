/// Machine keys used inside `CollectionItem.metadata`.
///
/// Category-specific trackers read and write these keys so that a movie item
/// created today still lines up with a template authored next year. Unknown
/// keys are preserved untouched — custom categories own their own namespace.
class MetadataKeys {
  MetadataKeys._();

  // Shared
  static const genre = 'genre';
  static const releaseYear = 'releaseYear';
  static const language = 'language';
  static const country = 'country';
  static const runtimeMinutes = 'runtimeMinutes';
  static const externalUrl = 'externalUrl';

  // Movies
  static const director = 'director';
  static const cast = 'cast';
  static const watchedAt = 'watchedAt';

  // Books
  static const author = 'author';
  static const publisher = 'publisher';
  static const totalPages = 'totalPages';
  static const currentPage = 'currentPage';
  static const isbn = 'isbn';

  // Games
  static const platform = 'platform';
  static const developer = 'developer';
  static const playtimeMinutes = 'playtimeMinutes';
  static const progressPercent = 'progressPercent';

  // Series / Anime
  static const seasons = 'seasons';
  static const totalEpisodes = 'totalEpisodes';
  static const watchedEpisodes = 'watchedEpisodes';
  static const currentSeason = 'currentSeason';
  static const currentEpisode = 'currentEpisode';

  // Music
  static const artist = 'artist';
  static const album = 'album';
  static const trackCount = 'trackCount';

  // Courses / Documents
  static const instructor = 'instructor';
  static const institution = 'institution';
  static const totalLessons = 'totalLessons';
  static const completedLessons = 'completedLessons';
  static const fileFormat = 'fileFormat';

  // Gadgets
  static const brand = 'brand';
  static const model = 'model';
  static const purchaseDate = 'purchaseDate';
  static const warrantyUntil = 'warrantyUntil';

  // Places
  static const city = 'city';
  static const visitedAt = 'visitedAt';
  static const coordinates = 'coordinates';
}

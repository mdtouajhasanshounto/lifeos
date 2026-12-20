/// আরবি লেখা থেকে নিয়মভিত্তিক বাংলা উচ্চারণ।
///
/// হাদিস dataset-এ transliteration নেই। এখানে হারাকাত, শাদ্দা,
/// সুকুন, তানভীন, দীর্ঘ স্বর, দ্বিস্বর, সূর্য/চন্দ্র অক্ষরে
/// আল-এর রূপ আর পরিচিত শব্দ (আল্লাহ) ধরে অক্ষরভিত্তিক
/// আনুমানিক উচ্চারণ বানানো হয়। এটি যাচাইকৃত উৎসের
/// transliteration নয় — মূল আরবিই আসল, পর্দায় তা লেখা থাকে।
abstract final class ArabicBanglaTransliteration {
  static final Map<String, String> _cache = {};

  /// একই হাদিস scroll-এ বারবার build হলেও উচ্চারণ আবার
  /// হিসাব না করে cache থেকে আসে।
  static String of(String arabic) {
    final key = arabic.trim();
    if (key.isEmpty) return '';
    final cached = _cache[key];
    if (cached != null) return cached;
    if (_cache.length >= 300) _cache.clear();
    return _cache[key] = convert(key);
  }

  static String convert(String arabic) {
    final out = StringBuffer();
    final runes = arabic.runes.toList();
    var i = 0;
    var pendingSpace = false;
    var canLiaise = false;

    while (i < runes.length) {
      final rune = runes[i];
      if (_isSpace(rune)) {
        pendingSpace = out.isNotEmpty;
        i++;
        continue;
      }
      if (_isArabicLetter(rune)) {
        final start = i;
        while (i < runes.length &&
            (_isArabicLetter(runes[i]) || _isMark(runes[i]))) {
          i++;
        }
        final token = String.fromCharCodes(runes.sublist(start, i));
        final reading = _token(token);
        if (reading.text.isEmpty) continue;

        // আগের শব্দ স্বরে শেষ হলে আল-/আল্লাহর শুরুের আ
        // যুক্ত পড়ায় পড়ে না: বিস্মি + আল্লাহি = বিস্মিল্লাহি,
        // ইন্নামা + আল-আ’মালু = ইন্নামাল-আ’মালু।
        final liaise =
            canLiaise &&
            reading.liaison &&
            reading.text.startsWith('আ') &&
            _endsWithVowel(out.toString());
        if (pendingSpace && !liaise && out.isNotEmpty) out.write(' ');
        out.write(liaise ? reading.text.substring(1) : reading.text);
        pendingSpace = false;
        canLiaise = true;
        continue;
      }

      final mapped = _punctuation[rune];
      if (mapped != null) {
        out.write(mapped);
        pendingSpace = false;
        canLiaise = false;
      } else if (_isArabicDigit(rune)) {
        if (pendingSpace && out.isNotEmpty) out.write(' ');
        out.write(_banglaDigits[rune - 0x0660]);
        pendingSpace = false;
        canLiaise = false;
      } else {
        // অন্য লেখা (সংখ্যা, ইংরেজি, বন্ধনী) যেমন আছে থাকুক।
        if (pendingSpace && out.isNotEmpty) out.write(' ');
        out.writeCharCode(rune);
        pendingSpace = false;
        canLiaise = false;
      }
      i++;
    }
    return out.toString().replaceAll(RegExp(r' +'), ' ').trim();
  }

  static bool _endsWithVowel(String s) {
    if (s.isEmpty) return false;
    const vowels = 'ািীুূৃেৈোৌআইঈউঊএঐওঔয়';
    return vowels.contains(s[s.length - 1]);
  }

  static bool _isSpace(int r) =>
      r == 0x20 || r == 0x0A || r == 0x0D || r == 0x09 || r == 0x00A0;

  static bool _isArabicLetter(int r) =>
      (r >= 0x0621 && r <= 0x064A) || (r >= 0x066E && r <= 0x06D3);

  static bool _isMark(int r) =>
      (r >= 0x064B && r <= 0x065F) ||
      r == 0x0670 ||
      (r >= 0x06D6 && r <= 0x06ED);

  static bool _isArabicDigit(int r) => r >= 0x0660 && r <= 0x0669;

  static const _banglaDigits = [
    '০',
    '১',
    '২',
    '৩',
    '৪',
    '৫',
    '৬',
    '৭',
    '৮',
    '৯',
  ];

  static const _punctuation = <int, String>{
    0x060C: ',',
    0x061B: ';',
    0x061F: '?',
    0x06D4: '.',
  };

  static _TokenReading _token(String token) {
    final clusters = _clusters(token);
    if (clusters.isEmpty) return const _TokenReading('', false);

    final special = _specialWord(clusters);
    if (special != null) return special;

    final article = _article(clusters);
    if (article != null) {
      final rest = _clustersReading(
        clusters,
        start: article.restStart,
        clearFirstShadda: article.sun,
      );
      return _TokenReading('${article.prefix}-$rest', article.liaison);
    }

    return _TokenReading(_clustersReading(clusters), false);
  }

  static List<_Cluster> _clusters(String token) {
    final clusters = <_Cluster>[];
    for (final rune in token.runes) {
      if (_isArabicLetter(rune)) {
        clusters.add(_Cluster(String.fromCharCode(rune), <int>{}));
      } else if (_isMark(rune) && clusters.isNotEmpty) {
        clusters.last.marks.add(rune);
      }
      // তাত্বিল (ـ) ও অজানা চিহ্ন উচ্চারণে আসে না।
    }
    return clusters;
  }

  static String _letters(List<_Cluster> clusters) => clusters
      .map((c) => _alefForms.contains(c.letter) ? 'ا' : c.letter)
      .join();

  static const _alefForms = {'آ', 'أ', 'إ', 'ٱ', 'ٰ'};

  /// আল্লাহ ও তার সঙ্গে লাগানো রূপ — অক্ষর ধরে পড়লে
  /// ভুল শোনায়, তাই পরিচিত রূপ সরাসরি বসে।
  static _TokenReading? _specialWord(List<_Cluster> clusters) {
    final letters = _letters(clusters);
    const bases = <String, String>{
      'الله': 'আল্লাহ',
      'لله': 'লিল্লাহ',
      'بالله': 'বিল্লাহ',
      'والله': 'ওয়াল্লাহ',
      'فالله': 'ফাল্লাহ',
      'تالله': 'তাল্লাহ',
      'اللهم': 'আল্লাহুম্মা',
      'باللهم': 'বিল্লাহুম্মা',
      'واللهم': 'ওয়াল্লাহুম্মা',
    };
    final base = bases[letters];
    if (base == null) return null;
    if (letters.endsWith('اللهم')) {
      return _TokenReading(base, letters == 'اللهم');
    }
    final last = clusters.last;
    final vowel = _vowelOf(last);
    final ending = switch (vowel) {
      _Vowel.fatha => 'া',
      _Vowel.kasra => 'ি',
      _Vowel.damma => 'ু',
      _Vowel.fathatan => 'ান',
      _Vowel.kasratan => 'িন',
      _Vowel.dammatan => 'ুন',
      _ => '',
    };
    return _TokenReading('$base$ending', letters == 'الله');
  }

  static const _sunLetters = {
    'ت',
    'ث',
    'د',
    'ذ',
    'ر',
    'ز',
    'س',
    'ش',
    'ص',
    'ض',
    'ط',
    'ظ',
    'ل',
    'ن',
  };

  /// আল- (নির্দিষ্টতা) — চন্দ্র অক্ষরে আল-, সূর্য অক্ষরে
  /// লাম মিলিয়ে সেই অক্ষর দ্বিগুণ: আশ-শামস, আর-রাহমান।
  static _Article? _article(List<_Cluster> clusters) {
    bool isAlef(_Cluster c) => c.letter == 'ا' || c.letter == 'ٱ';
    bool isLam(_Cluster c) => c.letter == 'ل';
    bool lamIsArticle(_Cluster c) =>
        !c.shadda && (_vowelOf(c) == null || _vowelOf(c) == _Vowel.sukun);

    int? restStart;
    String? prefix;
    var liaison = false;

    if (clusters.length >= 3 &&
        isAlef(clusters[0]) &&
        isLam(clusters[1]) &&
        lamIsArticle(clusters[1])) {
      restStart = 2;
      prefix = 'আ';
      liaison = true;
    } else if (clusters.length >= 4 &&
        const {'و', 'ب', 'ف', 'ك'}.contains(clusters[0].letter) &&
        isAlef(clusters[1]) &&
        isLam(clusters[2]) &&
        lamIsArticle(clusters[2])) {
      restStart = 3;
      prefix = _syllable(clusters, 0).text;
    } else if (clusters.length >= 3 &&
        isLam(clusters[0]) &&
        _vowelOf(clusters[0]) == _Vowel.kasra &&
        isLam(clusters[1]) &&
        lamIsArticle(clusters[1])) {
      // لِلْقَمَر — আলিফ লেখা নেই, লি + ল।
      restStart = 2;
      prefix = 'লি';
    }
    if (restStart == null || prefix == null) return null;

    final next = clusters[restStart];
    final sun = _sunLetters.contains(next.letter);
    final coda = sun ? (_consonants[next.letter] ?? 'ল') : 'ল';
    return _Article(
      prefix: '$prefix$coda',
      restStart: restStart,
      sun: sun,
      liaison: liaison,
    );
  }

  static String _clustersReading(
    List<_Cluster> clusters, {
    int start = 0,
    bool clearFirstShadda = false,
  }) {
    final out = StringBuffer();
    var i = start;
    while (i < clusters.length) {
      final cluster = clusters[i];
      if (i == start && clearFirstShadda && cluster.shadda) {
        final cleared = _Cluster(
          cluster.letter,
          {...cluster.marks}..remove(0x0651),
        );
        final copy = [...clusters];
        copy[i] = cleared;
        final syllable = _syllable(copy, i, wordInitial: i == 0);
        out.write(syllable.text);
        i += syllable.consumeNext ? 2 : 1;
        continue;
      }
      final syllable = _syllable(clusters, i, wordInitial: i == 0);
      out.write(syllable.text);
      i += syllable.consumeNext ? 2 : 1;
    }
    return out.toString();
  }

  static _Vowel? _vowelOf(_Cluster c) {
    if (c.marks.contains(0x064E)) return _Vowel.fatha;
    if (c.marks.contains(0x0650)) return _Vowel.kasra;
    if (c.marks.contains(0x064F)) return _Vowel.damma;
    if (c.marks.contains(0x064B)) return _Vowel.fathatan;
    if (c.marks.contains(0x064D)) return _Vowel.kasratan;
    if (c.marks.contains(0x064C)) return _Vowel.dammatan;
    if (c.marks.contains(0x0652)) return _Vowel.sukun;
    return null;
  }

  static const _consonants = <String, String>{
    'ب': 'ব',
    'ت': 'ত',
    'ث': 'স',
    'ج': 'জ',
    'ح': 'হ',
    'خ': 'খ',
    'د': 'দ',
    'ذ': 'য',
    'ر': 'র',
    'ز': 'য',
    'س': 'স',
    'ش': 'শ',
    'ص': 'স',
    'ض': 'দ',
    'ط': 'ত',
    'ظ': 'য',
    'غ': 'গ',
    'ف': 'ফ',
    'ق': 'ক',
    'ك': 'ক',
    'ل': 'ল',
    'م': 'ম',
    'ن': 'ন',
    'ه': 'হ',
    'ة': 'ত',
    'پ': 'প',
    'چ': 'চ',
    'گ': 'গ',
    'ڤ': 'ভ',
  };

  static _Syllable _syllable(
    List<_Cluster> clusters,
    int index, {
    bool wordInitial = false,
  }) {
    final cluster = clusters[index];
    final letter = cluster.letter;
    final vowel = _vowelOf(cluster);
    final next = index + 1 < clusters.length ? clusters[index + 1] : null;
    final isLast = next == null;

    // পরের অক্ষর দীর্ঘ স্বর/দ্বিস্বর হলে একসঙ্গে পড়া হয়।
    var consumeNext = false;
    var longOrDiphthong = '';
    if (next != null && !next.shadda) {
      final nextVowel = _vowelOf(next);
      final nextBare = nextVowel == null || nextVowel == _Vowel.sukun;
      if (vowel == _Vowel.fatha &&
          nextBare &&
          const {'ا', 'ٱ', 'ى'}.contains(next.letter)) {
        consumeNext = true;
        longOrDiphthong = 'া';
      } else if (vowel == _Vowel.kasra && nextBare && next.letter == 'ي') {
        consumeNext = true;
        longOrDiphthong = 'ী';
      } else if (vowel == _Vowel.damma && nextBare && next.letter == 'و') {
        consumeNext = true;
        longOrDiphthong = 'ূ';
      } else if (vowel == _Vowel.fatha &&
          nextVowel == _Vowel.sukun &&
          next.letter == 'ي') {
        consumeNext = true;
        longOrDiphthong = 'াই';
      } else if (vowel == _Vowel.fatha &&
          nextVowel == _Vowel.sukun &&
          next.letter == 'و') {
        consumeNext = true;
        longOrDiphthong = 'াউ';
      } else if (vowel == _Vowel.fathatan &&
          nextBare &&
          const {'ا', 'ى'}.contains(next.letter)) {
        // كِتَابًا — শেষের আলিফ লেখা থাকে, পড়া হয় না।
        consumeNext = true;
      }
    }

    String withVowel(String base, {bool independent = false}) {
      if (cluster.daggerAlef && (vowel == null || vowel == _Vowel.fatha)) {
        return independent ? 'আ' : '$baseা';
      }
      if (longOrDiphthong.isNotEmpty) {
        return independent
            ? _independentLong(longOrDiphthong)
            : '$base$longOrDiphthong';
      }
      return switch (vowel) {
        _Vowel.fatha => independent ? 'আ' : '$baseা',
        _Vowel.kasra => independent ? 'ই' : '$baseি',
        _Vowel.damma => independent ? 'উ' : '$baseু',
        _Vowel.fathatan => independent ? 'আন' : '$baseান',
        _Vowel.kasratan => independent ? 'ইন' : '$baseিন',
        _Vowel.dammatan => independent ? 'উন' : '$baseুন',
        _Vowel.sukun => independent ? base : '$base্${isLast ? '' : '‌'}',
        null => base,
      };
    }

    String doubled(String base, String syllable) {
      if (!cluster.shadda) return syllable;
      // শাদ্দা = একই অক্ষর দুবার: ইন্‌নামা, মুহাম্‌মাদ।
      return '$base্‌$syllable';
    }

    // আলিফ ও হামজা-বাহক।
    if (letter == 'آ') return const _Syllable('আ');
    if (const {'ا', 'ٱ', 'أ', 'إ'}.contains(letter)) {
      if (vowel == null && !wordInitial) {
        // মাঝখানের আলিফ সাধারণত দীর্ঘ আ।
        return const _Syllable('া');
      }
      if (vowel == null && wordInitial) {
        return const _Syllable('আ');
      }
      return _Syllable(withVowel('', independent: true), consumeNext);
    }
    if (letter == 'ى') {
      return const _Syllable('া');
    }

    // আইন ও হামজা — বাংলায় ’ চিহ্নে বোঝানো হয়।
    if (letter == 'ع' || letter == 'ء' || letter == 'ؤ' || letter == 'ئ') {
      if (vowel == null || vowel == _Vowel.sukun) {
        return const _Syllable('’');
      }
      final sound = withVowel('', independent: true);
      final prefix = wordInitial && letter != 'ع' ? '' : '’';
      final text = wordInitial && letter == 'ع' ? sound : '$prefix$sound';
      return _Syllable(doubled('’', text), consumeNext);
    }

    // ওয়াও: ব্যঞ্জন হলে ওয়া/ওই/উ, দীর্ঘ স্বর হলে আগের
    // অক্ষরের সঙ্গে মিলে যায় (ওপরে consumeNext)।
    if (letter == 'و') {
      if (longOrDiphthong == 'াই' || longOrDiphthong == 'াউ') {
        return _Syllable('ওয়$longOrDiphthong', consumeNext);
      }
      final text = switch (vowel) {
        _Vowel.fatha => 'ওয়া',
        _Vowel.kasra => 'ওই',
        _Vowel.damma => 'উ',
        _Vowel.fathatan => 'ওয়ান',
        _Vowel.kasratan => 'ওইন',
        _Vowel.dammatan => 'উন',
        _Vowel.sukun => 'ও',
        null => 'ও',
      };
      return _Syllable(cluster.shadda ? 'ওয়্‌$text' : text, consumeNext);
    }

    // ইয়া: শব্দের শুরুতে ইয়া, মাঝখানে য়া/য়ি/য়ু।
    if (letter == 'ي') {
      if (longOrDiphthong == 'াই' || longOrDiphthong == 'াউ') {
        return _Syllable(
          wordInitial ? 'ইয়$longOrDiphthong' : 'য়$longOrDiphthong',
          consumeNext,
        );
      }
      final text = switch (vowel) {
        _Vowel.fatha => wordInitial ? 'ইয়া' : 'য়া',
        _Vowel.kasra => wordInitial ? 'ই' : 'য়ি',
        _Vowel.damma => wordInitial ? 'ইয়ু' : 'য়ু',
        _Vowel.fathatan => wordInitial ? 'ইয়ান' : 'য়ান',
        _Vowel.kasratan => wordInitial ? 'ইন' : 'য়িন',
        _Vowel.dammatan => wordInitial ? 'ইয়ুন' : 'য়ুন',
        _Vowel.sukun => 'ই',
        null => 'ই',
      };
      // য়্যা যুক্তাক্ষর হিসেবেই পড়া যায়: নিয়্যাতি।
      return _Syllable(
        cluster.shadda ? 'য়্${text.replaceFirst('য়', 'য')}' : text,
        consumeNext,
      );
    }

    // তা মারবুতা: স্বর থাকলে ত, থামলে হ।
    if (letter == 'ة' && (vowel == null || vowel == _Vowel.sukun)) {
      return const _Syllable('হ');
    }

    final base = _consonants[letter];
    if (base == null) return const _Syllable('');

    // হারাকাত ছাড়া মাঝখানের অক্ষরের পর আলিফ/ওয়াও/ইয়া
    // থাকলে দীর্ঘ স্বর ধরা হয়: কাল, নূর, দীন।
    if (vowel == null && next != null && !next.shadda) {
      final nextVowel = _vowelOf(next);
      if (nextVowel == null || nextVowel == _Vowel.sukun) {
        if (const {'ا', 'ٱ', 'ى'}.contains(next.letter)) {
          return _Syllable(doubled(base, '$baseা'), true);
        }
        if (next.letter == 'و') {
          return _Syllable(doubled(base, '$baseূ'), true);
        }
        if (next.letter == 'ي') {
          return _Syllable(doubled(base, '$baseী'), true);
        }
      }
    }

    var text = withVowel(base);
    if (vowel == null && isLast && clusters.length > 1) {
      // হারাকাতওয়ালা শব্দের শেষে চিহ্নহীন ব্যঞ্জন থামা
      // অবস্থায় পড়া হয়, অন্তর্নিহিত অ নয়।
      final hasHarakat = clusters.any((c) => _vowelOf(c) != null);
      if (hasHarakat) text = '$base্';
    }
    return _Syllable(doubled(base, text), consumeNext);
  }

  static String _independentLong(String dependent) => switch (dependent) {
    'া' => 'আ',
    'ী' => 'ঈ',
    'ূ' => 'ঊ',
    'াই' => 'আই',
    'াউ' => 'আউ',
    _ => dependent,
  };
}

enum _Vowel { fatha, kasra, damma, fathatan, kasratan, dammatan, sukun }

class _Cluster {
  final String letter;
  final Set<int> marks;
  const _Cluster(this.letter, this.marks);

  bool get shadda => marks.contains(0x0651);
  bool get daggerAlef => marks.contains(0x0670);
}

class _Syllable {
  final String text;
  final bool consumeNext;
  const _Syllable(this.text, [this.consumeNext = false]);
}

class _TokenReading {
  final String text;

  /// আল-/আল্লাহ দিয়ে শুরু কিনা — যুক্ত পড়ায় আ পড়ে না।
  final bool liaison;
  const _TokenReading(this.text, this.liaison);
}

class _Article {
  final String prefix;
  final int restStart;
  final bool sun;
  final bool liaison;
  const _Article({
    required this.prefix,
    required this.restStart,
    required this.sun,
    required this.liaison,
  });
}

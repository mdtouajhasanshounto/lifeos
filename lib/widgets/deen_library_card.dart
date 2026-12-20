import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/arabic_bangla_transliteration.dart';
import 'package:lifeos/services/arabic_tts.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';

/// Category/topic অনুযায়ী রং + icon — কার্ড দেখলেই বিষয় বোঝা যায়।
class LibraryStyle {
  final List<Color> gradient;
  final Color accent;
  final String icon;
  const LibraryStyle(this.gradient, this.accent, this.icon);
}

const _gold = Color(0xFFFFD782);

const duaSectionStyles = <String, LibraryStyle>{
  'ঘুম ও ঘুম থেকে ওঠা': LibraryStyle(
    [Color(0xFF0D3B2E), Color(0xFF14532D)],
    _gold,
    '🌙',
  ),
  'ওযু ও টয়লেট': LibraryStyle(
    [Color(0xFF0B3B4D), Color(0xFF155E75)],
    Color(0xFFA5F3FC),
    '💧',
  ),
  'ঘরে প্রবেশ/বের হওয়া': LibraryStyle(
    [Color(0xFF3B2F0D), Color(0xFF71551A)],
    Color(0xFFFDE68A),
    '🏠',
  ),
  'মসজিদ ও আযান': LibraryStyle(
    [Color(0xFF3B1D5E), Color(0xFF5B2A86)],
    Color(0xFFE9D5FF),
    '🕌',
  ),
  'সালাতের ভিতরের যিকির': LibraryStyle(
    [Color(0xFF0D3B2E), Color(0xFF1A6B4A)],
    _gold,
    '🕋',
  ),
  'খাবার ও পান': LibraryStyle(
    [Color(0xFF4D2B0B), Color(0xFF92400E)],
    Color(0xFFFED7AA),
    '🍽️',
  ),
  'সফর ও যানবাহন': LibraryStyle(
    [Color(0xFF5E2A1D), Color(0xFF86392A)],
    Color(0xFFFED7AA),
    '🧳',
  ),
  'আবহাওয়া': LibraryStyle(
    [Color(0xFF123A5E), Color(0xFF1D5E86)],
    Color(0xFFBAE6FD),
    '🌧️',
  ),
  'বিপদ ও দুশ্চিন্তা': LibraryStyle(
    [Color(0xFF3D0D2E), Color(0xFF701A4D)],
    Color(0xFFFBCFE8),
    '🤲',
  ),
  'অসুস্থতা ও সুস্থতা': LibraryStyle(
    [Color(0xFF0D3D3B), Color(0xFF14706B)],
    Color(0xFF99F6E4),
    '🌿',
  ),
  'ক্ষমা ও তাওবা': LibraryStyle(
    [Color(0xFF2E0D3B), Color(0xFF4C1D95)],
    Color(0xFFDDD6FE),
    '🕊️',
  ),
  'পরিবার': LibraryStyle(
    [Color(0xFF4D0D1F), Color(0xFF881337)],
    Color(0xFFFECDD3),
    '❤️',
  ),
  'জ্ঞান ও পড়াশোনা': LibraryStyle(
    [Color(0xFF1D2B5E), Color(0xFF2A3F86)],
    Color(0xFFBFDBFE),
    '📚',
  ),
  'রিজিক ও ঋণ': LibraryStyle(
    [Color(0xFF123A5E), Color(0xFF155E75)],
    Color(0xFFBAE6FD),
    '💰',
  ),
  'কুরআনের দোয়া': LibraryStyle(
    [Color(0xFF0A2E22), Color(0xFF14532D)],
    _gold,
    '📖',
  ),
  'দুরুদ ও সালাত': LibraryStyle(
    [Color(0xFF3B0D3B), Color(0xFF701A70)],
    Color(0xFFF5D0FE),
    '🌹',
  ),
  'জুমুআর বিশেষ আমল': LibraryStyle(
    [Color(0xFF3D2E0D), Color(0xFF856404)],
    Color(0xFFFDE68A),
    '✨',
  ),
};

const hadithTopicStyles = <String, LibraryStyle>{
  'নিয়ত ও কর্ম': LibraryStyle(
    [Color(0xFF1E2A5A), Color(0xFF2B3A7A)],
    Color(0xFF93C5FD),
    '🎯',
  ),
  'আখলাক ও ব্যবহার': LibraryStyle(
    [Color(0xFF123A4D), Color(0xFF1D5E7A)],
    Color(0xFFA5F3FC),
    '🌸',
  ),
  'যিকির ও ইস্তিগফার': LibraryStyle(
    [Color(0xFF1D3B5E), Color(0xFF2A5E86)],
    Color(0xFFBAE6FD),
    '📿',
  ),
  'নামাজ ও খাঁতি': LibraryStyle(
    [Color(0xFF14265E), Color(0xFF1E3A8A)],
    Color(0xFFBFDBFE),
    '🕌',
  ),
  'দান ও সদকা': LibraryStyle(
    [Color(0xFF0D3B4D), Color(0xFF14708A)],
    Color(0xFF99F6E4),
    '🤲',
  ),
  'পিতা-মাতা ও পরিবার': LibraryStyle(
    [Color(0xFF2A1D5E), Color(0xFF3F2A86)],
    Color(0xFFDDD6FE),
    '❤️',
  ),
  'সতর্কতা ও শিষ্টাচার': LibraryStyle(
    [Color(0xFF1D2B4D), Color(0xFF2A3F70)],
    Color(0xFFC7D2FE),
    '🛡️',
  ),
  'ক্ষমা ও তাওবা': LibraryStyle(
    [Color(0xFF251D5E), Color(0xFF372A86)],
    Color(0xFFDDD6FE),
    '🕊️',
  ),
};

LibraryStyle duaStyle(String section) =>
    duaSectionStyles[section] ??
    const LibraryStyle([Color(0xFF0D3B2E), Color(0xFF14532D)], _gold, '🤲');

LibraryStyle hadithStyle(String topic) =>
    hadithTopicStyles[topic] ??
    const LibraryStyle(
      [Color(0xFF1E2A5A), Color(0xFF2B3A7A)],
      Color(0xFF93C5FD),
      '📜',
    );

String bnNum(int n) {
  const en = '0123456789';
  const bn = '০১২৩৪৫৬৭৮৯';
  return n
      .toString()
      .split('')
      .map((c) => en.contains(c) ? bn[en.indexOf(c)] : c)
      .join();
}

Future<void> copyShare(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('কপি হয়েছে — যেখানে খুশি পেস্ট করে share করুন'),
      ),
    );
  }
}

/// ফুলের সারি ornament।
class _Ornament extends StatelessWidget {
  final Color color;
  const _Ornament(this.color);
  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(Icons.local_florist_rounded, size: 15, color: color),
      const SizedBox(width: 14),
      Icon(Icons.spa_rounded, size: 17, color: color),
      const SizedBox(width: 14),
      Icon(Icons.local_florist_rounded, size: 15, color: color),
    ],
  );
}

/// এক কার্ডেই সব: badge, title, কখন পড়বে, আরবি, উচ্চারণ, অর্থ, সূত্র।
class LibraryCard extends StatelessWidget {
  final LibraryStyle style;
  final String category;
  final String title;
  final String when;
  final String arabic;
  final String transliteration;
  final String meaning;
  final String source;
  final String gradeLabel;
  final String bookmarkKey;
  final String? countLabel;
  final VoidCallback? onTap;
  final bool compact;

  const LibraryCard({
    super.key,
    required this.style,
    required this.category,
    required this.title,
    required this.when,
    required this.arabic,
    this.transliteration = '',
    required this.meaning,
    required this.source,
    this.gradeLabel = '',
    required this.bookmarkKey,
    this.countLabel,
    this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final font = DeenStore.arabicFont;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: style.gradient,
            ),
            boxShadow: [
              BoxShadow(
                color: style.gradient.last.withValues(alpha: 0.35),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              children: [
                Positioned(
                  right: -18,
                  top: -18,
                  child: Transform.rotate(
                    angle: 0.3,
                    child: Icon(
                      Icons.local_florist_rounded,
                      size: 110,
                      color: Colors.white.withValues(alpha: 0.13),
                    ),
                  ),
                ),
                Positioned(
                  left: -20,
                  bottom: -22,
                  child: Transform.rotate(
                    angle: -0.25,
                    child: Icon(
                      Icons.eco_rounded,
                      size: 96,
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: style.accent.withValues(alpha: 0.20),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${style.icon} $category',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: style.accent,
                              ),
                            ),
                          ),
                          const Spacer(),
                          ListenableBuilder(
                            listenable: Hive.box('deen_meta').listenable(),
                            builder: (context, _) {
                              final saved = DeenStore.isBookmarked(bookmarkKey);
                              return IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    DeenStore.toggleBookmark(bookmarkKey),
                                icon: Icon(
                                  saved
                                      ? Icons.bookmark_rounded
                                      : Icons.bookmark_border_rounded,
                                  color: saved ? style.accent : Colors.white70,
                                  size: 20,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      _Ornament(style.accent),
                      const SizedBox(height: 6),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      if (when.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            when,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ),
                      if (arabic.isNotEmpty && arabic != '—') ...[
                        const SizedBox(height: 14),
                        Directionality(
                          textDirection: TextDirection.rtl,
                          child: Text(
                            arabic,
                            textAlign: TextAlign.center,
                            maxLines: compact ? 3 : null,
                            overflow: compact ? TextOverflow.ellipsis : null,
                            style: TextStyle(
                              fontFamily: font,
                              fontSize: compact ? 24 : 28,
                              height: 1.9,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                      if (transliteration.isNotEmpty && !compact) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            'বাংলায় উচ্চারণ',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: style.accent,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: SelectableText(
                            transliteration,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.75,
                              color: Colors.white.withValues(alpha: 0.95),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      _Ornament(style.accent),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          meaning,
                          maxLines: compact ? 3 : null,
                          overflow: compact ? TextOverflow.ellipsis : null,
                          style: const TextStyle(
                            fontSize: 13.5,
                            height: 1.65,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: style.accent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              source,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF112233),
                              ),
                            ),
                          ),
                          if (gradeLabel.isNotEmpty) _outlineChip(gradeLabel),
                          if (countLabel != null) _outlineChip(countLabel!),
                          _actionChip(
                            context,
                            '🔊 শুনুন',
                            () => speakPron(arabic),
                          ),
                          _actionChip(
                            context,
                            '↗ Share',
                            () => copyShare(
                              context,
                              '$title\n$arabic\n'
                              '${transliteration.isEmpty ? '' : 'উচ্চারণ: $transliteration\n'}'
                              '$meaning\n— $source',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _Ornament(style.accent),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _outlineChip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      border: Border.all(color: Colors.white.withValues(alpha: 0.4)),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      label,
      style: const TextStyle(fontSize: 11, color: Colors.white),
    ),
  );

  Widget _actionChip(BuildContext context, String label, VoidCallback onTap) =>
      Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: _outlineChip(label),
        ),
      );
}

extension DuaCardX on DuaItem {
  LibraryCard card({VoidCallback? onTap, bool compact = false}) => LibraryCard(
    style: duaStyle(section),
    category: section,
    title: displayTitle,
    when: displayWhen,
    arabic: arabic,
    transliteration: transliteration,
    meaning: bangla,
    source: hasSource ? source : 'source নেই',
    gradeLabel: authenticityLabel,
    bookmarkKey: 'dua:$id',
    countLabel: (count != null && count! > 1) ? '× ${bnNum(count!)} বার' : null,
    onTap: onTap,
    compact: compact,
  );
}

extension HadithCardX on HadithItem {
  LibraryCard card({VoidCallback? onTap, bool compact = false}) => LibraryCard(
    style: hadithStyle(topic),
    category: topic,
    title: displayTitle,
    when: displayWhen,
    arabic: arabic,
    // পুরোনো ২০ হাদিসেও dataset-এ উচ্চারণ নেই — হারাকাত
    // থেকে অক্ষরভিত্তিক আনুমানিক।
    transliteration: ArabicBanglaTransliteration.of(arabic),
    meaning: bangla,
    source: sourceLabel,
    gradeLabel: grade,
    bookmarkKey: 'hadith:$id',
    onTap: onTap,
    compact: compact,
  );
}

/// Category grid কার্ড।
class LibraryCategoryCard extends StatelessWidget {
  final LibraryStyle style;
  final String name;
  final int count;
  final VoidCallback onTap;
  const LibraryCategoryCard({
    super.key,
    required this.style,
    required this.name,
    required this.count,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: style.gradient,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(style.icon, style: const TextStyle(fontSize: 28)),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${bnNum(count)}টি',
                    style: TextStyle(fontSize: 11.5, color: style.accent),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lifeos/services/ai_enhancer.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/note_meta.dart';
import 'package:lifeos/services/quran_studio_service.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/ai_key_gate.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/moon_background.dart';
import 'package:lifeos/widgets/quran_cards.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 🎬 YouTube Creator Studio — আয়াত থেকে Shorts কার্ড, SRT, title,
/// thumbnail, content পরিকল্পনা, script ও আইডিয়া খাতা।
class CreatorStudioScreen extends StatefulWidget {
  final SurahItem? surah;
  final SurahAyah? ayah;
  const CreatorStudioScreen({super.key, this.surah, this.ayah});

  @override
  State<CreatorStudioScreen> createState() => _CreatorStudioScreenState();
}

class _CreatorStudioScreenState extends State<CreatorStudioScreen> {
  List<SurahItem>? _surahs;
  SurahItem? _surah;
  SurahAyah? _ayah;
  int _palette = 0;
  final _cardKey = GlobalKey();
  final _thumbKey = GlobalKey();
  final _channelCtrl = TextEditingController();
  final _ideaCtrl = TextEditingController();
  final _thumbTitleCtrl = TextEditingController();
  String? _aiText;
  bool _aiBusy = false;

  static const _palettes = [
    (Color(0xFF14532D), Color(0xFF0A2E22)),
    (Color(0xFF1E2A5A), Color(0xFF141D42)),
    (Color(0xFF5B2A86), Color(0xFF3B1D5E)),
    (Color(0xFF86392A), Color(0xFF5E2A1D)),
    (Color(0xFF0F4C5C), Color(0xFF083344)),
  ];

  @override
  void initState() {
    super.initState();
    _channelCtrl.text = QuranStudio.channelName;
    _load();
  }

  @override
  void dispose() {
    _channelCtrl.dispose();
    _ideaCtrl.dispose();
    _thumbTitleCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await DeenSeed.surahs();
    if (!mounted) return;
    setState(() {
      _surahs = list;
      _surah =
          widget.surah ??
          list.where((s) => s.index == 18).firstOrNull ??
          list.firstOrNull;
      _ayah = widget.ayah ?? _surah?.ayahs.firstOrNull;
    });
  }

  String get _ref => _surah == null || _ayah == null
      ? ''
      : 'সূরা ${_surah!.name} ${QuranStudio.bnNum(_surah!.index)}:${QuranStudio.bnNum(_ayah!.n)}';

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: _surahs == null
                ? const Center(
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: Icon(
                              Icons.arrow_back_rounded,
                              color: c.textSecondary,
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '🎬 Creator Studio',
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
                                    color: c.textPrimary,
                                  ),
                                ),
                                Text(
                                  'আয়াত থেকে YouTube Shorts-এর সবকিছু',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _pickerCard(c),
                      const SizedBox(height: 12),
                      _shortsCard(c),
                      const SizedBox(height: 12),
                      _toolsCard(c),
                      const SizedBox(height: 12),
                      _thumbnailCard(c),
                      const SizedBox(height: 12),
                      _planCard(c),
                      const SizedBox(height: 12),
                      _ideasCard(c),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(AppColors c, IconData icon, String title) => Row(
    children: [
      Icon(icon, size: 19, color: c.glow),
      const SizedBox(width: 9),
      Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w900,
          color: c.textPrimary,
        ),
      ),
    ],
  );

  Widget _pickerCard(AppColors c) {
    final surahs = _surahs!;
    return QuranCard(
      decor: '🌸',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(c, Icons.menu_book_rounded, 'আয়াত বেছে নিন'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<int>(
                  initialValue: _surah?.index,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'সূরা',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final s in surahs)
                      DropdownMenuItem(
                        value: s.index,
                        child: Text('${QuranStudio.bnNum(s.index)}. ${s.name}'),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _surah = surahs.where((s) => s.index == v).firstOrNull;
                    _ayah = _surah?.ayahs.firstOrNull;
                  }),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<int>(
                  initialValue: _ayah?.n,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'আয়াত',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final a in _surah?.ayahs ?? const <SurahAyah>[])
                      DropdownMenuItem(
                        value: a.n,
                        child: Text(QuranStudio.bnNum(a.n)),
                      ),
                  ],
                  onChanged: (v) => setState(
                    () => _ayah = _surah?.ayahs
                        .where((a) => a.n == v)
                        .firstOrNull,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _channelCtrl,
            decoration: const InputDecoration(
              labelText: 'Channel-এর নাম (কার্ডে দেখাবে)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) {
              QuranStudio.saveChannelName(v);
              setState(() {});
            },
          ),
          if (_ayah != null) ...[
            const SizedBox(height: 10),
            Text(
              _ayah!.bn,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: c.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _paletteRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < _palettes.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: InkWell(
              onTap: () => setState(() => _palette = i),
              child: CircleAvatar(
                radius: 15,
                backgroundColor: _palettes[i].$1,
                child: _palette == i
                    ? const Icon(Icons.check, size: 15, color: Colors.white)
                    : null,
              ),
            ),
          ),
      ],
    );
  }

  static const _galleryChannel = MethodChannel('lifeos/gallery');

  Future<void> _saveOrShare(
    GlobalKey key,
    String name, {
    required bool share,
  }) async {
    final bytes = await capturePng(key);
    if (bytes == null) return;
    if (share) {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$name.png');
      await file.writeAsBytes(bytes);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
      return;
    }
    // Save সরাসরি Gallery-র LifeOS album-এ (MediaStore)।
    String? saved;
    try {
      saved = await _galleryChannel.invokeMethod<String>('saveImage', {
        'bytes': Uint8List.fromList(bytes),
        'name': name,
      });
    } on PlatformException {
      saved = null;
    } on MissingPluginException {
      saved = null;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved != null
              ? 'Gallery-তে save হয়েছে (LifeOS album)'
              : 'Gallery-তে save হয়নি — Share দিয়ে পাঠিয়ে নিন',
        ),
      ),
    );
  }

  Widget _shortsCard(AppColors c) {
    if (_surah == null || _ayah == null) return const SizedBox.shrink();
    return QuranCard(
      decor: '🦋',
      child: Column(
        children: [
          _sectionTitle(c, Icons.smartphone_rounded, 'Shorts কার্ড (৯:১৬)'),
          const SizedBox(height: 12),
          Center(
            child: SizedBox(
              width: 230,
              child: RepaintBoundary(
                key: _cardKey,
                child: AyahImageCard(
                  arabic: _ayah!.ar,
                  meaning: _ayah!.bn,
                  reference: _ref,
                  channel: _channelCtrl.text,
                  bgA: _palettes[_palette].$1,
                  bgB: _palettes[_palette].$2,
                  ratio: 9 / 16,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _paletteRow(),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _saveOrShare(
                    _cardKey,
                    'shorts-${_surah!.index}-${_ayah!.n}',
                    share: false,
                  ),
                  icon: const Icon(Icons.save_alt_rounded, size: 17),
                  label: const Text('Save'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _saveOrShare(
                    _cardKey,
                    'shorts-${_surah!.index}-${_ayah!.n}',
                    share: true,
                  ),
                  icon: const Icon(Icons.share_rounded, size: 17),
                  label: const Text('Share'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _toolsCard(AppColors c) {
    return QuranCard(
      decor: '🌿',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(
            c,
            Icons.auto_awesome_rounded,
            'Caption, Title ও Script',
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              FilledButton.icon(
                onPressed: _shareSrt,
                icon: const Icon(Icons.subtitles_rounded, size: 16),
                label: const Text('SRT caption'),
              ),
              OutlinedButton.icon(
                onPressed: _aiBusy ? null : _aiTitle,
                icon: const Icon(Icons.title_rounded, size: 16),
                label: const Text('AI title ও বর্ণনা'),
              ),
              OutlinedButton.icon(
                onPressed: _aiBusy ? null : _aiScript,
                icon: const Icon(Icons.mic_rounded, size: 16),
                label: const Text('AI script'),
              ),
            ],
          ),
          if (_aiBusy) ...[
            const SizedBox(height: 12),
            const Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
          ],
          if (_aiText != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: c.textSecondary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                _aiText!,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.65,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: _aiText!));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Copy হয়েছে')),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                ),
                TextButton.icon(
                  onPressed: () {
                    final list = QuranStudio.scripts()
                      ..insert(0, {
                        'title': _ref,
                        'body': _aiText,
                        'at': DateTime.now().toIso8601String(),
                      });
                    QuranStudio.saveScripts(list);
                    // Notes-এর YouTube Script folder-এ serialসহ যোগ।
                    final note = YoutubeScriptNotes.addScript(
                      title: _ref,
                      content: _aiText ?? '',
                    );
                    final serial = YoutubeScriptNotes.serialOf(note.id);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Script save হয়েছে — Notes-এর YouTube Script '
                          'folder-এ ${serial == null ? '' : 'সিরিয়াল ${QuranStudio.bnNum(serial)}'}',
                        ),
                      ),
                    );
                    setState(() {});
                  },
                  icon: const Icon(Icons.bookmark_add_rounded, size: 16),
                  label: const Text('Save'),
                ),
              ],
            ),
          ],
          if (QuranStudio.scripts().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Save করা script: ${QuranStudio.bnNum(QuranStudio.scripts().length)}টা',
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _shareSrt() async {
    if (_surah == null || _ayah == null) return;
    final srt = QuranStudio.buildSrt(
      arabic: _ayah!.ar,
      meaning: _ayah!.bn,
      reference: _ref,
    );
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/ayah-${_surah!.index}-${_ayah!.n}.srt');
    await file.writeAsString(srt);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: 'Remotion-এ বসানোর SRT'),
    );
  }

  Future<void> _aiTitle() async {
    if (_surah == null || _ayah == null) return;
    if (!await ensureAiReady(context, feature: 'AI title বানাতে')) return;
    if (!mounted) return;
    setState(() {
      _aiBusy = true;
      _aiText = null;
    });
    final raw = await AiEnhancer.completeJson(
      'তুমি বাংলা YouTube Shorts-এর সহায়ক। শুধু JSON দাও।',
      'সূরা ${_surah!.name} ${_surah!.index}:${_ayah!.n}\nঅর্থ: ${_ayah!.bn}\n'
          'JSON: {"titles":["৩টা আকর্ষণীয় বাংলা title"],'
          '"description":"ছোট বর্ণনা","hashtags":["#কুরআন"]}',
      task: 'Creator Studio',
    );
    if (!mounted) return;
    setState(() => _aiBusy = false);
    if (raw == null) {
      setState(
        () =>
            _aiText = 'AI পাওয়া যায়নি — AI চালু আছে কিনা ও ইন্টারনেট দেখুন।',
      );
      return;
    }
    try {
      final map =
          jsonDecode(raw.replaceAll(RegExp(r'```json|```'), '').trim()) as Map;
      final titles = (map['titles'] as List? ?? []).join('\n• ');
      final tags = (map['hashtags'] as List? ?? []).join(' ');
      setState(
        () => _aiText =
            'Title:\n• $titles\n\nবর্ণনা:\n${map['description'] ?? ''}\n\n$tags',
      );
    } catch (_) {
      setState(() => _aiText = raw);
    }
  }

  Future<void> _aiScript() async {
    if (_surah == null || _ayah == null) return;
    if (!await ensureAiReady(context, feature: 'AI script বানাতে')) return;
    if (!mounted) return;
    setState(() {
      _aiBusy = true;
      _aiText = null;
    });
    final raw = await AiEnhancer.completeJson(
      'তুমি বাংলা YouTube Shorts-এর script লেখক। শুধু JSON দাও। '
          'ধর্মীয় তথ্যে নিশ্চিত না হলে বানিয়ে লিখো না।',
      'সূরা ${_surah!.name} ${_surah!.index}:${_ayah!.n}\nঅর্থ: ${_ayah!.bn}\n'
          '৩০-৪৫ সেকেন্ডের বাংলা script JSON: {"script":"পুরো script",'
          '"hook":"প্রথম ৩ সেকেন্ডের লাইন"}',
      task: 'Creator Studio',
    );
    if (!mounted) return;
    setState(() => _aiBusy = false);
    if (raw == null) {
      setState(
        () =>
            _aiText = 'AI পাওয়া যায়নি — AI চালু আছে কিনা ও ইন্টারনেট দেখুন।',
      );
      return;
    }
    try {
      final map =
          jsonDecode(raw.replaceAll(RegExp(r'```json|```'), '').trim()) as Map;
      setState(
        () => _aiText = 'Hook: ${map['hook'] ?? ''}\n\n${map['script'] ?? ''}',
      );
    } catch (_) {
      setState(() => _aiText = raw);
    }
  }

  Widget _thumbnailCard(AppColors c) {
    if (_surah == null || _ayah == null) return const SizedBox.shrink();
    return QuranCard(
      decor: '🕊️',
      child: Column(
        children: [
          _sectionTitle(c, Icons.image_rounded, 'Thumbnail (১৬:৯)'),
          const SizedBox(height: 11),
          TextField(
            controller: _thumbTitleCtrl,
            decoration: const InputDecoration(
              labelText: 'Thumbnail-এর বড় লেখা',
              hintText: 'যেমন: ধৈর্যের সবচেয়ে সুন্দর আয়াত',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          RepaintBoundary(
            key: _thumbKey,
            child: AyahImageCard(
              arabic: _ayah!.ar,
              meaning: _ayah!.bn,
              reference: _ref,
              channel: _channelCtrl.text,
              bgA: _palettes[_palette].$1,
              bgB: _palettes[_palette].$2,
              ratio: 16 / 9,
              bigTitle: _thumbTitleCtrl.text,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _saveOrShare(
                    _thumbKey,
                    'thumbnail-${_surah!.index}-${_ayah!.n}',
                    share: false,
                  ),
                  icon: const Icon(Icons.save_alt_rounded, size: 17),
                  label: const Text('Save'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _saveOrShare(
                    _thumbKey,
                    'thumbnail-${_surah!.index}-${_ayah!.n}',
                    share: true,
                  ),
                  icon: const Icon(Icons.share_rounded, size: 17),
                  label: const Text('Share'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _planCard(AppColors c) {
    final plan = QuranStudio.contentPlan();
    return QuranCard(
      decor: '🌸',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _sectionTitle(
                  c,
                  Icons.calendar_month_rounded,
                  'Content পরিকল্পনা',
                ),
              ),
              TextButton.icon(
                onPressed: _surah == null || _ayah == null
                    ? null
                    : () {
                        final list = QuranStudio.contentPlan()
                          ..insert(0, {
                            'surah': _surah!.index,
                            'ayah': _ayah!.n,
                            'title': _ref,
                            'date': DateTime.now().toIso8601String(),
                            'done': false,
                          });
                        QuranStudio.saveContentPlan(list);
                        setState(() {});
                      },
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('এই আয়াত যোগ করুন'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (plan.isEmpty)
            Text(
              'পরিকল্পনা খালি — আয়াত যোগ করুন। Taskflow-এর YouTube template দিয়েও কাজ সাজানো যাবে।',
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            )
          else
            for (var i = 0; i < plan.length; i++)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: plan[i]['done'] == true,
                title: Text(
                  '${plan[i]['title']}',
                  style: TextStyle(
                    fontSize: 12.5,
                    decoration: plan[i]['done'] == true
                        ? TextDecoration.lineThrough
                        : null,
                    color: c.textPrimary,
                  ),
                ),
                subtitle: Text(
                  (plan[i]['date'] as String? ?? '').split('T').first,
                  style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                ),
                secondary: IconButton(
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: c.textSecondary,
                  ),
                  onPressed: () {
                    final list = QuranStudio.contentPlan()..removeAt(i);
                    QuranStudio.saveContentPlan(list);
                    setState(() {});
                  },
                ),
                onChanged: (v) {
                  final list = QuranStudio.contentPlan();
                  list[i]['done'] = v ?? false;
                  QuranStudio.saveContentPlan(list);
                  setState(() {});
                },
              ),
        ],
      ),
    );
  }

  Widget _ideasCard(AppColors c) {
    final ideas = QuranStudio.ideas();
    return QuranCard(
      decor: '🦋',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(c, Icons.lightbulb_rounded, 'আইডিয়া খাতা'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ideaCtrl,
                  decoration: const InputDecoration(
                    hintText: 'ঝটপট আইডিয়া লিখুন…',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _addIdea(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _addIdea, child: const Text('যোগ')),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < ideas.length; i++)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Text('💡'),
              title: Text(
                '${ideas[i]['text']}',
                style: TextStyle(fontSize: 12.5, color: c.textPrimary),
              ),
              trailing: IconButton(
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: c.textSecondary,
                ),
                onPressed: () {
                  final list = QuranStudio.ideas()..removeAt(i);
                  QuranStudio.saveIdeas(list);
                  setState(() {});
                },
              ),
            ),
        ],
      ),
    );
  }

  void _addIdea() {
    final text = _ideaCtrl.text.trim();
    if (text.isEmpty) return;
    final list = QuranStudio.ideas()
      ..insert(0, {'text': text, 'at': DateTime.now().toIso8601String()});
    QuranStudio.saveIdeas(list);
    _ideaCtrl.clear();
    setState(() {});
  }
}

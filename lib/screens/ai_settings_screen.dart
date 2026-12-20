import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../services/ai_enhancer.dart';
import '../services/ai_fix_store.dart';
import '../services/ai_key_store.dart';
import '../services/ai_settings.dart';
import '../theme/app_theme.dart';
import '../widgets/app_background.dart';

/// AI পেজ — নিজের Gemini/ChatGPT key, সংযোগ পরীক্ষা, ধাপ, token হিসাব।
/// Key শুধু ফোনের সুরক্ষিত জায়গায় থাকে, backup-এ যায় না।
class AiSettingsScreen extends StatelessWidget {
  const AiSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: c.background,
      body: AppBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: c.textPrimary,
                      ),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'AI সেটিংস',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'নিজের API key দিয়ে AI চালান',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 32),
                  child: AiSettingsBody(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Settings-এর ভেতরেও একই অংশ বসে।
class AiSettingsBody extends StatefulWidget {
  const AiSettingsBody({super.key});

  @override
  State<AiSettingsBody> createState() => _AiSettingsBodyState();
}

class _AiSettingsBodyState extends State<AiSettingsBody> {
  final _keyCtrl = TextEditingController();
  bool _showKey = false;
  bool _testing = false;
  String? _savedMasked;
  String? _status;
  bool _statusOk = false;
  String _loadedProvider = '';

  @override
  void initState() {
    super.initState();
    _loadKey();
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadKey() async {
    final provider = AiSettings.provider;
    final key = await AiKeyStore.read(provider);
    if (!mounted) return;
    setState(() {
      _loadedProvider = provider;
      _savedMasked = key.isEmpty ? null : AiKeyStore.masked(key);
      _keyCtrl.text = '';
      _showKey = false;
    });
  }

  Future<void> _saveKey() async {
    final key = _keyCtrl.text.trim();
    if (key.isEmpty) return;
    await AiKeyStore.save(AiSettings.provider, key);
    await AiSettings.setOnlineEnabled(true);
    if (!mounted) return;
    setState(() {
      _savedMasked = AiKeyStore.masked(key);
      _keyCtrl.text = '';
      _status = 'Key সুরক্ষিত জায়গায় save হয়েছে। এবার সংযোগ পরীক্ষা করুন।';
      _statusOk = true;
    });
  }

  Future<void> _deleteKey() async {
    await AiKeyStore.delete(AiSettings.provider);
    if (!mounted) return;
    setState(() {
      _savedMasked = null;
      _keyCtrl.text = '';
      _status = 'Key মুছে ফেলা হয়েছে।';
      _statusOk = false;
    });
  }

  Future<void> _test() async {
    if (_keyCtrl.text.trim().isNotEmpty) await _saveKey();
    setState(() {
      _testing = true;
      _status = null;
    });
    final error = await AiEnhancer.testConnection(AiSettings.provider);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _statusOk = error == null;
      _status =
          error ??
          'সংযোগ ঠিক আছে — ${AiEnhancer.providerName(AiSettings.provider)} '
              'উত্তর দিচ্ছে, মডেল ঠিক আছে।';
    });
  }

  Widget _card(AppColors c, Widget child, {bool selected = false}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected
              ? c.highPriority
              : c.textSecondary.withValues(alpha: 0.22),
          width: selected ? 1.4 : 1,
        ),
      ),
      child: child,
    );
  }

  Widget _providerCard(
    AppColors c, {
    required String provider,
    required String name,
    required String subtitle,
  }) {
    final selected = AiSettings.provider == provider;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        await AiSettings.setProvider(provider);
        await AiSettings.setOnlineEnabled(true);
        await _loadKey();
        if (mounted) setState(() => _status = null);
      },
      child: _card(
        c,
        Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? c.highPriority : c.textSecondary,
              size: 24,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        selected: selected,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    if (_loadedProvider != AiSettings.provider) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadKey());
    }
    final providerName = AiEnhancer.providerName(AiSettings.provider);
    return ValueListenableBuilder(
      valueListenable: Hive.box('settings')
          .listenable(keys: const ['ai_online_enabled', 'ai_provider']),
      builder: (context, Box<dynamic> box, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Online AI',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                    Text(
                      AiSettings.onlineEnabled
                          ? 'key থাকলে online, না পারলে offline বট'
                          : 'বন্ধ — শুধু offline বট চলবে',
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              Switch(
                value: AiSettings.onlineEnabled,
                activeTrackColor: c.highPriority,
                onChanged: (v) => AiSettings.setOnlineEnabled(v),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'কোন AI ব্যবহার করবেন',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          _providerCard(
            c,
            provider: AiSettings.gemini,
            name: 'Gemini',
            subtitle: 'Google · free সীমা আছে',
          ),
          const SizedBox(height: 8),
          _providerCard(
            c,
            provider: AiSettings.openai,
            name: 'ChatGPT',
            subtitle: 'OpenAI · key-তে টাকা লাগে',
          ),
          const SizedBox(height: 18),
          Text(
            '$providerName API key',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          if (_savedMasked != null && _keyCtrl.text.isEmpty)
            _card(
              c,
              Row(
                children: [
                  Icon(Icons.key_rounded, size: 18, color: c.income),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _savedMasked!,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    'save আছে',
                    style: TextStyle(fontSize: 12, color: c.income),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: _keyCtrl,
            obscureText: !_showKey,
            autocorrect: false,
            enableSuggestions: false,
            style: TextStyle(color: c.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              hintText: _savedMasked == null
                  ? 'এখানে key paste করুন'
                  : 'নতুন key বসাতে এখানে paste করুন',
              hintStyle: TextStyle(color: c.textSecondary),
              filled: true,
              fillColor: c.cardColor,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: c.textSecondary.withValues(alpha: 0.25),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: c.textSecondary.withValues(alpha: 0.25),
                ),
              ),
              suffixIcon: TextButton(
                onPressed: () => setState(() => _showKey = !_showKey),
                child: Text(
                  _showKey ? 'লুকান' : 'দেখান',
                  style: TextStyle(color: c.highPriority),
                ),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Text(
            'Key ফোনের সুরক্ষিত জায়গায় থাকবে, backup-এ যাবে না, '
            'কারও কাছে যাবে না।',
            style: TextStyle(fontSize: 12.5, color: c.textSecondary),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _testing ? null : _test,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.highPriority,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _testing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text(
                          'সংযোগ পরীক্ষা',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: _savedMasked == null ? null : _deleteKey,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.expense,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Key মুছুন',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
          if (_keyCtrl.text.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _saveKey,
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.textPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Key save করুন'),
              ),
            ),
          ],
          if (_status != null) ...[
            const SizedBox(height: 12),
            _card(
              c,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _statusOk
                        ? Icons.check_circle_rounded
                        : Icons.error_outline_rounded,
                    color: _statusOk ? c.income : c.expense,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _status!,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _statusOk ? c.income : c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          _navCard(
            c,
            title: 'কীভাবে key বানাবেন',
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const AiKeyGuideScreen())),
          ),
          const SizedBox(height: 8),
          _navCard(
            c,
            title: 'Token ব্যবহারের হিসাব',
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const AiUsageScreen())),
          ),
          const SizedBox(height: 18),
          Text(
            'শেখা',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder(
            valueListenable: Hive.box('learned_fixes').listenable(),
            builder: (context, box, _) => _card(
              c,
              Row(
                children: [
                  Icon(Icons.school_rounded, size: 18, color: c.secondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${AiFixStore.learnedWords.length} শব্দ + '
                      '${AiFixStore.learnedEmoji.length} এমোজি শিখেছি',
                      style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await AiFixStore.clear();
                      if (context.mounted) setState(() {});
                    },
                    child: Text(
                      'শেখা মুছুন',
                      style: TextStyle(color: c.expense, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navCard(
    AppColors c, {
    required String title,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: _card(
        c,
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.textSecondary),
          ],
        ),
      ),
    );
  }
}

Future<void> _openExternal(String url) async {
  try {
    final ok = await const MethodChannel('lifeos/clipboard')
        .invokeMethod<bool>('openUrl', {'url': url});
    if (ok == true) return;
  } catch (_) {
    // নিচে copy
  }
  await Clipboard.setData(ClipboardData(text: url));
}

/// কীভাবে key বানাবেন — বাংলা/English ধাপ, Gemini/ChatGPT দুটোই।
class AiKeyGuideScreen extends StatefulWidget {
  const AiKeyGuideScreen({super.key});

  @override
  State<AiKeyGuideScreen> createState() => _AiKeyGuideScreenState();
}

class _AiKeyGuideScreenState extends State<AiKeyGuideScreen> {
  bool _bangla = true;
  String _provider = AiSettings.gemini;

  List<(String, String)> get _steps {
    if (_provider == AiSettings.gemini) {
      return _bangla
          ? const [
              ('Google AI Studio খুলুন', 'নিচের বোতামে চাপ দিলে সরাসরি খুলবে।'),
              (
                'Google account দিয়ে ঢুকুন',
                'যে account ব্যবহার করেন সেটাই চলবে।',
              ),
              ('“Get API key” চাপুন', 'তারপর “Create API key” বেছে নিন।'),
              ('Key copy করুন', 'লম্বা লেখাটা পুরোটা copy করুন।'),
              ('এখানে বসান', 'AI পেজে paste করে সংযোগ পরীক্ষা করুন।'),
            ]
          : const [
              ('Open Google AI Studio', 'Tap the button below to open it.'),
              ('Sign in with Google', 'Your usual Google account works.'),
              ('Tap “Get API key”', 'Then choose “Create API key”.'),
              ('Copy the key', 'Copy the whole long text.'),
              (
                'Paste it here',
                'Paste on the AI page and test the connection.',
              ),
            ];
    }
    return _bangla
        ? const [
            ('OpenAI Platform খুলুন', 'নিচের বোতামে চাপ দিলে সরাসরি খুলবে।'),
            ('Account দিয়ে ঢুকুন', 'ChatGPT account থাকলেই হবে।'),
            (
              'API keys-এ যান',
              '“Create new secret key” চাপুন। টাকা/billing লাগতে পারে।',
            ),
            ('Key copy করুন', 'একবারই দেখায় — লম্বা লেখাটা পুরোটা copy করুন।'),
            ('এখানে বসান', 'AI পেজে paste করে সংযোগ পরীক্ষা করুন।'),
          ]
        : const [
            ('Open OpenAI Platform', 'Tap the button below to open it.'),
            ('Sign in', 'Your ChatGPT account works.'),
            (
              'Go to API keys',
              'Tap “Create new secret key”. Billing may be required.',
            ),
            ('Copy the key', 'It is shown only once — copy the whole text.'),
            ('Paste it here', 'Paste on the AI page and test the connection.'),
          ];
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final isGemini = _provider == AiSettings.gemini;
    return Scaffold(
      backgroundColor: c.background,
      body: AppBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: c.textPrimary,
                      ),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'কীভাবে key বানাবেন',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w900,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'ধাপে ধাপে, সহজ করে',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        _chip(c, 'বাংলা', _bangla, () {
                          setState(() => _bangla = true);
                        }),
                        _chip(c, 'English', !_bangla, () {
                          setState(() => _bangla = false);
                        }),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        _chip(c, 'Gemini', isGemini, () {
                          setState(() => _provider = AiSettings.gemini);
                        }),
                        _chip(c, 'ChatGPT', !isGemini, () {
                          setState(() => _provider = AiSettings.openai);
                        }),
                      ],
                    ),
                    const SizedBox(height: 16),
                    for (var i = 0; i < _steps.length; i++) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: c.cardColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: c.textSecondary.withValues(alpha: 0.22),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: c.highPriority,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _steps[i].$1,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    _steps[i].$2,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    FilledButton(
                      onPressed: () => _openExternal(
                        isGemini
                            ? 'https://aistudio.google.com/app/apikey'
                            : 'https://platform.openai.com/api-keys',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.highPriority,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isGemini
                            ? 'Google AI Studio খুলুন'
                            : 'OpenAI Platform খুলুন',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isGemini
                          ? 'সৎ কথা: Gemini-র free সীমা আছে, সীমা শেষ হলে '
                                'পরের দিন আবার চলবে।'
                          : 'সৎ কথা: ChatGPT key-তে টাকা লাগে — ব্যবহার '
                                'অনুযায়ী খরচ হবে, হিসাব Token পেজে দেখা যাবে।',
                      style: TextStyle(
                        fontSize: 13,
                        color: c.textSecondary,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(AppColors c, String label, bool selected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: c.highPriority,
      backgroundColor: c.cardColor,
      labelStyle: TextStyle(
        color: selected ? Colors.black : c.textPrimary,
        fontWeight: FontWeight.w800,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      side: BorderSide(color: c.textSecondary.withValues(alpha: 0.3)),
    );
  }
}

/// Token ব্যবহার — আজ/এই মাস/সব, কাজ অনুযায়ী।
class AiUsageScreen extends StatefulWidget {
  const AiUsageScreen({super.key});

  @override
  State<AiUsageScreen> createState() => _AiUsageScreenState();
}

class _AiUsageScreenState extends State<AiUsageScreen> {
  String _range = 'today';

  String _num(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final summary = AiUsageStore.summary(_range);
    final month = AiUsageStore.summary('month');
    final tasks = summary.byTask.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maxTask = tasks.isEmpty ? 1 : tasks.first.value;
    final rangeLabel = switch (_range) {
      'today' => 'আজ',
      'month' => 'এই মাসে',
      _ => 'সব মিলিয়ে',
    };
    return Scaffold(
      backgroundColor: c.background,
      body: AppBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: c.textPrimary,
                      ),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Token ব্যবহার',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w900,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'কত খরচ হচ্ছে, পরিষ্কার হিসাব',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (value, label) in const [
                          ('today', 'আজ'),
                          ('month', 'এই মাস'),
                          ('all', 'সব'),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: _range == value,
                            onSelected: (_) => setState(() => _range = value),
                            selectedColor: c.highPriority,
                            backgroundColor: c.cardColor,
                            labelStyle: TextStyle(
                              color: _range == value
                                  ? Colors.black
                                  : c.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            side: BorderSide(
                              color: c.textSecondary.withValues(alpha: 0.3),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: c.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: c.textSecondary.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$rangeLabel মোট token',
                            style: TextStyle(
                              fontSize: 13,
                              color: c.textSecondary,
                            ),
                          ),
                          Text(
                            _num(summary.totalTokens),
                            style: TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w900,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            '${summary.calls} বার ডাকা হয়েছে · '
                            'পাঠানো ${_num(summary.inputTokens)} · '
                            'উত্তর ${_num(summary.outputTokens)}'
                            '${summary.hasEstimated ? ' · কিছু হিসাব আনুমানিক' : ''}',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            AiSettings.provider == AiSettings.gemini
                                ? 'Gemini free সীমায় থাকলে খরচ ৳0 — সীমা '
                                      'শেষ হলে app জানিয়ে দেবে।'
                                : 'ChatGPT-তে token অনুযায়ী টাকা কাটে — '
                                      'আসল খরচ OpenAI-এর পেজে দেখুন।',
                            style: TextStyle(fontSize: 12.5, color: c.income),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'কোন কাজে কত',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (tasks.isEmpty)
                      Text(
                        'এখনো কোনো AI কাজ হয়নি — হিসাব এখানে জমবে।',
                        style: TextStyle(color: c.textSecondary),
                      ),
                    for (final e in tasks) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              e.key,
                              style: TextStyle(
                                fontSize: 14,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            _num(e.value),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: e.value / maxTask,
                          minHeight: 8,
                          backgroundColor: c.textSecondary.withValues(
                            alpha: 0.2,
                          ),
                          color: c.highPriority,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: c.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: c.textSecondary.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'এই মাসে মোট',
                            style: TextStyle(
                              fontSize: 13,
                              color: c.textSecondary,
                            ),
                          ),
                          Text(
                            '${_num(month.totalTokens)} token',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: c.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton(
                      onPressed: () async {
                        await AiUsageStore.clear();
                        if (mounted) setState(() {});
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.expense,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'হিসাব মুছে ফেলুন',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

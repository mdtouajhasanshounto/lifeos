import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/services/ai_enhancer.dart';
import 'package:lifeos/services/qr_types.dart';
import 'package:lifeos/services/screenshot_qr_logic.dart';
import 'package:lifeos/services/tree_text_parser.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/beautified_tree_card.dart';
import 'package:lifeos/widgets/note_chooser_sheet.dart';
import 'package:lifeos/screens/qr_history_screen.dart';

/// QR — এক পর্দায় তিন ভাগ: স্ক্যান / বানান / ইতিহাস।
/// ফলাফল চিনে কাজের বোতাম: Wi-Fi যোগ, লিংক খুলুন, কল, বিকাশ/নগদ copy।
class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen>
    with SingleTickerProviderStateMixin {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [
      BarcodeFormat.qrCode,
      BarcodeFormat.code128,
      BarcodeFormat.upcA,
      BarcodeFormat.ean13,
    ],
    detectionSpeed: DetectionSpeed.normal,
  );
  late final AnimationController _scanLine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat(reverse: true);

  int _tab = 0; // 0 স্ক্যান, 1 বানান, 2 ইতিহাস
  bool _torch = false;
  bool _scanLocked = false;
  bool _showSensitive = false;
  String? _lastValue;
  TreeBlueprint? _qrTree;
  bool _qrTreeLoading = false;

  @override
  void dispose() {
    _scanLine.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _setTab(int t) {
    setState(() => _tab = t);
    if (t == 0 && !_scanLocked) {
      _controller.start();
    } else if (t != 0) {
      _controller.stop();
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_scanLocked || _tab != 0) return;
    for (final b in capture.barcodes) {
      final value = b.rawValue;
      if (value != null && value.isNotEmpty) {
        _register(value);
        break;
      }
    }
  }

  Future<void> _register(String value) async {
    setState(() {
      _scanLocked = true;
      _lastValue = value;
      _qrTree = null;
    });
    HapticFeedback.mediumImpact();
    await _controller.stop();
    Hive.box('qr_history').add({
      'text': value,
      'time': DateTime.now().toIso8601String(),
      'pinned': false,
    });
  }

  Future<void> _pickFromGallery() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    try {
      final capture = await _controller.analyzeImage(file.path);
      final value = capture?.barcodes
          .map((b) => b.rawValue)
          .whereType<String>()
          .where((v) => v.isNotEmpty)
          .firstOrNull;
      if (value != null) {
        await _register(value);
      } else if (mounted) {
        _toast('QR পাওয়া যায়নি', isError: true);
      }
    } catch (e) {
      if (mounted) _toast('পড়া যায়নি: $e', isError: true);
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
      setState(() => _torch = !_torch);
    } catch (_) {}
  }

  void _resume() {
    setState(() {
      _scanLocked = false;
      _lastValue = null;
    });
    if (_tab == 0) _controller.start();
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(color: Colors.white)),
          backgroundColor: isError ? Colors.black87 : Colors.green,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _copy(String value, [String msg = 'কপি হয়েছে']) {
    Clipboard.setData(ClipboardData(text: value));
    _toast(msg);
  }

  void _makeTask(String value) {
    Hive.box<Task>('tasks').add(
      Task(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        title: QrScan.parse(value).typeLabel == 'টেক্সট'
            ? value
            : '${QrScan.parse(value).typeLabel}: ${qrPreview(QrScan.parse(value))}',
        createdAt: DateTime.now(),
        priority: 1,
      ),
    );
    _toast('✅ কাজ তৈরি হলো');
  }

  Future<void> _addToNote(QrScan scan) async {
    final dest = await NoteChooser.pick(context);
    if (dest == null) return;
    NoteChooser.appendTo(
      noteId: dest['id'] as String?,
      title: dest['title'] as String?,
      block: scan.toNoteBlock(),
    );
    _toast('নোটে যোগ হয়েছে: ${dest['title']}');
  }

  Future<void> _genQrTree(String value) async {
    if (_qrTree != null) {
      setState(() => _qrTree = null);
      return;
    }
    setState(() => _qrTreeLoading = true);
    try {
      final r = await AiEnhancer.enhance(
        value,
        allowOnline: true,
      ).timeout(const Duration(seconds: 20));
      if (!mounted) return;
      setState(() {
        _qrTree = r.tree;
        _qrTreeLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _qrTreeLoading = false);
    }
  }

  // ── ফলাফলের বোতাম ────────────────────────────────────────────────────

  Widget _action(
    AppColors c,
    IconData icon,
    String label,
    VoidCallback onTap, {
    Color? color,
  }) {
    final col = color ?? c.primary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: col.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: col.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: col),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: col,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _resultActions(AppColors c, QrScan scan) {
    final out = <Widget>[];
    switch (scan.type) {
      case QrType.url:
        out.add(
          _action(
            c,
            Icons.open_in_new_rounded,
            'লিংক খুলুন',
            () => qrOpenExternal(scan.fields['Link'] ?? scan.raw),
          ),
        );
      case QrType.wifi:
        out.add(
          _action(c, Icons.wifi_rounded, 'Wi-Fi যোগ করুন', () async {
            final p = scan.fields['Password'] ?? '';
            if (p.isNotEmpty)
              _copy(p, 'পাসওয়ার্ড কপি হয়েছে — Wi-Fi settings-এ বসান');
            await qrOpenWifiSettings();
          }),
        );
        if ((scan.fields['Password'] ?? '').isNotEmpty) {
          out.add(
            _action(
              c,
              Icons.password_rounded,
              'পাসওয়ার্ড copy',
              () => _copy(scan.fields['Password']!),
            ),
          );
        }
      case QrType.phone:
        out.add(
          _action(
            c,
            Icons.call_rounded,
            'কল করুন',
            () => qrOpenExternal('tel:${scan.fields['Number'] ?? ''}'),
          ),
        );
        out.add(
          _action(
            c,
            Icons.copy_rounded,
            'নম্বর copy',
            () => _copy(scan.fields['Number'] ?? scan.raw),
          ),
        );
      case QrType.payment:
        out.add(
          _action(
            c,
            Icons.payments_rounded,
            '${scan.fields['Service']} নম্বর copy',
            () => _copy(
              scan.fields['Number'] ?? scan.raw,
              '${scan.fields['Service']} নম্বর কপি হয়েছে',
            ),
            color: c.expense,
          ),
        );
        out.add(
          _action(
            c,
            Icons.call_rounded,
            'কল করুন',
            () => qrOpenExternal('tel:${scan.fields['Number'] ?? ''}'),
          ),
        );
      case QrType.email:
        out.add(
          _action(
            c,
            Icons.mail_rounded,
            'ইমেইল পাঠান',
            () => qrOpenExternal('mailto:${scan.fields['Email'] ?? ''}'),
          ),
        );
      case QrType.location:
        out.add(
          _action(
            c,
            Icons.map_rounded,
            'মানচিত্রে দেখুন',
            () => qrOpenExternal(
              'geo:${scan.fields['Latitude']},${scan.fields['Longitude']}',
            ),
          ),
        );
      case QrType.contact:
        if ((scan.fields['Phone'] ?? '').isNotEmpty) {
          out.add(
            _action(
              c,
              Icons.call_rounded,
              'কল করুন',
              () => qrOpenExternal('tel:${scan.fields['Phone']}'),
            ),
          );
        }
      case QrType.event:
      case QrType.text:
        break;
    }
    out.addAll([
      _action(c, Icons.copy_rounded, 'সব copy', () => _copy(scan.raw)),
      _action(c, Icons.note_add_rounded, 'নোটে রাখুন', () => _addToNote(scan)),
      _action(
        c,
        Icons.event_note_rounded,
        'কাজ বানান',
        () => _makeTask(scan.raw),
      ),
      _action(
        c,
        _qrTreeLoading
            ? Icons.hourglass_top_rounded
            : Icons.auto_awesome_rounded,
        'AI গাছ',
        () => _genQrTree(scan.raw),
        color: c.glow,
      ),
    ]);
    return out;
  }

  Widget _resultPanel(AppColors c, String value) {
    final scan = QrScan.parse(value);
    return Positioned(
      left: 12,
      right: 12,
      bottom: 12,
      child: SafeArea(
        top: false,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.6,
          ),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.surfaceColor.withValues(alpha: 0.97),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.primary.withValues(alpha: 0.3)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '${qrEmoji[scan.type] ?? '🔳'} ${scan.typeLabel} পাওয়া গেছে',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: c.primary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        setState(() => _showSensitive = !_showSensitive),
                    icon: Icon(
                      _showSensitive
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 18,
                      color: c.textSecondary,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: _resume,
                    icon: Icon(Icons.close_rounded, color: c.textSecondary),
                  ),
                ],
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      QrTypeCard(
                        scan: scan,
                        showSensitive: _showSensitive,
                        onOpenUrl: (u) => qrOpenExternal(u),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _resultActions(c, scan),
                      ),
                      if (_qrTree != null) ...[
                        const SizedBox(height: 10),
                        BeautifiedTreeCard(
                          raw: scan.raw,
                          blueprint: _qrTree!,
                          animate: false,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  onPressed: _resume,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                  label: const Text('আবার স্ক্যান করুন'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── স্ক্যান ভাগ ────────────────────────────────────────────────────────

  Widget _scanTab(AppColors c) {
    return Stack(
      children: [
        MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          overlayBuilder: (context, constraints) =>
              _ScanOverlay(color: c.primary, line: _scanLine),
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'ক্যামেরা চালু হয়নি: $error',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ),
        Positioned(
          top: 8,
          right: 12,
          child: Row(
            children: [
              _topBtn(
                Icons.photo_library_rounded,
                _pickFromGallery,
                'ছবি থেকে scan',
              ),
              const SizedBox(width: 8),
              _topBtn(
                _torch ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                _toggleTorch,
                'আলো',
              ),
            ],
          ),
        ),
        if (_lastValue == null)
          const Positioned(
            left: 0,
            right: 0,
            bottom: 18,
            child: Center(
              child: Text(
                'QR-এর দিকে ক্যামেরা ধরুন',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          ),
        if (_lastValue != null) _resultPanel(c, _lastValue!),
      ],
    );
  }

  Widget _topBtn(IconData icon, VoidCallback onTap, String tooltip) {
    return Tooltip(
      message: tooltip,
      child: IconButton(
        onPressed: onTap,
        style: IconButton.styleFrom(backgroundColor: Colors.black45),
        icon: Icon(icon, color: Colors.white),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.maybePop(context),
                      style: IconButton.styleFrom(
                        backgroundColor: c.cardColor.withValues(alpha: 0.6),
                      ),
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'QR Scanner',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Row(
                  children: [
                    for (final (i, label) in [
                      (0, '🔳 স্ক্যান'),
                      (1, '✏️ বানান'),
                      (2, '🕘 ইতিহাস'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: GestureDetector(
                          onTap: () => _setTab(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: _tab == i
                                  ? c.primary.withValues(alpha: 0.22)
                                  : c.cardColor.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _tab == i
                                    ? c.primary.withValues(alpha: 0.6)
                                    : c.textSecondary.withValues(alpha: 0.2),
                              ),
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: _tab == i
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: _tab == i ? c.primary : c.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: switch (_tab) {
                  0 => ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(12),
                    ),
                    child: _scanTab(c),
                  ),
                  1 => const _QrCreateTab(),
                  _ => const QrHistoryView(),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// হালকা কোণার frame + ওঠানামা করা scan লাইন।
class _ScanOverlay extends StatelessWidget {
  final Color color;
  final Animation<double> line;
  const _ScanOverlay({required this.color, required this.line});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.maxWidth * 0.68;
        final left = (constraints.maxWidth - size) / 2;
        final top = (constraints.maxHeight - size) / 2;
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: size,
              height: size,
              child: CustomPaint(painter: _CornerPainter(color)),
            ),
            AnimatedBuilder(
              animation: line,
              builder: (context, _) => Positioned(
                left: left + 14,
                right: constraints.maxWidth - left - size + 14,
                top: top + 12 + (size - 24) * line.value,
                child: Container(
                  height: 2.5,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(2),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.6),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CornerPainter extends CustomPainter {
  final Color color;
  _CornerPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    const len = 30.0;
    const r = 10.0;
    final rect = Offset.zero & size;
    for (final corner in [
      (rect.topLeft, 1.0, 1.0),
      (rect.topRight, -1.0, 1.0),
      (rect.bottomLeft, 1.0, -1.0),
      (rect.bottomRight, -1.0, -1.0),
    ]) {
      final o = corner.$1;
      final dx = corner.$2;
      final dy = corner.$3;
      final path = Path()
        ..moveTo(o.dx + dx * len, o.dy)
        ..lineTo(o.dx + dx * r, o.dy)
        ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy + dy * r)
        ..lineTo(o.dx, o.dy + dy * len);
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _CornerPainter old) => old.color != color;
}

/// নিজের QR বানানো: লেখা / লিংক / নম্বর / Wi-Fi — ছবি save ও share।
class _QrCreateTab extends StatefulWidget {
  const _QrCreateTab();

  @override
  State<_QrCreateTab> createState() => _QrCreateTabState();
}

class _QrCreateTabState extends State<_QrCreateTab> {
  String _kind = 'text';
  final _a = TextEditingController();
  final _b = TextEditingController();
  final _qrKey = GlobalKey();

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  String get _payload {
    final a = _a.text.trim();
    if (a.isEmpty) return '';
    return switch (_kind) {
      'link' => QrPayload.link(a),
      'phone' => QrPayload.phone(a),
      'wifi' => QrPayload.wifi(ssid: a, password: _b.text),
      _ => QrPayload.text(a),
    };
  }

  Future<File?> _capturePng() async {
    final boundary =
        _qrKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return null;
    final dir = await getApplicationDocumentsDirectory();
    final file = File(
      '${dir.path}/lifeos-qr-${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(bytes.buffer.asUint8List());
    return file;
  }

  Future<void> _save() async {
    final file = await _capturePng();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(file == null ? 'save হয়নি' : '✅ QR ছবি save হলো'),
        backgroundColor: file == null ? Colors.black87 : Colors.green,
      ),
    );
  }

  Future<void> _share() async {
    final file = await _capturePng();
    if (file == null) return;
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final payload = _payload;
    Widget field(
      TextEditingController ctrl,
      String hint, {
      bool obscure = false,
    }) {
      return TextField(
        controller: ctrl,
        obscureText: obscure,
        onChanged: (_) => setState(() {}),
        style: TextStyle(color: c.textPrimary, fontSize: 13.5),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: c.textSecondary, fontSize: 12.5),
          filled: true,
          fillColor: c.cardColor.withValues(alpha: 0.65),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      physics: const BouncingScrollPhysics(),
      children: [
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final (k, label) in [
              ('text', '📝 লেখা'),
              ('link', '🔗 লিংক'),
              ('phone', '📱 নম্বর'),
              ('wifi', '📶 Wi-Fi'),
            ])
              GestureDetector(
                onTap: () => setState(() => _kind = k),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: _kind == k
                        ? c.primary.withValues(alpha: 0.22)
                        : c.cardColor.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _kind == k
                          ? c.primary.withValues(alpha: 0.6)
                          : c.textSecondary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: _kind == k
                          ? FontWeight.w800
                          : FontWeight.w500,
                      color: _kind == k ? c.primary : c.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        field(_a, switch (_kind) {
          'link' => 'লিংক লিখুন (youtube.com/…)',
          'phone' => 'মোবাইল নম্বর (01…)',
          'wifi' => 'Wi-Fi-এর নাম (SSID)',
          _ => 'যা লিখবেন তাই QR হবে',
        }),
        if (_kind == 'wifi') ...[
          const SizedBox(height: 10),
          field(_b, 'Wi-Fi পাসওয়ার্ড (না থাকলে খালি)', obscure: true),
        ],
        const SizedBox(height: 16),
        Center(
          child: RepaintBoundary(
            key: _qrKey,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: payload.isEmpty
                  ? const SizedBox(
                      width: 200,
                      height: 200,
                      child: Center(
                        child: Text(
                          'লিখলেই QR আসবে',
                          style: TextStyle(color: Colors.black45, fontSize: 12),
                        ),
                      ),
                    )
                  : QrImageView(data: payload, size: 200),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                onPressed: payload.isEmpty ? null : _save,
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('ছবি save'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                onPressed: payload.isEmpty ? null : _share,
                icon: const Icon(Icons.share_rounded, size: 18),
                label: const Text('Share'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

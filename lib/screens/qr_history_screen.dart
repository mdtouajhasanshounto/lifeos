import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:lifeos/services/qr_types.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/entrance_item.dart';

const Map<QrType, String> qrEmoji = {
  QrType.url: '🌐',
  QrType.wifi: '📶',
  QrType.phone: '📞',
  QrType.email: '✉️',
  QrType.location: '📍',
  QrType.event: '📅',
  QrType.contact: '👤',
  QrType.payment: '💸',
  QrType.text: '📝',
};

String qrPreview(QrScan s) {
  final m = s.fields;
  return switch (s.type) {
    QrType.url => (m['Link'] ?? s.raw).replaceAll('\n', ' '),
    QrType.wifi => m['SSID'] ?? '',
    QrType.phone => m['Number'] ?? s.raw,
    QrType.payment => '${m['Service'] ?? ''} ${m['Number'] ?? ''}'.trim(),
    QrType.email => m['Email'] ?? s.raw,
    QrType.location => '${m['Latitude'] ?? ''}, ${m['Longitude'] ?? ''}',
    QrType.contact => m['Name'] ?? s.raw,
    QrType.event => m['Event'] ?? s.raw,
    QrType.text => (m['Text'] ?? s.raw).replaceAll('\n', ' '),
  };
}

Future<void> qrOpenExternal(String uri) async {
  try {
    if (uri.startsWith('https://') || uri.startsWith('http://')) {
      await AndroidIntent(
        action: 'android.intent.action.VIEW',
        data: uri,
      ).launch();
    } else if (uri.startsWith('tel:')) {
      await AndroidIntent(
        action: 'android.intent.action.DIAL',
        data: uri,
      ).launch();
    } else if (uri.startsWith('mailto:')) {
      await AndroidIntent(
        action: 'android.intent.action.SENDTO',
        data: uri,
      ).launch();
    } else if (uri.startsWith('geo:')) {
      await AndroidIntent(
        action: 'android.intent.action.VIEW',
        data: uri,
      ).launch();
    }
  } catch (_) {}
}

Future<void> qrOpenWifiSettings() async {
  try {
    await AndroidIntent(action: 'android.settings.WIFI_SETTINGS').launch();
  } catch (_) {}
}

/// QR ইতিহাস — Scanner পর্দার ভেতরে বসে, আলাদা route থেকেও খোলে।
/// খোঁজা, পিন (উপরে), swipe মুছা undo সহ।
class QrHistoryView extends StatefulWidget {
  const QrHistoryView({super.key});

  @override
  State<QrHistoryView> createState() => _QrHistoryViewState();
}

class _QrHistoryViewState extends State<QrHistoryView> {
  String _query = '';

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(color: Colors.white)),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: TextField(
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            style: TextStyle(color: c.textPrimary, fontSize: 13),
            decoration: InputDecoration(
              hintText: '🔍 ইতিহাসে খুঁজুন…',
              hintStyle: TextStyle(color: c.textSecondary, fontSize: 12.5),
              filled: true,
              fillColor: c.cardColor.withValues(alpha: 0.6),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: Hive.box('qr_history').listenable(),
            builder: (context, Box box, _) {
              final entries = <(dynamic, Map<String, dynamic>)>[];
              for (final key in box.keys) {
                final v = box.get(key);
                if (v is Map) entries.add((key, Map<String, dynamic>.from(v)));
              }
              entries.sort((a, b) {
                final pa = a.$2['pinned'] == true ? 0 : 1;
                final pb = b.$2['pinned'] == true ? 0 : 1;
                if (pa != pb) return pa.compareTo(pb);
                return (b.$2['time'] as String? ?? '').compareTo(
                  a.$2['time'] as String? ?? '',
                );
              });
              final shown = _query.isEmpty
                  ? entries
                  : entries
                        .where(
                          (e) => (e.$2['text'] as String? ?? '')
                              .toLowerCase()
                              .contains(_query),
                        )
                        .toList();
              if (shown.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.qr_code_2_rounded,
                        size: 52,
                        color: c.textSecondary.withValues(alpha: 0.3),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _query.isEmpty
                            ? 'কোনো স্ক্যান নেই'
                            : 'কিছু পাওয়া যায়নি',
                        style: TextStyle(fontSize: 14, color: c.textSecondary),
                      ),
                    ],
                  ),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                physics: const BouncingScrollPhysics(),
                itemCount: shown.length,
                itemBuilder: (context, i) => EntranceItem(
                  order: i,
                  child: _card(c, box, shown[i].$1, shown[i].$2),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _card(AppColors c, Box box, dynamic key, Map<String, dynamic> e) {
    final text = (e['text'] as String? ?? '').trim();
    if (text.isEmpty) return const SizedBox.shrink();
    final scan = QrScan.parse(text);
    final time = DateTime.tryParse(e['time'] as String? ?? '');
    final pinned = e['pinned'] == true;
    return Dismissible(
      key: ValueKey('qr-$key'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.only(right: 16),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: c.expense.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(Icons.delete_rounded, color: c.expense),
      ),
      onDismissed: (_) {
        box.delete(key);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text('মুছে ফেলা হলো'),
              action: SnackBarAction(
                label: 'ফেরত আনো',
                onPressed: () => box.put(key, e),
              ),
            ),
          );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: c.notebook ? c.cardColor : c.cardColor.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: pinned
                ? c.primary.withValues(alpha: 0.55)
                : c.textSecondary.withValues(alpha: 0.15),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: c.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: Text(
                qrEmoji[scan.type] ?? '📝',
                style: const TextStyle(fontSize: 20),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    scan.typeLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: c.primary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    qrPreview(scan),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                  ),
                  if (time != null)
                    Text(
                      DateFormat('d MMM, h:mm a').format(time),
                      style: TextStyle(
                        fontSize: 10,
                        color: c.textSecondary.withValues(alpha: 0.65),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: pinned ? 'পিন খুলুন' : 'পিন করুন',
              onPressed: () => box.put(key, {...e, 'pinned': !pinned}),
              icon: Icon(
                pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                size: 17,
                color: pinned ? c.primary : c.textSecondary,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'কপি',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                _toast('কপি হয়েছে');
              },
              icon: Icon(Icons.copy_rounded, size: 17, color: c.textSecondary),
            ),
            if (scan.type == QrType.url ||
                scan.type == QrType.phone ||
                scan.type == QrType.payment)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: scan.type == QrType.url ? 'খুলুন' : 'কল করুন',
                onPressed: () => qrOpenExternal(
                  scan.type == QrType.url
                      ? (scan.fields['Link'] ?? text)
                      : 'tel:${scan.fields['Number'] ?? ''}',
                ),
                icon: Icon(
                  scan.type == QrType.url
                      ? Icons.open_in_new_rounded
                      : Icons.call_rounded,
                  size: 17,
                  color: c.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// পুরনো route — Scanner পর্দার ইতিহাস ভাগটাই দেখায়।
class QrHistoryScreen extends StatelessWidget {
  const QrHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.maybePop(context),
                    style: IconButton.styleFrom(
                      backgroundColor: c.cardColor.withValues(alpha: 0.6),
                    ),
                    icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'QR ইতিহাস',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            const Expanded(child: QrHistoryView()),
          ],
        ),
      ),
    );
  }
}

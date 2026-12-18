import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/db/app_database.dart';
import '../../core/theme/editorial_tokens.dart';
import '../settings/settings_ui.dart';

/// 1. WhatsApp `.txt` Chat Export Parser & Local SQLite Importer.
/// 2. Zero-Cloud Local Wi-Fi TCP + QR Code Device-to-Device SQLite Migration.
class MigrationAndImportScreen extends ConsumerStatefulWidget {
  const MigrationAndImportScreen({super.key});

  @override
  ConsumerState<MigrationAndImportScreen> createState() =>
      _MigrationAndImportScreenState();
}

class _MigrationAndImportScreenState
    extends ConsumerState<MigrationAndImportScreen> {
  String _status = '';
  ServerSocket? _tcpServer;
  String? _qrPayload;

  @override
  void dispose() {
    _tcpServer?.close();
    super.dispose();
  }

  // ─────────────────────────── WHATSAPP .TXT IMPORTER ───────────────────────────

  Future<void> _importWhatsAppTxt(LocalAccount me) async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt'],
      allowMultiple: false,
    );
    if (picked.isEmpty || picked.single.path == null) return;

    setState(
      () => _status = tr(
        context,
        ar: 'جارٍ قراءة ملف واتساب...',
        en: 'Parsing WhatsApp export...',
      ),
    );
    final file = File(picked.single.path!);
    final lines = await file.readAsLines();
    final chatTitle = p
        .basenameWithoutExtension(file.path)
        .replaceFirst('WhatsApp Chat with ', '');
    final convId =
        'wa_${chatTitle.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}';

    // Matches standard WhatsApp formats:
    // [12/05/2025, 14:30:10] Sender: Message OR 12/05/2025, 2:30 PM - Sender: Message
    final lineRegex = RegExp(
      r'^\[?(\d{1,2}[\/\.\-]\d{1,2}[\/\.\-]\d{2,4}),?\s+(\d{1,2}:\d{2}(?::\d{2})?(?:\s?[APMapm]{2})?)\]?\s*(?:\-\s)?([^:]+):\s(.*)$',
    );

    final db = ref.read(appDatabaseProvider);
    final batch = <MessagesCompanion>[];
    final uuid = const Uuid();
    var count = 0;

    for (final line in lines) {
      final match = lineRegex.firstMatch(line);
      if (match != null) {
        final sender = match.group(3)!.trim();
        final body = match.group(4)!.trim();
        final isMe =
            sender.toLowerCase() == me.displayName.toLowerCase() ||
            sender.toLowerCase() == 'you';

        batch.add(
          MessagesCompanion(
            id: Value(uuid.v4()),
            ownerUid: Value(me.uid),
            conversationId: Value(convId),
            senderUid: Value(isMe ? me.uid : convId),
            senderName: Value(sender),
            type: const Value('text'),
            body: Value(body),
            deliveryStatus: const Value('delivered'),
            createdAt: Value(
              DateTime.now().subtract(Duration(seconds: lines.length - count)),
            ),
          ),
        );
        count++;
      }
    }

    if (batch.isNotEmpty) {
      await db.messagesDao.insertBatch(batch);
      await db.chatsDao.upsertConversation(
        ConversationsCompanion(
          id: Value(convId),
          ownerUid: Value(me.uid),
          kind: const Value('direct'),
          title: Value('$chatTitle (WhatsApp)'),
          avatar: const Value('📥'),
          lastMessagePreview: Value(batch.last.body.value),
          lastMessageAt: Value(DateTime.now()),
        ),
      );
    }

    setState(
      () => _status = tr(
        context,
        ar: 'تم استيراد $count رسالة من "$chatTitle" إلى القاعدة المحلية.',
        en: 'Imported $count messages from "$chatTitle" into local SQLite.',
      ),
    );
  }

  // ─────────────────────────── LOCAL WI-FI / QR DEVICE MIGRATION ───────────────────────────

  Future<void> _startSenderServer() async {
    await _tcpServer?.close();
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final lanIp = interfaces
        .expand((i) => i.addresses)
        .where((a) => !a.isLoopback)
        .map((a) => a.address)
        .firstOrNull;

    if (lanIp == null) {
      setState(
        () => _status = tr(
          context,
          ar: 'اتصل بشبكة Wi-Fi محلية أولًا.',
          en: 'Connect to a local Wi-Fi network first.',
        ),
      );
      return;
    }

    final docs = await getApplicationDocumentsDirectory();
    final dbFile = File(p.join(docs.path, 'chat_pro_v41.sqlite'));
    if (!await dbFile.exists()) {
      setState(
        () => _status = tr(
          context,
          ar: 'قاعدة البيانات المحلية غير موجودة.',
          en: 'Local database not found.',
        ),
      );
      return;
    }

    final server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    _tcpServer = server;

    server.listen((Socket client) async {
      final bytes = await dbFile.readAsBytes();
      client.add(bytes);
      await client.flush();
      await client.close();
      if (mounted) {
        setState(
          () => _status = tr(
            context,
            ar: 'تم نقل القاعدة (${(bytes.length / 1024).toStringAsFixed(1)} KB) إلى الجهاز الجديد.',
            en: 'Database (${(bytes.length / 1024).toStringAsFixed(1)} KB) transferred to the new device.',
          ),
        );
      }
    });

    setState(() {
      _qrPayload = jsonEncode({'ip': lanIp, 'port': server.port});
      _status = tr(
        context,
        ar: 'في الانتظار على $lanIp:${server.port}. امسح هذا الرمز على جهازك الجديد.',
        en: 'Listening on $lanIp:${server.port}. Scan this code on your new device.',
      );
    });
  }

  Future<void> _scanAndReceiveFromOldDevice() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (ctx) => Scaffold(
          backgroundColor: EditorialTokens.of(ctx).paper,
          appBar: AppBar(
            backgroundColor: EditorialTokens.of(ctx).paper,
            elevation: 0,
            scrolledUnderElevation: 0,
            title: Text(
              tr(
                ctx,
                ar: 'امسح رمز الجهاز القديم',
                en: 'Scan the old device code',
              ),
              style: TextStyle(
                fontSize: EditorialTokens.nameSize,
                fontWeight: FontWeight.w500,
                letterSpacing: EditorialTokens.nameTracking,
                color: EditorialTokens.of(ctx).ink,
              ),
            ),
          ),
          body: MobileScanner(
            onDetect: (capture) {
              final raw = capture.barcodes.firstOrNull?.rawValue;
              if (raw != null) Navigator.of(ctx).pop(raw);
            },
          ),
        ),
      ),
    );
    if (scanned == null) return;

    try {
      final info = jsonDecode(scanned) as Map<String, dynamic>;
      final ip = info['ip'] as String;
      final port = info['port'] as int;

      setState(
        () => _status = tr(
          context,
          ar: 'جارٍ الاتصال بـ $ip:$port...',
          en: 'Connecting to $ip:$port...',
        ),
      );
      final socket = await Socket.connect(
        ip,
        port,
        timeout: const Duration(seconds: 10),
      );
      final chunks = <int>[];
      await for (final data in socket) {
        chunks.addAll(data);
      }
      await socket.close();

      final docs = await getApplicationDocumentsDirectory();
      final backupFile = File(
        p.join(docs.path, 'migrated_chat_pro_v41.sqlite'),
      );
      await backupFile.writeAsBytes(chunks, flush: true);

      setState(
        () => _status = tr(
          context,
          ar: 'تم استلام نسخة (${(chunks.length / 1024).toStringAsFixed(1)} KB). أعد تشغيل التطبيق لتفعيلها.',
          en: 'Received ${(chunks.length / 1024).toStringAsFixed(1)} KB backup. Restart the app to mount it.',
        ),
      );
    } catch (e) {
      setState(
        () => _status = friendlyErrorMessage(
          e,
          isArabic: Localizations.localeOf(context).languageCode == 'ar',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final t = EditorialTokens.of(context);

    return FutureBuilder<LocalAccount?>(
      future: db.accountsDao.getActiveAccount(),
      builder: (context, snap) {
        final me = snap.data;
        return SettingsPage(
          title: tr(
            context,
            ar: 'الاستيراد والنقل',
            en: 'Import and migration',
          ),
          eyebrow: tr(context, ar: 'التخزين والبيانات', en: 'STORAGE AND DATA'),
          children: me == null
              ? const []
              : [
                  SettingsLabel(
                    tr(context, ar: 'استيراد واتساب', en: 'WhatsApp importer'),
                  ),
                  SettingsRow(
                    title: tr(
                      context,
                      ar: 'اختر ملف واتساب ‎.txt‎',
                      en: 'Select a WhatsApp .txt file',
                    ),
                    subtitle: tr(
                      context,
                      ar: 'استورد سجل واتساب المُصدَّر مباشرة إلى قاعدة بياناتك المحلية.',
                      en: 'Import an exported WhatsApp history straight into your local database.',
                    ),
                    onTap: () => _importWhatsAppTxt(me),
                  ),
                  SettingsLabel(
                    tr(
                      context,
                      ar: 'النقل عبر Wi-Fi أو QR',
                      en: 'Wi-Fi or QR migration',
                    ),
                  ),
                  SettingsRow(
                    title: tr(
                      context,
                      ar: 'أرسل من هذا الجهاز',
                      en: 'Send from this device',
                    ),
                    subtitle: tr(
                      context,
                      ar: 'انقل كل سجل المحادثات المحلي عبر Wi-Fi بدون تخزين سحابي.',
                      en: 'Transfer your whole local chat history over Wi-Fi, with no cloud storage.',
                    ),
                    onTap: _startSenderServer,
                  ),
                  SettingsRow(
                    title: tr(
                      context,
                      ar: 'استقبل على الجهاز الجديد',
                      en: 'Receive on the new device',
                    ),
                    onTap: _scanAndReceiveFromOldDevice,
                  ),
                  if (_qrPayload != null)
                    Padding(
                      padding: const EdgeInsets.all(
                        EditorialTokens.rowPaddingH,
                      ),
                      child: Center(
                        // A QR code needs a light ground to scan, so it stays
                        // white in both brightnesses.
                        child: Container(
                          color: const Color(0xFFFFFFFF),
                          padding: const EdgeInsets.all(12),
                          child: QrImageView(data: _qrPayload!, size: 190),
                        ),
                      ),
                    ),
                  if (_status.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        EditorialTokens.rowPaddingH,
                        16,
                        EditorialTokens.rowPaddingH,
                        0,
                      ),
                      child: Text(
                        _status,
                        style: TextStyle(
                          fontSize: EditorialTokens.previewSize,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                          color: t.ink,
                        ),
                      ),
                    ),
                ],
        );
      },
    );
  }
}

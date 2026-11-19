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

import '../../core/db/app_database.dart';
import '../../core/theme/app_theme.dart';

/// 1. WhatsApp `.txt` Chat Export Parser & Local SQLite Importer.
/// 2. Zero-Cloud Local Wi-Fi TCP + QR Code Device-to-Device SQLite Migration.
class MigrationAndImportScreen extends ConsumerStatefulWidget {
  const MigrationAndImportScreen({super.key});

  @override
  ConsumerState<MigrationAndImportScreen> createState() => _MigrationAndImportScreenState();
}

class _MigrationAndImportScreenState extends ConsumerState<MigrationAndImportScreen> {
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

    setState(() => _status = 'Parsing WhatsApp export...');
    final file = File(picked.single.path!);
    final lines = await file.readAsLines();
    final chatTitle = p.basenameWithoutExtension(file.path).replaceFirst('WhatsApp Chat with ', '');
    final convId = 'wa_${chatTitle.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}';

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
        final isMe = sender.toLowerCase() == me.displayName.toLowerCase() || sender.toLowerCase() == 'you';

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
            createdAt: Value(DateTime.now().subtract(Duration(seconds: lines.length - count))),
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

    setState(() => _status = 'Imported $count messages from "$chatTitle" into local SQLite.');
  }

  // ─────────────────────────── LOCAL WI-FI / QR DEVICE MIGRATION ───────────────────────────

  Future<void> _startSenderServer() async {
    await _tcpServer?.close();
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
    final lanIp = interfaces
        .expand((i) => i.addresses)
        .where((a) => !a.isLoopback)
        .map((a) => a.address)
        .firstOrNull;

    if (lanIp == null) {
      setState(() => _status = 'Connect to a local Wi-Fi network first.');
      return;
    }

    final docs = await getApplicationDocumentsDirectory();
    final dbFile = File(p.join(docs.path, 'chat_pro_v41.sqlite'));
    if (!await dbFile.exists()) {
      setState(() => _status = 'Local database not found.');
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
        setState(() => _status = 'Database (${(bytes.length / 1024).toStringAsFixed(1)} KB) transferred to new device!');
      }
    });

    setState(() {
      _qrPayload = jsonEncode({'ip': lanIp, 'port': server.port});
      _status = 'Listening on $lanIp:${server.port}. Scan this QR on your new device.';
    });
  }

  Future<void> _scanAndReceiveFromOldDevice() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: const Text('Scan Old Device QR')),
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

      setState(() => _status = 'Connecting to $ip:$port...');
      final socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 10));
      final chunks = <int>[];
      await for (final data in socket) {
        chunks.addAll(data);
      }
      await socket.close();

      final docs = await getApplicationDocumentsDirectory();
      final backupFile = File(p.join(docs.path, 'migrated_chat_pro_v41.sqlite'));
      await backupFile.writeAsBytes(chunks, flush: true);

      setState(() => _status = 'Received ${(chunks.length / 1024).toStringAsFixed(1)} KB backup! Restart app to mount.');
    } catch (e) {
      setState(() => _status = 'Migration failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Import & Device Migration')),
      body: FutureBuilder<LocalAccount?>(
        future: db.accountsDao.getActiveAccount(),
        builder: (context, snap) {
          final me = snap.data;
          if (me == null) return const Center(child: CircularProgressIndicator());

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              FlatSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('WhatsApp .txt Chat Importer', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    const Text('Import exported WhatsApp .txt history directly into your encrypted local SQLite database.'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => _importWhatsAppTxt(me),
                      icon: const Icon(Icons.upload_file_rounded),
                      label: const Text('Select WhatsApp .txt File'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FlatSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Local Wi-Fi / QR Device Migration', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    const Text('Transfer your entire local chat history peer-to-peer over Wi-Fi without cloud storage.'),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          onPressed: _startSenderServer,
                          icon: const Icon(Icons.qr_code_rounded),
                          label: const Text('Send From This Device'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _scanAndReceiveFromOldDevice,
                          icon: const Icon(Icons.qr_code_scanner_rounded),
                          label: const Text('Receive on New Device'),
                        ),
                      ],
                    ),
                    if (_qrPayload != null) ...[
                      const SizedBox(height: 16),
                      Center(
                        child: Container(
                          color: Colors.white,
                          padding: const EdgeInsets.all(12),
                          child: QrImageView(data: _qrPayload!, size: 190),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_status.isNotEmpty) ...[
                const SizedBox(height: 16),
                FlatSurfaceCard(
                  color: theme.colorScheme.secondaryContainer,
                  child: Text(_status, style: TextStyle(color: theme.colorScheme.onSecondaryContainer)),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

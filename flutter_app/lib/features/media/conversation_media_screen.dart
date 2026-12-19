import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/db/app_database.dart';
import '../../core/network/relay_repository.dart' show e2eeServiceProvider;
import '../../core/supabase/supabase_service.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/theme/editorial_tokens.dart';
import '../../core/widgets/editorial_states.dart';
import '../chats/attachment_upload.dart';

/// Everything one conversation has ever carried, in one place.
///
/// Photos open in place, files open through the same reader the thread uses,
/// and links open in the browser. A filter narrows the page to one kind; the
/// unfiltered page groups all three. Read-only: it lists what the messages table
/// already holds and never writes to it.
class ConversationMediaScreen extends ConsumerStatefulWidget {
  const ConversationMediaScreen({
    super.key,
    required this.conversationId,
    required this.title,
  }) : previewMessages = null;

  /// A fixed page for renders: the same widgets over a given list, with no
  /// streams behind them.
  const ConversationMediaScreen.preview({
    super.key,
    required List<Message> messages,
    this.title = '',
  })  : conversationId = '',
        previewMessages = messages;

  final String conversationId;
  final String title;
  final List<Message>? previewMessages;

  @override
  ConsumerState<ConversationMediaScreen> createState() =>
      _ConversationMediaScreenState();
}

enum MediaFilter { all, photos, files, links }

/// One link found in a message body, with the message it came from.
class _SharedLink {
  const _SharedLink({required this.url, required this.message});

  final String url;
  final Message message;

  String get host {
    final uri = Uri.tryParse(url);
    return uri?.host.replaceFirst('www.', '') ?? url;
  }
}

/// The account and its messages, read together so a rebuild of the screen can
/// never restart the streams underneath it.
class _MediaSnapshot {
  const _MediaSnapshot({required this.me, required this.messages});

  final LocalAccount me;
  final List<Message> messages;
}

class _ConversationMediaScreenState
    extends ConsumerState<ConversationMediaScreen> {
  MediaFilter _filter = MediaFilter.all;
  late Stream<_MediaSnapshot?> _stream = _watch();

  /// One stream for the whole page: the active account, then its messages in
  /// this conversation. Held in a field, not rebuilt in `build`, so changing the
  /// filter repaints the list instead of dropping back to loading.
  Stream<_MediaSnapshot?> _watch() async* {
    final db = ref.read(appDatabaseProvider);
    await for (final accounts in db.accountsDao.watchAllAccounts()) {
      final me =
          accounts.where((a) => a.isActive).firstOrNull ?? accounts.firstOrNull;
      if (me == null) {
        yield null;
        continue;
      }
      yield* db.messagesDao
          .watchMessages(me.uid, widget.conversationId)
          .map((messages) => _MediaSnapshot(me: me, messages: messages));
    }
  }

  bool get _isArabic =>
      mounted && Localizations.localeOf(context).languageCode == 'ar';

  String _t(String ar, String en) => _isArabic ? ar : en;

  @override
  Widget build(BuildContext context) {
    final tokens = EditorialTokens.of(context);
    // Watch the database so a swapped instance rebuilds the stream above.
    ref.watch(appDatabaseProvider);

    return Scaffold(
      backgroundColor: DarkTrust.canvas,
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_t('الوسائط والملفات', 'Media and files')),
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: tokens.inkFaint),
            ),
          ],
        ),
      ),
      body: widget.previewMessages != null
          ? _page(widget.previewMessages!, loading: false)
          : StreamBuilder<_MediaSnapshot?>(
        stream: _stream,
        builder: (context, snap) {
          final data = snap.data;
          final waiting = snap.connectionState == ConnectionState.waiting;
          if (data == null) {
            return EditorialStateView(
              phase: waiting ? EditorialPhase.loading : EditorialPhase.empty,
              headline: _t('مفيش حساب مفتوح', 'No account open'),
              body: _t(
                'سجّل الدخول تاني عشان تشوف وسائط المحادثة.',
                'Sign in again to see this conversation’s media.',
              ),
              populated: const SizedBox.shrink(),
            );
          }
          return _page(data.messages, loading: waiting);
        },
      ),
    );
  }

  Widget _page(List<Message> messages, {required bool loading}) {
    final tokens = EditorialTokens.of(context);
    final groups = _group(messages);
    return Column(
      children: [
        _filterRow(groups),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            color: tokens.accent,
            backgroundColor: DarkTrust.surface,
            child: _body(groups, loading && messages.isEmpty, messages.isEmpty),
          ),
        ),
      ],
    );
  }

  Future<void> _refresh() async {
    setState(() => _stream = _watch());
    await Future<void>.delayed(const Duration(milliseconds: 350));
  }

  ({List<Message> photos, List<Message> files, List<_SharedLink> links}) _group(
    List<Message> messages,
  ) {
    final photos = <Message>[];
    final files = <Message>[];
    final links = <_SharedLink>[];
    final seen = <String>{};
    // Newest first: the page opens on what was shared last.
    for (final message in messages.reversed) {
      if (message.maxViews > 0) continue;
      switch (message.type) {
        case 'image':
        case 'video':
        case 'video_note':
          photos.add(message);
        case 'file':
          files.add(message);
        default:
          for (final match in RegExp(r'https?://[^\s]+').allMatches(message.body)) {
            final url = match.group(0)!;
            if (seen.add(url)) links.add(_SharedLink(url: url, message: message));
          }
      }
    }
    return (photos: photos, files: files, links: links);
  }

  Widget _body(
    ({List<Message> photos, List<Message> files, List<_SharedLink> links}) groups,
    bool loading,
    bool empty,
  ) {
    final total = groups.photos.length + groups.files.length + groups.links.length;
    final phase = resolveEditorialPhase(
      loading: loading,
      empty: total == 0,
      error: null,
    );
    if (phase != EditorialPhase.populated) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: MediaQuery.of(context).size.height * 0.18),
          EditorialStateView(
            phase: phase,
            headline: _t('لسه مفيش حاجة هنا', 'Nothing here yet'),
            body: _t(
              'أي صورة أو ملف أو لينك يتبادل في المحادثة دي هيظهر هنا.',
              'Any photo, file or link shared in this conversation shows up here.',
            ),
            populated: const SizedBox.shrink(),
          ),
        ],
      );
    }

    final visiblePhotos = _filter == MediaFilter.all || _filter == MediaFilter.photos;
    final visibleFiles = _filter == MediaFilter.all || _filter == MediaFilter.files;
    final visibleLinks = _filter == MediaFilter.all || _filter == MediaFilter.links;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        if (visiblePhotos && groups.photos.isNotEmpty) ...[
          _sectionLabel(_t('الصور والفيديو', 'Photos and video'), groups.photos.length),
          _photoGrid(groups.photos),
        ],
        if (visibleFiles && groups.files.isNotEmpty) ...[
          _sectionLabel(_t('الملفات', 'Files'), groups.files.length),
          for (final file in groups.files) _fileRow(file),
        ],
        if (visibleLinks && groups.links.isNotEmpty) ...[
          _sectionLabel(_t('الروابط', 'Links'), groups.links.length),
          for (final link in groups.links) _linkRow(link),
        ],
        if (_filter != MediaFilter.all && _countOf(groups) == 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 60, 24, 0),
            child: Text(
              switch (_filter) {
                MediaFilter.photos => _t(
                  'مفيش صور في المحادثة دي.',
                  'No photos in this conversation.',
                ),
                MediaFilter.files => _t(
                  'مفيش ملفات في المحادثة دي.',
                  'No files in this conversation.',
                ),
                _ => _t(
                  'مفيش روابط في المحادثة دي.',
                  'No links in this conversation.',
                ),
              },
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: EditorialTokens.of(context).inkFaint,
              ),
            ),
          ),
      ],
    );
  }

  int _countOf(
    ({List<Message> photos, List<Message> files, List<_SharedLink> links}) groups,
  ) => switch (_filter) {
    MediaFilter.photos => groups.photos.length,
    MediaFilter.files => groups.files.length,
    MediaFilter.links => groups.links.length,
    MediaFilter.all =>
      groups.photos.length + groups.files.length + groups.links.length,
  };

  Widget _filterRow(
    ({List<Message> photos, List<Message> files, List<_SharedLink> links}) groups,
  ) {
    final tokens = EditorialTokens.of(context);
    final entries = <(MediaFilter, String, int)>[
      (MediaFilter.all, _t('الكل', 'All'), _countFor(MediaFilter.all, groups)),
      (MediaFilter.photos, _t('صور', 'Photos'), groups.photos.length),
      (MediaFilter.files, _t('ملفات', 'Files'), groups.files.length),
      (MediaFilter.links, _t('روابط', 'Links'), groups.links.length),
    ];
    return SizedBox(
      height: 54,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          for (final (filter, label, count) in entries)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: InkWell(
                onTap: () => setState(() => _filter = filter),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: filter == _filter
                        ? tokens.accent.withValues(alpha: 0.16)
                        : DarkTrust.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: filter == _filter
                          ? tokens.accent
                          : DarkTrust.hairline,
                    ),
                  ),
                  child: Text(
                    '$label · $count',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: filter == _filter ? tokens.accent : tokens.ink,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  int _countFor(
    MediaFilter filter,
    ({List<Message> photos, List<Message> files, List<_SharedLink> links}) groups,
  ) => switch (filter) {
    MediaFilter.photos => groups.photos.length,
    MediaFilter.files => groups.files.length,
    MediaFilter.links => groups.links.length,
    MediaFilter.all =>
      groups.photos.length + groups.files.length + groups.links.length,
  };

  Widget _sectionLabel(String text, int count) {
    final tokens = EditorialTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                letterSpacing: 1.8,
                fontWeight: FontWeight.w500,
                color: tokens.inkFaint,
              ),
            ),
          ),
          Text(
            '$count',
            style: TextStyle(fontSize: 11.5, color: tokens.inkAt(0.38)),
          ),
        ],
      ),
    );
  }

  Widget _photoGrid(List<Message> photos) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
      ),
      itemCount: photos.length,
      itemBuilder: (_, index) => _PhotoTile(
        message: photos[index],
        arabic: _isArabic,
        onOpenPhoto: _openPhoto,
        onOpenVideo: _openVideo,
      ),
    );
  }

  Widget _fileRow(Message message) {
    final tokens = EditorialTokens.of(context);
    final available = cachedAttachmentPath(message.metadataJson) != null;
    return _row(
      icon: Icons.insert_drive_file_outlined,
      title: message.fileName ?? _t('مستند', 'Document'),
      subtitle: [
        if (message.fileSizeBytes != null) _sizeLabel(message.fileSizeBytes!),
        _dateLabel(message.createdAt),
      ].where((part) => part.isNotEmpty).join(' · '),
      muted: !available,
      onTap: available ? () => _openDocument(message) : null,
      tokens: tokens,
    );
  }

  Widget _linkRow(_SharedLink link) {
    final tokens = EditorialTokens.of(context);
    return _row(
      icon: Icons.public_rounded,
      title: link.url,
      subtitle: [link.host, _dateLabel(link.message.createdAt)]
          .where((part) => part.isNotEmpty)
          .join(' · '),
      onTap: () => launchUrl(
        Uri.parse(link.url),
        mode: LaunchMode.externalApplication,
      ),
      tokens: tokens,
    );
  }

  Widget _row({
    required IconData icon,
    required String title,
    required String subtitle,
    required EditorialTokens tokens,
    required VoidCallback? onTap,
    bool muted = false,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: DarkTrust.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: DarkTrust.hairline),
              ),
              child: Icon(
                icon,
                size: 20,
                color: muted ? tokens.inkFaint : tokens.ink,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      color: muted ? tokens.inkFaint : tokens.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: tokens.inkFaint),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_left_rounded,
              size: 18,
              color: tokens.inkAt(0.30),
            ),
          ],
        ),
      ),
    );
  }

  String _dateLabel(DateTime at) => DateFormat('d/M/yyyy').format(at);

  Future<void> _openDocument(Message message) async {
    final reader = ChatAttachmentReader(
      ref.read(supabaseServiceProvider),
      message.ownerUid,
      ref.read(e2eeServiceProvider),
    );
    final opened = await reader.openDocument(
      cachedAttachmentPath(message.metadataJson),
      maxViews: message.maxViews,
      key: attachmentFileKey(message.metadataJson),
      open: (uri) async =>
          mounted &&
          (uri.isScheme('file')
              ? await SharePlus.instance
                    .share(ShareParams(files: [XFile(uri.toFilePath())]))
                    .then((_) => true)
              : await launchUrl(uri, mode: LaunchMode.externalApplication)),
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(attachmentUnavailable(_isArabic))),
      );
    }
  }

  /// A photo opens where it is: full screen, zoomable, one tap to close.
  void _openPhoto(Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                maxScale: 4,
                child: Center(
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Center(
                      child: Text(
                        attachmentUnavailable(_isArabic),
                        style: const TextStyle(color: DarkTrust.text),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: AlignmentDirectional.topEnd,
                child: IconButton(
                  icon: const Icon(Icons.close_rounded, color: DarkTrust.text),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openVideo(Message message) async {
    final url = _mediaUrl(message);
    if (url == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _t('الفيديو مش متاح هنا.', 'This video cannot be opened here.'),
          ),
        ),
      );
      return;
    }
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}

/// One square of the photo grid: the photo when it can be read, a placeholder
/// with the reason when it cannot.
class _PhotoTile extends ConsumerWidget {
  const _PhotoTile({
    required this.message,
    required this.arabic,
    required this.onOpenPhoto,
    required this.onOpenVideo,
  });

  final Message message;
  final bool arabic;
  final void Function(Uint8List bytes) onOpenPhoto;
  final void Function(Message message) onOpenVideo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = message.localFilePath;
    final localFile = local != null && File(local).existsSync() ? File(local) : null;
    final isVideo = message.type != 'image';
    final path = cachedAttachmentPath(message.metadataJson);
    final key = attachmentFileKey(message.metadataJson);

    Widget tile;
    if (isVideo) {
      tile = _placeholder(
        icon: Icons.play_circle_outline_rounded,
        label: arabic ? 'فيديو' : 'Video',
      );
    } else if (localFile != null) {
      tile = Image.file(
        localFile,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _unavailable(),
      );
    } else if (path == null) {
      tile = _unavailable();
    } else {
      final bytes = ref.watch(_photoBytes((message.ownerUid, path, key)));
      tile = bytes.when(
        loading: () => const ColoredBox(color: DarkTrust.surface),
        error: (_, _) => _unavailable(),
        data: (data) => data == null
            ? _unavailable()
            : Image.memory(data, fit: BoxFit.cover, cacheWidth: 320),
      );
    }

    return GestureDetector(
      onTap: () {
        if (isVideo) {
          onOpenVideo(message);
          return;
        }
        if (localFile != null) {
          onOpenPhoto(localFile.readAsBytesSync());
          return;
        }
        if (path == null) return;
        final bytes = ref.read(_photoBytes((message.ownerUid, path, key)));
        final data = bytes.valueOrNull;
        if (data != null) onOpenPhoto(data);
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: tile,
      ),
    );
  }

  Widget _unavailable() => _placeholder(
    icon: Icons.broken_image_outlined,
    label: attachmentUnavailable(arabic),
  );

  Widget _placeholder({required IconData icon, required String label}) {
    return ColoredBox(
      color: DarkTrust.surface,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22, color: DarkTrust.textTertiary),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 9.5, color: DarkTrust.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Signed photo bytes for one message, kept only while a tile is on screen.
final _photoBytes = FutureProvider.autoDispose
    .family<Uint8List?, (String, String, Uint8List?)>((ref, key) {
      return ChatAttachmentReader(
        ref.watch(supabaseServiceProvider),
        key.$1,
        ref.watch(e2eeServiceProvider),
      ).photo(key.$2, key: key.$3);
    });

String? _mediaUrl(Message message) {
  try {
    final meta = jsonDecode(message.metadataJson) as Map<String, dynamic>;
    final url = meta['mediaUrl'] as String?;
    if (url != null && url.isNotEmpty) return url;
  } catch (_) {
    // No usable metadata: the tile falls back to its placeholder.
  }
  return null;
}

String _sizeLabel(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

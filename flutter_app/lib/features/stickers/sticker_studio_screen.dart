import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/dark_trust.dart';
import '../../core/config/giphy_key.dart';
import '../../core/widgets/editorial_states.dart';

/// Custom Sticker Maker (crop, resize to 512x512 PNG, save locally) + Free BYO GIPHY GIF Picker.
class StickerStudioScreen extends ConsumerStatefulWidget {
  const StickerStudioScreen({super.key, this.pickerMode = false});

  final bool pickerMode;

  @override
  ConsumerState<StickerStudioScreen> createState() => _StickerStudioScreenState();
}

class _StickerStudioScreenState extends ConsumerState<StickerStudioScreen> {
  final _gifSearchCtrl = TextEditingController();
  List<String> _gifUrls = [];
  bool _loadingGifs = false;

  @override
  void dispose() {
    _gifSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _createStickerFromGallery(String ownerUid) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    final cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
      aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      uiSettings: [
        AndroidUiSettings(toolbarTitle: 'Crop Sticker', lockAspectRatio: true),
        IOSUiSettings(title: 'Crop Sticker', aspectRatioLockEnabled: true),
      ],
    );
    if (cropped == null) return;

    final bytes = await File(cropped.path).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return;

    final resized = img.copyResize(decoded, width: 512, height: 512);
    final pngBytes = img.encodePng(resized);

    final docs = await getApplicationDocumentsDirectory();
    final stickerDir = Directory(p.join(docs.path, 'custom_stickers'));
    if (!await stickerDir.exists()) await stickerDir.create(recursive: true);

    final id = const Uuid().v4();
    final outFile = File(p.join(stickerDir.path, '$id.png'));
    await outFile.writeAsBytes(pngBytes);

    await ref.read(appDatabaseProvider).socialDao.addSticker(
          CustomStickersCompanion(
            id: Value(id),
            ownerUid: Value(ownerUid),
            filePath: Value(outFile.path),
          ),
        );
  }

  /// Picker mode only: downloads the chosen GIF to a temp file and returns its
  /// path to the chat. Outside picker mode a GIF has nowhere to go.
  Future<void> _pickGif(String url) async {
    if (!widget.pickerMode) return;
    try {
      final resp = await http.get(Uri.parse(url));
      if (resp.statusCode != 200) return;
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'gif_${DateTime.now().millisecondsSinceEpoch}.gif'));
      await file.writeAsBytes(resp.bodyBytes);
      if (mounted) Navigator.of(context).pop(file.path);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load that GIF. Try another.')),
        );
      }
    }
  }

  Future<void> _searchGiphy(String query) async {
    final db = ref.read(appDatabaseProvider);
    final apiKey = resolveGiphyKey(await db.settingsDao.getString(kGiphyKeySetting));

    setState(() => _loadingGifs = true);
    try {
      final uri = Uri.parse(
        'https://api.giphy.com/v1/gifs/search?api_key=${apiKey.trim()}&q=${Uri.encodeComponent(query)}&limit=18&rating=pg-13',
      );
      var resp = await http.get(uri);
      if (resp.statusCode == 429) {
        // Free tier: one quiet retry, then say it plainly and keep the GIFs
        // that are already on screen.
        await Future<void>.delayed(const Duration(milliseconds: 900));
        resp = await http.get(uri);
        if (resp.statusCode == 429) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('GIPHY is busy right now. Try again in a minute.')),
            );
          }
          return;
        }
      }
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final list = (data['data'] as List<dynamic>? ?? []);
        setState(() {
          _gifUrls = list
              .map((item) => ((item['images']?['fixed_height_small']?['url']) as String?) ?? '')
              .where((u) => u.isNotEmpty)
              .toList();
        });
      }
    } finally {
      if (mounted) setState(() => _loadingGifs = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Stickers & GIFs'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'My Stickers'),
              Tab(text: 'GIFs (BYO Key)'),
            ],
          ),
        ),
        body: FutureBuilder<LocalAccount?>(
          future: db.accountsDao.getActiveAccount(),
          builder: (context, snap) {
            final me = snap.data;
            if (me == null) return const EditorialRowSkeleton(rows: 4);

            return TabBarView(
              children: [
                // Tab 1: Custom Sticker Studio
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: FilledButton.icon(
                        onPressed: () => _createStickerFromGallery(me.uid),
                        icon: const Icon(Icons.add_photo_alternate_rounded),
                        label: const Text('Create Custom Sticker from Photo'),
                      ),
                    ),
                    Expanded(
                      child: StreamBuilder<List<CustomSticker>>(
                        stream: db.socialDao.watchStickers(me.uid),
                        builder: (_, stSnap) {
                          final stickers = stSnap.data ?? [];
                          if (stickers.isEmpty) {
                            return const Center(child: Text('No custom stickers yet. Create one above!'));
                          }
                          return GridView.builder(
                            padding: const EdgeInsets.all(16),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                            ),
                            itemCount: stickers.length,
                            itemBuilder: (_, i) {
                              final st = stickers[i];
                              return FlatSurfaceCard(
                                padding: const EdgeInsets.all(8),
                                onTap: () {
                                  if (widget.pickerMode) {
                                    Navigator.of(context).pop(st.filePath);
                                  }
                                },
                                child: Stack(
                                  children: [
                                    Center(child: Image.file(File(st.filePath), fit: BoxFit.contain)),
                                    Positioned(
                                      top: 0,
                                      right: 0,
                                      child: InkWell(
                                        onTap: () => db.socialDao.deleteSticker(st.id),
                                        child: const Icon(Icons.cancel_rounded, size: 18, color: DarkTrust.danger),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),

                // Tab 2: GIPHY GIFs
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: TextField(
                        controller: _gifSearchCtrl,
                        decoration: InputDecoration(
                          hintText: 'Search GIPHY GIFs...',
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.search_rounded),
                            onPressed: () => _searchGiphy(_gifSearchCtrl.text),
                          ),
                        ),
                        onSubmitted: _searchGiphy,
                      ),
                    ),
                    if (_loadingGifs) const LinearProgressIndicator(),
                    Expanded(
                      child: GridView.builder(
                        padding: const EdgeInsets.all(16),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                        itemCount: _gifUrls.length,
                        itemBuilder: (_, i) => FlatSurfaceCard(
                          padding: const EdgeInsets.all(4),
                          onTap: () => _pickGif(_gifUrls[i]),
                          child: Image.network(_gifUrls[i], fit: BoxFit.cover),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

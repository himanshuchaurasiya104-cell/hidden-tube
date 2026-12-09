import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

void main() => runApp(const HiddenTubeApp());

class HiddenTubeApp extends StatelessWidget {
  const HiddenTubeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hidden Tube',
      builder: (context, child) =>
          LockGate(child: child ?? const SizedBox.shrink()),
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F0F0F),
      ),
      home: const FeedPage(),
    );
  }
}

// ---------------------------------------------------------------- data

class HiddenVideo {
  final String title;
  final String file;
  final String thumb;
  final int seconds;

  HiddenVideo({
    required this.title,
    required this.file,
    required this.thumb,
    required this.seconds,
  });

  Map<String, dynamic> toJson() =>
      {'title': title, 'file': file, 'thumb': thumb, 'seconds': seconds};

  factory HiddenVideo.fromJson(Map<String, dynamic> j) => HiddenVideo(
        title: j['title'] as String,
        file: j['file'] as String,
        thumb: j['thumb'] as String,
        seconds: j['seconds'] as int,
      );
}

class Store {
  static late Directory dir;
  static List<HiddenVideo> videos = [];

  static String path(String name) => p.join(dir.path, name);

  static Future<void> init() async {
    final base = await getApplicationDocumentsDirectory();
    dir = Directory(p.join(base.path, 'hidden'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final f = File(path('index.json'));
    if (await f.exists()) {
      final list = jsonDecode(await f.readAsString()) as List;
      videos = list
          .map((e) => HiddenVideo.fromJson(e as Map<String, dynamic>))
          .toList();
    }
  }

  static Future<void> save() async {
    final f = File(path('index.json'));
    await f.writeAsString(jsonEncode(videos.map((v) => v.toJson()).toList()));
  }

  static Future<void> discardFiles(HiddenVideo v) async {
    for (final n in [v.file, v.thumb]) {
      final f = File(path(n));
      if (await f.exists()) {
        await f.delete();
      }
    }
  }

  static Future<void> remove(HiddenVideo v) async {
    await discardFiles(v);
    videos.remove(v);
    await save();
  }
}

String fmt(int totalSeconds) {
  final h = totalSeconds ~/ 3600;
  final m = (totalSeconds % 3600) ~/ 60;
  final s = totalSeconds % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$m:$ss';
}

// ---------------------------------------------------------------- feed

class FeedPage extends StatefulWidget {
  const FeedPage({super.key});

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  bool ready = false;

  @override
  void initState() {
    super.initState();
    Store.init().then((_) {
      if (mounted) setState(() => ready = true);
    });
  }

  void snack(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> openPicker() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PickerPage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> unhide(HiddenVideo v) async {
    try {
      await PhotoManager.requestPermissionExtend();
      await PhotoManager.editor.saveVideo(
        File(Store.path(v.file)),
        title: v.title,
        relativePath: 'Movies',
      );
      await Store.remove(v);
      if (mounted) {
        setState(() {});
        snack('वीडियो गैलरी में वापस आ गया');
      }
    } catch (e) {
      if (mounted) snack('अनहाइड नहीं हो पाया: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hidden Tube'),
        backgroundColor: const Color(0xFF0F0F0F),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: openPicker,
        icon: const Icon(Icons.visibility_off),
        label: const Text('वीडियो हाइड करें'),
      ),
      body: !ready
          ? const Center(child: CircularProgressIndicator())
          : Store.videos.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'अभी कोई वीडियो हाइड नहीं है।\nनीचे "वीडियो हाइड करें" दबाएँ।',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 90),
                  itemCount: Store.videos.length,
                  itemBuilder: (context, i) {
                    final v = Store.videos[i];
                    return VideoCard(
                      video: v,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PlayerPage(video: v),
                        ),
                      ),
                      onUnhide: () => unhide(v),
                    );
                  },
                ),
    );
  }
}

class VideoCard extends StatelessWidget {
  final HiddenVideo video;
  final VoidCallback onTap;
  final VoidCallback onUnhide;

  const VideoCard({
    super.key,
    required this.video,
    required this.onTap,
    required this.onUnhide,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: onTap,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.file(
                    File(Store.path(video.thumb)),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: Colors.grey.shade900,
                      child: const Icon(Icons.movie, size: 48),
                    ),
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        fmt(video.seconds),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (_) => onUnhide(),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'unhide', child: Text('गैलरी में वापस लाएँ')),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- picker

class PickerPage extends StatefulWidget {
  const PickerPage({super.key});

  @override
  State<PickerPage> createState() => _PickerPageState();
}

class _PickerPageState extends State<PickerPage> {
  List<AssetEntity> assets = [];
  final Set<AssetEntity> selected = {};
  bool loading = true;
  bool denied = false;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final ps = await PhotoManager.requestPermissionExtend();
    if (!ps.hasAccess) {
      if (mounted) setState(() {
        denied = true;
        loading = false;
      });
      return;
    }
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.video,
      onlyAll: true,
    );
    if (paths.isEmpty) {
      if (mounted) setState(() => loading = false);
      return;
    }
    final n = await paths.first.assetCountAsync;
    final list = await paths.first.getAssetListRange(start: 0, end: n);
    if (mounted) {
      setState(() {
        assets = list;
        loading = false;
      });
    }
  }

  Future<void> hide() async {
    setState(() => busy = true);
    final added = <MapEntry<String, HiddenVideo>>[];

    for (final a in selected) {
      final src = await a.originFile;
      if (src == null) continue;
      final ext = p.extension(src.path);
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      final name = '$id${ext.isEmpty ? '.mp4' : ext}';
      final thumbName = '$id.jpg';

      await src.copy(Store.path(name));
      final Uint8List? t =
          await a.thumbnailDataWithSize(const ThumbnailSize(640, 360));
      if (t != null) {
        await File(Store.path(thumbName)).writeAsBytes(t);
      }
      added.add(MapEntry(
        a.id,
        HiddenVideo(
          title: a.title ?? p.basename(src.path),
          file: name,
          thumb: thumbName,
          seconds: a.videoDuration.inSeconds,
        ),
      ));
    }

    List<String> deleted = [];
    if (added.isNotEmpty) {
      try {
        deleted = await PhotoManager.editor
            .deleteWithIds(added.map((e) => e.key).toList());
      } catch (_) {}
    }

    var hiddenCount = 0;
    for (final e in added) {
      if (deleted.contains(e.key)) {
        Store.videos.insert(0, e.value);
        hiddenCount++;
      } else {
        await Store.discardFiles(e.value);
      }
    }
    await Store.save();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(hiddenCount == added.length
          ? '$hiddenCount वीडियो हाइड हो गए'
          : 'सिर्फ़ $hiddenCount वीडियो हाइड हुए (गैलरी से हटाने की इजाज़त नहीं मिली)'),
    ));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(selected.isEmpty
            ? 'वीडियो चुनें'
            : '${selected.length} चुने गए'),
        backgroundColor: const Color(0xFF0F0F0F),
        actions: [
          if (assets.isNotEmpty)
            TextButton(
              onPressed: () => setState(() {
                if (selected.length == assets.length) {
                  selected.clear();
                } else {
                  selected.addAll(assets);
                }
              }),
              child: const Text('सब चुनें'),
            ),
        ],
      ),
      bottomNavigationBar: selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: busy ? null : hide,
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.visibility_off),
                  label: Text(busy
                      ? 'हाइड हो रहे हैं...'
                      : '${selected.length} वीडियो हाइड करें'),
                ),
              ),
            ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : denied
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('वीडियो देखने की इजाज़त चाहिए'),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: PhotoManager.openSetting,
                        child: const Text('सेटिंग खोलें'),
                      ),
                    ],
                  ),
                )
              : assets.isEmpty
                  ? const Center(child: Text('गैलरी में कोई वीडियो नहीं मिला'))
                  : GridView.builder(
                      padding: const EdgeInsets.all(2),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 2,
                        crossAxisSpacing: 2,
                      ),
                      itemCount: assets.length,
                      itemBuilder: (context, i) {
                        final a = assets[i];
                        final on = selected.contains(a);
                        return GestureDetector(
                          onTap: busy
                              ? null
                              : () => setState(() {
                                    on ? selected.remove(a) : selected.add(a);
                                  }),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              AssetThumb(asset: a),
                              if (on)
                                Container(
                                  color: Colors.blue.withOpacity(0.45),
                                  child: const Icon(Icons.check_circle,
                                      size: 36, color: Colors.white),
                                ),
                              Positioned(
                                right: 4,
                                bottom: 4,
                                child: Text(
                                  fmt(a.videoDuration.inSeconds),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    shadows: [
                                      Shadow(blurRadius: 4, color: Colors.black)
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
    );
  }
}

class AssetThumb extends StatefulWidget {
  final AssetEntity asset;
  const AssetThumb({super.key, required this.asset});

  @override
  State<AssetThumb> createState() => _AssetThumbState();
}

class _AssetThumbState extends State<AssetThumb> {
  late final Future<Uint8List?> future;

  @override
  void initState() {
    super.initState();
    future = widget.asset.thumbnailDataWithSize(const ThumbnailSize(300, 300));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: future,
      builder: (context, snap) {
        if (snap.data == null) {
          return Container(color: Colors.grey.shade900);
        }
        return Image.memory(snap.data!, fit: BoxFit.cover);
      },
    );
  }
}

// ---------------------------------------------------------------- player

class SeekBar extends StatelessWidget {
  final double fraction;
  final bool dragging;
  final ValueChanged<double> onStart;
  final ValueChanged<double> onUpdate;
  final VoidCallback onEnd;

  const SeekBar({
    super.key,
    required this.fraction,
    required this.dragging,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, cons) {
      final w = cons.maxWidth;
      double fx(double dx) => (dx / w).clamp(0.0, 1.0).toDouble();
      final r = dragging ? 10.0 : 7.0;
      final x = w * fraction;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (d) => onStart(fx(d.localPosition.dx)),
        onHorizontalDragUpdate: (d) => onUpdate(fx(d.localPosition.dx)),
        onHorizontalDragEnd: (_) => onEnd(),
        onTapUp: (d) {
          onStart(fx(d.localPosition.dx));
          onEnd();
        },
        child: SizedBox(
          height: 36,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 16.5,
                height: 3,
                child: Container(color: Colors.white30),
              ),
              Positioned(
                left: 0,
                top: 16.5,
                height: 3,
                width: x,
                child: Container(color: Colors.red),
              ),
              Positioned(
                left: x - r,
                top: 18 - r,
                child: Container(
                  width: r * 2,
                  height: r * 2,
                  decoration: const BoxDecoration(
                    color: Colors.red,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class PlayerPage extends StatefulWidget {
  final HiddenVideo video;
  const PlayerPage({super.key, required this.video});

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> with WidgetsBindingObserver {
  late HiddenVideo current;
  VideoPlayerController? c; // main player
  VideoPlayerController? p; // silent player used only for the preview frame
  int loadId = 0;
  bool ready = false;
  bool previewReady = false;
  bool showControls = true;
  bool landscape = false;
  bool dragging = false;
  bool ended = false;
  bool previewBusy = false;
  double scrubFraction = 0;
  double lastPreviewF = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    current = widget.video;
    load(current);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c?.dispose();
    p?.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      c?.pause();
    }
  }

  Future<void> load(HiddenVideo v) async {
    final id = ++loadId;
    final oldC = c;
    final oldP = p;
    setState(() {
      current = v;
      ready = false;
      previewReady = false;
      dragging = false;
      ended = false;
      lastPreviewF = -1;
      c = null;
      p = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldC?.dispose();
      oldP?.dispose();
    });

    final path = Store.path(v.file);
    final nc = VideoPlayerController.file(File(path));
    try {
      await nc.initialize();
    } catch (_) {
      nc.dispose();
      return;
    }
    if (!mounted || id != loadId) {
      nc.dispose()

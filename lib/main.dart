import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.init();
  runApp(const HiddenTubeApp());
}

class HiddenTubeApp extends StatelessWidget {
  const HiddenTubeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hidden Tube',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F0F0F),
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.redAccent,
          brightness: Brightness.dark,
        ),
      ),
      builder: (context, child) =>
          LockGate(child: child ?? const SizedBox.shrink()),
      home: const FeedPage(),
    );
  }
}

// ---------------------------------------------------------------- data & store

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
  static String? savedPin;

  static String path(String name) => p.join(dir.path, name);

  static Future<void> init() async {
    final base = await getApplicationDocumentsDirectory();
    dir = Directory(p.join(base.path, 'hidden_vault'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    // Load Videos
    final f = File(path('index.json'));
    if (await f.exists()) {
      try {
        final list = jsonDecode(await f.readAsString()) as List;
        videos = list
            .map((e) => HiddenVideo.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        videos = [];
      }
    }

    // Load PIN
    final pinFile = File(path('pin.txt'));
    if (await pinFile.exists()) {
      savedPin = (await pinFile.readAsString()).trim();
    }
  }

  static Future<void> setPin(String pin) async {
    savedPin = pin;
    await File(path('pin.txt')).writeAsString(pin);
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

// ---------------------------------------------------------------- lock gate

class LockGate extends StatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool unlocked = false;
  String entered = '';
  String? confirmPin;
  String message = '';

  bool get isSettingUp => Store.savedPin == null || Store.savedPin!.isEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    message = isSettingUp ? 'नया 4-अंकों का PIN बनाएँ' : 'अपना PIN डालें';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // ऐप बैकग्राउंड में जाने पर दोबारा लॉक हो जाएगा
    if (state == AppLifecycleState.paused && !isSettingUp) {
      setState(() {
        unlocked = false;
        entered = '';
        message = 'अपना PIN डालें';
      });
    }
  }

  void onDigit(String d) {
    if (entered.length >= 4) return;
    setState(() => entered += d);

    if (entered.length == 4) {
      Future.delayed(const Duration(milliseconds: 150), _verify);
    }
  }

  void onDelete() {
    if (entered.isNotEmpty) {
      setState(() => entered = entered.substring(0, entered.length - 1));
    }
  }

  Future<void> _verify() async {
    if (isSettingUp) {
      if (confirmPin == null) {
        setState(() {
          confirmPin = entered;
          entered = '';
          message = 'PIN की पुष्टि के लिए दोबारा डालें';
        });
      } else if (confirmPin == entered) {
        await Store.setPin(entered);
        setState(() {
          unlocked = true;
          entered = '';
          confirmPin = null;
        });
      } else {
        setState(() {
          confirmPin = null;
          entered = '';
          message = 'PIN मेल नहीं खाया, फिर से नया PIN बनाएँ';
        });
      }
    } else {
      if (entered == Store.savedPin) {
        setState(() {
          unlocked = true;
          entered = '';
        });
      } else {
        HapticFeedback.heavyImpact();
        setState(() {
          entered = '';
          message = 'गलत PIN! फिर से कोशिश करें';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (unlocked) return widget.child;

    return Scaffold(
      backgroundColor: const Color(0xFF0F0F0F),
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock_outline, size: 54, color: Colors.redAccent),
            const SizedBox(height: 16),
            Text(
              message,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(4, (i) {
                final filled = i < entered.length;
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: filled ? Colors.redAccent : Colors.white24,
                  ),
                );
              }),
            ),
            const SizedBox(height: 40),
            _buildKeypad(),
          ],
        ),
      ),
    );
  }

  Widget _buildKeypad() {
    final keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', 'del'];
    return SizedBox(
      width: 280,
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
        ),
        itemCount: keys.length,
        itemBuilder: (context, i) {
          final k = keys[i];
          if (k.isEmpty) return const SizedBox.shrink();
          if (k == 'del') {
            return IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.backspace_outlined, size: 26),
            );
          }
          return InkWell(
            onTap: () => onDigit(k),
            borderRadius: BorderRadius.circular(40),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.08),
              ),
              alignment: Alignment.center,
              child: Text(
                k,
                style:
                    const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- feed

class FeedPage extends StatefulWidget {
  const FeedPage({super.key});

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  void snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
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
      final ps = await PhotoManager.requestPermissionExtend();
      if (!ps.hasAccess) {
        snack('गैलरी परमिशन नहीं मिली');
        return;
      }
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
      snack('अनहाइड नहीं हो पाया: $e');
    }
  }

  Future<void> deletePermanently(HiddenVideo v) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('हमेशा के लिए हटाएँ?'),
        content: const Text(
            'यह वीडियो ऐप से हमेशा के लिए डिलीट हो जाएगा और गैलरी में वापस नहीं जाएगा।'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('रद्द करें')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('डिलीट करें')),
        ],
      ),
    );
    if (ok == true) {
      await Store.remove(v);
      if (mounted) {
        setState(() {});
        snack('वीडियो डिलीट कर दिया गया');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.play_circle_fill, color: Colors.redAccent),
            SizedBox(width: 8),
            Text('Hidden Tube', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        backgroundColor: const Color(0xFF0F0F0F),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: openPicker,
        backgroundColor: Colors.redAccent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.visibility_off),
        label: const Text('वीडियो हाइड करें'),
      ),
      body: Store.videos.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'अभी कोई वीडियो हाइड नहीं है।\nनीचे "वीडियो हाइड करें" बटन दबाएँ।',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: Colors.white70),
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
                  onDelete: () => deletePermanently(v),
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
  final VoidCallback onDelete;

  const VideoCard({
    super.key,
    required this.video,
    required this.onTap,
    required this.onUnhide,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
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
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 8, right: 4),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: onTap,
                    child: Text(
                      video.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (val) {
                    if (val == 'unhide') onUnhide();
                    if (val == 'delete') onDelete();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: 'unhide', child: Text('गैलरी में वापस लाएँ')),
                    PopupMenuItem(
                        value: 'delete',
                        child: Text('हमेशा के लिए डिलीट करें',
                            style: TextStyle(color: Colors.redAccent))),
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
  final Set<String> selectedIds = {}; // Object की जगह सुरक्षित String IDs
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
      if (mounted) {
        setState(() {
          denied = true;
          loading = false;
        });
      }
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
    final selectedAssets =
        assets.where((a) => selectedIds.contains(a.id)).toList();
    final added = <MapEntry<String, HiddenVideo>>[];

    for (final a in selectedAssets) {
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
          title: (a.title != null && a.title!.isNotEmpty)
              ? a.title!
              : p.basenameWithoutExtension(src.path),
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
        // अगर यूजर ने गैलरी से डिलीट करने की परमिशन नहीं दी, तो डुप्लीकेट कॉपी हटा दें
        await Store.discardFiles(e.value);
      }
    }
    await Store.save();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(hiddenCount == added.length
          ? '$hiddenCount वीडियो हाइड हो गए'
          : 'सिर्फ़ $hiddenCount वीडियो हाइड हुए (गैलरी से हटाने की अनुमति नहीं मिली)'),
    ));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(selectedIds.isEmpty
            ? 'वीडियो चुनें'
            : '${selectedIds.length} चुने गए'),
        backgroundColor: const Color(0xFF0F0F0F),
        actions: [
          if (assets.isNotEmpty)
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                        if (selectedIds.length == assets.length) {
                          selectedIds.clear();
                        } else {
                          selectedIds.addAll(assets.map((e) => e.id));
                        }
                      }),
              child: Text(
                  selectedIds.length == assets.length ? 'सब हटाएँ' : 'सब चुनें'),
            ),
        ],
      ),
      bottomNavigationBar: selectedIds.isEmpty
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
                      : '${selectedIds.length} वीडियो हाइड

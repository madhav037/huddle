import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:video_player/video_player.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../friends/common.dart';

/// Opens the full-screen viewer. Resolves to true if anything was deleted.
/// [canDelete] is for items from /media only: Delete uses their id there.
Future<bool> openMediaViewer(BuildContext context, List<Media> items, int index, {bool canDelete = true}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => MediaViewer(items: items, initial: index, canDelete: canDelete), fullscreenDialog: true),
    ) ??
    false;

class MediaViewer extends StatefulWidget {
  final List<Media> items;
  final int initial;
  final bool canDelete;
  const MediaViewer({super.key, required this.items, this.initial = 0, this.canDelete = true});
  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<MediaViewer> {
  late final List<Media> _items = [...widget.items];
  late int _index = widget.initial.clamp(0, _items.length - 1);
  late final _pages = PageController(initialPage: _index);
  bool _deleted = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _delete(Media m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this?'),
        content: const Text('It goes for everyone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await Api.instance.delete('/media/${m.id}');
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
      return;
    }
    _deleted = true;
    if (!mounted) return;
    if (_items.length == 1) return Navigator.pop(context, true);
    setState(() {
      _items.remove(m);
      _index = _index.clamp(0, _items.length - 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = _items[_index];
    final mine = widget.canDelete && m.userId == Session.instance.user?.id;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _deleted);
      },
      child: Scaffold(
        backgroundColor: Palette.ink,
        appBar: AppBar(
          backgroundColor: Palette.ink,
          foregroundColor: Palette.paper,
          title: Text('${_index + 1} of ${_items.length}', style: HuddleTheme.display(18, color: Palette.paper)),
          actions: [
            if (mine)
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () => _delete(m),
              ),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: _items.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) => _items[i].kind == 'video'
                  ? _VideoPage(_items[i], active: i == _index, key: ValueKey(_items[i].id))
                  : InteractiveViewer(
                      maxScale: 5,
                      child: Center(
                        child: Image.network(
                          _items[i].url,
                          fit: BoxFit.contain,
                          semanticLabel: _items[i].caption ?? 'Photo',
                          loadingBuilder: (_, child, p) => p == null
                              ? child
                              : Center(child: CircularProgressIndicator(color: Palette.paper)),
                          errorBuilder: (_, _, _) =>
                              Icon(Icons.broken_image_outlined, color: Palette.paper, size: 48),
                        ),
                      ),
                    ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Row(children: [
                Avatar(Session.instance.memberById(m.userId), size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (m.caption != null && m.caption!.isNotEmpty)
                      Text(m.caption!, style: TextStyle(color: Palette.paper, fontSize: 16)),
                    Text(
                      '${Session.instance.nameOf(m.userId)} · ${DateFormat('EEE d MMM y').format(DateTime.parse(m.day))}',
                      style: TextStyle(color: Palette.paper.withValues(alpha: 0.75), fontSize: 13),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Only the visible page holds a controller; it is dropped when you swipe away.
class _VideoPage extends StatefulWidget {
  final Media media;
  final bool active;
  const _VideoPage(this.media, {required this.active, super.key});
  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  VideoPlayerController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(_VideoPage old) {
    super.didUpdateWidget(old);
    if (widget.active && _c == null) _start();
    if (!widget.active && _c != null) _stop();
  }

  Future<void> _start() async {
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.media.url));
    _c = c;
    try {
      await c.initialize();
      await c.setLooping(true);
      if (mounted && _c == c) {
        await c.play();
        setState(() {});
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _stop() {
    _c?.dispose();
    _c = null;
    setState(() {});
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_failed) {
      return Center(child: Text("Couldn't play this video", style: TextStyle(color: Palette.paper)));
    }
    if (c == null || !c.value.isInitialized) {
      return Stack(fit: StackFit.expand, children: [
        if (widget.media.thumbUrl != null) Image.network(widget.media.thumbUrl!, fit: BoxFit.contain),
        Center(child: CircularProgressIndicator(color: Palette.paper)),
      ]);
    }
    return Semantics(
      label: c.value.isPlaying ? 'Pause video' : 'Play video',
      button: true,
      child: GestureDetector(
        onTap: () {
          c.value.isPlaying ? c.pause() : c.play();
          setState(() {});
        },
        child: Stack(alignment: Alignment.center, children: [
          AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
          if (!c.value.isPlaying) Icon(Icons.play_circle_fill_rounded, size: 72, color: Palette.paper),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: VideoProgressIndicator(c, allowScrubbing: true,
                colors: const VideoProgressColors(playedColor: Palette.tomato)),
          ),
        ]),
      ),
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../friends/common.dart';
import 'media_thumb.dart';
import 'media_viewer.dart';
import 'upload.dart';

const _tile = 96.0;

class _Pending {
  final XFile file;
  final String kind;
  final String? caption;
  double progress = 0;
  Object? error;
  _Pending(this.file, this.kind, this.caption);
}

/// Horizontal strip of photos/videos for a calendar day (all of that day's
/// media) or for one event, with an "add" tile. Exactly one of day / eventId is set.
class MediaStrip extends StatefulWidget {
  final String? day; // YYYY-MM-DD
  final int? eventId;
  const MediaStrip({super.key, this.day, this.eventId})
      : assert((day == null) != (eventId == null), 'Set exactly one of day or eventId');
  @override
  State<MediaStrip> createState() => _MediaStripState();
}

class _MediaStripState extends State<MediaStrip> {
  List<Media>? _items;
  Object? _error;
  final _pending = <_Pending>[];
  final _picker = ImagePicker();
  String? _eventDay;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MediaStrip old) {
    super.didUpdateWidget(old);
    if (old.day != widget.day || old.eventId != widget.eventId) {
      _eventDay = null;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _items = null;
      _error = null;
    });
    try {
      final day = widget.day;
      final list = await Api.instance.get(
        day != null ? '/media?from=$day&to=$day' : '/events/${widget.eventId}/media',
      ) as List;
      final items = list.map((j) => Media.fromJson(j as Map<String, dynamic>)).where((m) => day == null || m.day == day);
      if (mounted) setState(() => _items = items.toList());
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Event mode needs a day for POST /media: today if the event spans it, else its first day.
  Future<String> _dayForUpload() async {
    if (widget.day != null) return widget.day!;
    if (_eventDay != null) return _eventDay!;
    final e = EventView.fromJson(await Api.instance.get('/events/${widget.eventId}') as Map<String, dynamic>);
    final today = dayKey(DateTime.now());
    final first = dayKey(e.startsAt);
    final last = dayKey(e.endsAt);
    return _eventDay = today.compareTo(first) >= 0 && today.compareTo(last) <= 0 ? today : first;
  }

  Future<void> _add() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (key, icon, label) in [
            ('photos', Icons.photo_library_outlined, 'Choose photos'),
            ('camera', Icons.photo_camera_outlined, 'Take a photo'),
            ('record', Icons.videocam_outlined, 'Record a video (up to 60 s)'),
            ('video', Icons.video_library_outlined, 'Choose a video'),
          ])
            ListTile(
              minTileHeight: 56,
              leading: Icon(icon, color: Palette.ink),
              title: Text(label, style: const TextStyle(fontSize: 16)),
              onTap: () => Navigator.pop(c, key),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (choice == null) return;
    final List<XFile> files;
    final String kind;
    try {
      switch (choice) {
        case 'photos':
          files = await _picker.pickMultiImage(maxWidth: 2048, imageQuality: 85);
          kind = 'photo';
        case 'camera':
          final f = await _picker.pickImage(source: ImageSource.camera, maxWidth: 2048, imageQuality: 85);
          files = [?f];
          kind = 'photo';
        default:
          final f = await _picker.pickVideo(
            source: choice == 'record' ? ImageSource.camera : ImageSource.gallery,
            maxDuration: const Duration(seconds: maxVideoSeconds),
          );
          files = [?f];
          kind = 'video';
      }
    } catch (e) {
      if (mounted) toast(context, "Couldn't open that. Check the app's camera and photo permissions.");
      return;
    }
    if (files.isEmpty || !mounted) return;
    if (kind == 'video' && !await _shortEnough(files.first)) {
      if (mounted) toast(context, 'Videos can be up to $maxVideoSeconds seconds. Trim it and try again.');
      return;
    }
    if (!mounted) return;
    final caption = await _askCaption(files.length);
    if (caption == null) return;
    final jobs = [for (final f in files) _Pending(f, kind, caption)];
    setState(() => _pending.addAll(jobs));
    for (final j in jobs) {
      await _upload(j);
    }
  }

  /// The gallery picker ignores maxDuration, so check the file itself.
  Future<bool> _shortEnough(XFile f) async {
    final c = VideoPlayerController.file(File(f.path));
    try {
      await c.initialize();
      return c.value.duration.inMilliseconds <= (maxVideoSeconds + 1) * 1000;
    } catch (_) {
      return true; // can't read it here; let the upload decide
    } finally {
      await c.dispose();
    }
  }

  /// Null when cancelled; '' when skipped.
  Future<String?> _askCaption(int count) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(count == 1 ? 'Add it to the day' : 'Add $count to the day'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 200,
          decoration: const InputDecoration(hintText: 'Caption (optional)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Upload')),
        ],
      ),
    ).whenComplete(() => WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.dispose()));
  }

  Future<void> _upload(_Pending j) async {
    j.error = null;
    j.progress = 0;
    if (mounted) setState(() {});
    try {
      final m = await uploadMedia(
        file: j.file,
        kind: j.kind,
        day: await _dayForUpload(),
        eventId: widget.eventId,
        caption: j.caption,
        onProgress: (p) {
          if (mounted) setState(() => j.progress = p);
        },
      );
      _pending.remove(j);
      _items = [m, ...?_items];
      if (mounted) setState(() {});
    } catch (e) {
      j.error = e;
      if (!mounted) return;
      setState(() {});
      toast(context, "Upload didn't finish: $e");
    }
  }

  Future<void> _open(int i) async {
    if (await openMediaViewer(context, _items!, i)) _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return SizedBox(
      height: _tile,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _AddTile(onTap: _add, wide: (items?.isEmpty ?? false) && _pending.isEmpty),
          for (final p in _pending) _PendingTile(p, onRetry: () => _upload(p)),
          if (_error != null)
            _MessageTile("Photos didn't load", action: 'Retry', onTap: _load)
          else if (items == null)
            const _MessageTile('Loading photos…')
          else
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: SizedBox.square(dimension: _tile, child: MediaThumb(items[i], onTap: () => _open(i))),
              ),
        ],
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  final VoidCallback onTap;
  final bool wide;
  const _AddTile({required this.onTap, required this.wide});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Add photos or a video',
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: wide ? 180 : _tile,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.fromBorderSide(inkSide),
            ),
            padding: const EdgeInsets.all(10),
            child: wide
                ? const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.add_rounded, color: Palette.ink),
                    SizedBox(width: 6),
                    Flexible(child: Text('Add photos', style: TextStyle(fontWeight: FontWeight.w700))),
                  ])
                : const Icon(Icons.add_rounded, color: Palette.ink, size: 30),
          ),
        ),
      );
}

class _PendingTile extends StatelessWidget {
  final _Pending p;
  final VoidCallback onRetry;
  const _PendingTile(this.p, {required this.onRetry});
  @override
  Widget build(BuildContext context) {
    final failed = p.error != null;
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Semantics(
        label: failed ? 'Upload failed, tap to retry' : 'Uploading ${(p.progress * 100).round()} percent',
        button: failed,
        child: GestureDetector(
          onTap: failed ? onRetry : null,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox.square(
              dimension: _tile,
              child: Stack(fit: StackFit.expand, children: [
                if (p.kind == 'photo')
                  Image.file(File(p.file.path), fit: BoxFit.cover, cacheWidth: 200, excludeFromSemantics: true)
                else
                  const ColoredBox(color: Palette.paperDeep, child: Icon(Icons.videocam_outlined)),
                ColoredBox(color: Palette.ink.withValues(alpha: 0.55)),
                Center(
                  child: failed
                      ? const Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.refresh_rounded, color: Palette.paper),
                          Text('Retry', style: TextStyle(color: Palette.paper, fontWeight: FontWeight.w700)),
                        ])
                      : SizedBox.square(
                          dimension: 36,
                          child: CircularProgressIndicator(
                            value: p.progress > 0 ? p.progress : null,
                            strokeWidth: 3,
                            color: Palette.paper,
                          ),
                        ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageTile extends StatelessWidget {
  final String text;
  final String? action;
  final VoidCallback? onTap;
  const _MessageTile(this.text, {this.action, this.onTap});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(children: [
          Text(text, style: const TextStyle(color: Palette.inkSoft)),
          if (action != null) TextButton(onPressed: onTap, child: Text(action!)),
        ]),
      );
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme.dart';

const maxVoiceSeconds = 180;

String clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Record a voice note (up to 3 minutes), listen back, re-record or remove it.
/// [onChanged] gets the recorded file path, or null when there is none.
class VoiceRecorder extends StatefulWidget {
  final ValueChanged<String?> onChanged;
  const VoiceRecorder({super.key, required this.onChanged});
  @override
  State<VoiceRecorder> createState() => _VoiceRecorderState();
}

class _VoiceRecorderState extends State<VoiceRecorder> {
  final _rec = AudioRecorder();
  Timer? _tick;
  Duration _elapsed = Duration.zero;
  bool _recording = false;
  String? _path;
  String? _error;

  @override
  void dispose() {
    _tick?.cancel();
    _rec.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    if (!await _rec.hasPermission()) {
      setState(() => _error = 'ETP needs the microphone to record. Allow it in your phone settings.');
      return;
    }
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/request-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000), path: path);
    _elapsed = Duration.zero;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _elapsed += const Duration(seconds: 1));
      if (_elapsed.inSeconds >= maxVoiceSeconds) _stop();
    });
    setState(() => _recording = true);
  }

  Future<void> _stop() async {
    _tick?.cancel();
    final path = await _rec.stop();
    if (!mounted) return;
    setState(() {
      _recording = false;
      _path = path;
    });
    widget.onChanged(path);
  }

  void _remove() {
    final p = _path;
    if (p != null) File(p).delete().ignore();
    setState(() => _path = null);
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_recording) {
      body = Row(children: [
        const Icon(Icons.fiber_manual_record_rounded, color: Palette.tomato),
        const SizedBox(width: 8),
        Expanded(child: Text('Recording ${clock(_elapsed)} / ${clock(const Duration(seconds: maxVoiceSeconds))}')),
        FilledButton.icon(
          onPressed: _stop,
          icon: const Icon(Icons.stop_rounded),
          label: const Text('Stop'),
          style: FilledButton.styleFrom(backgroundColor: Palette.tomato),
        ),
      ]);
    } else if (_path != null) {
      body = Row(children: [
        Expanded(child: VoicePlayer(file: _path)),
        IconButton(tooltip: 'Remove voice note', onPressed: _remove, icon: const Icon(Icons.delete_outline_rounded)),
      ]);
    } else {
      body = OutlinedButton.icon(
        onPressed: _start,
        icon: const Icon(Icons.mic_none_rounded),
        label: const Text('Explain it in a voice note'),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      body,
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(_error!, style: const TextStyle(color: Palette.danger)),
        ),
    ]);
  }
}

/// Play/pause for a voice note from a local [file] or a [url].
class VoicePlayer extends StatefulWidget {
  final String? file;
  final String? url;
  const VoicePlayer({super.key, this.file, this.url}) : assert(file != null || url != null);
  @override
  State<VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<VoicePlayer> {
  VideoPlayerController? _c; // video_player plays audio-only files too
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    var c = _c;
    if (c == null) {
      setState(() => _loading = true);
      c = widget.file != null
          ? VideoPlayerController.file(File(widget.file!))
          : VideoPlayerController.networkUrl(Uri.parse(widget.url!));
      try {
        await c.initialize();
      } catch (_) {
        c.dispose();
        if (mounted) {
          setState(() {
            _loading = false;
            _error = 'Could not play this voice note.';
          });
        }
        return;
      }
      c.addListener(() {
        if (mounted) setState(() {});
      });
      if (!mounted) return c.dispose();
      setState(() {
        _c = c;
        _loading = false;
      });
    }
    final v = c.value;
    if (v.isPlaying) {
      await c.pause();
    } else {
      if (v.position >= v.duration) await c.seekTo(Duration.zero);
      await c.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _c?.value;
    final playing = v?.isPlaying ?? false;
    final label = _error ??
        (v == null ? 'Voice note' : '${clock(v.position)} / ${clock(v.duration)}');
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
      decoration: BoxDecoration(color: Palette.paperDeep, borderRadius: BorderRadius.circular(999)),
      child: Row(children: [
        IconButton(
          tooltip: playing ? 'Pause voice note' : 'Play voice note',
          onPressed: _loading ? null : _toggle,
          icon: _loading
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Palette.ink))
              : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Palette.ink),
        ),
        Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
        const Icon(Icons.graphic_eq_rounded, color: Palette.inkSoft, size: 20),
      ]),
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme.dart';
import '../friends/common.dart';
import 'upload.dart';

/// Asks where from, then picks photos or one video ([kind] is photo | video).
/// Null when cancelled, or when it can't be used (the person is told why).
Future<({List<XFile> files, String kind})?> pickMedia(BuildContext context, {bool multi = true}) async {
  final picker = ImagePicker();
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final (key, icon, label) in [
          ('photos', Icons.photo_library_outlined, multi ? 'Choose photos' : 'Choose a photo'),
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
  if (choice == null) return null;
  final List<XFile> files;
  final String kind;
  try {
    switch (choice) {
      case 'photos' when multi:
        files = await picker.pickMultiImage(maxWidth: 2048, imageQuality: 85);
        kind = 'photo';
      case 'photos' || 'camera':
        final f = await picker.pickImage(
          source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 2048,
          imageQuality: 85,
        );
        files = [?f];
        kind = 'photo';
      default:
        final f = await picker.pickVideo(
          source: choice == 'record' ? ImageSource.camera : ImageSource.gallery,
          maxDuration: const Duration(seconds: maxVideoSeconds),
        );
        files = [?f];
        kind = 'video';
    }
  } catch (e) {
    if (context.mounted) toast(context, "Couldn't open that. Check the app's camera and photo permissions.");
    return null;
  }
  if (files.isEmpty) return null;
  if (kind == 'video' && !await _shortEnough(files.first)) {
    if (context.mounted) toast(context, 'Videos can be up to $maxVideoSeconds seconds. Trim it and try again.');
    return null;
  }
  return (files: files, kind: kind);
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

/// A one-field dialog. Null when cancelled; '' when left empty.
Future<String?> askText(BuildContext context, {required String title, required String hint, required String yes, String? initial, int maxLength = 200}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLength: maxLength,
        decoration: InputDecoration(hintText: hint, hintMaxLines: 3),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: Text(yes)),
      ],
    ),
  ).whenComplete(() => WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.dispose()));
}

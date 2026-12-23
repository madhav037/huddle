import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/theme.dart';

String formatDuration(num seconds) {
  final s = seconds.round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// A photo or video tile. Videos get a play mark and duration badge.
class MediaThumb extends StatelessWidget {
  final Media media;
  final VoidCallback? onTap;
  final BorderRadius radius;
  const MediaThumb(this.media, {super.key, this.onTap, this.radius = const BorderRadius.all(Radius.circular(12))});

  @override
  Widget build(BuildContext context) {
    final video = media.kind == 'video';
    return Semantics(
      button: onTap != null,
      label: '${video ? 'Video' : 'Photo'}${media.caption != null ? ': ${media.caption}' : ''}',
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(fit: StackFit.expand, children: [
            ColoredBox(color: Palette.paperDeep),
            Image.network(
              media.thumbUrl ?? media.url,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const Icon(Icons.image_not_supported_outlined, color: Palette.inkSoft),
            ),
            if (video)
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: Palette.ink, borderRadius: BorderRadius.circular(6)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.play_arrow_rounded, color: Palette.paper, size: 14),
                    if (media.duration != null)
                      Text(formatDuration(media.duration!),
                          style: const TextStyle(color: Palette.paper, fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

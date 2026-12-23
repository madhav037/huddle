import 'package:flutter/material.dart';

// STUB — owned by the social/media worker. Horizontal strip of photos/videos
// for a calendar day (all day media) or for one event, with an "add" tile.
// Exactly one of day / eventId is set.
class MediaStrip extends StatelessWidget {
  final String? day; // YYYY-MM-DD
  final int? eventId;
  const MediaStrip({super.key, this.day, this.eventId});
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// Small shared pieces for calendar/events/plans screens.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../calendar/calendar_math.dart';

/// Bumped after any create/edit/delete/RSVP so tabs kept alive by the
/// IndexedStack (Calendar, Plans) reload.
final eventsChanged = ValueNotifier<int>(0);
void bumpEvents() => eventsChanged.value++;

const rsvpLabels = {'going': 'Going', 'maybe': 'Maybe', 'declined': "Can't", 'pending': 'Invited'};

Color eventColor(EventView e) =>
    e.busy ? Palette.busy : (e.color != null ? parseHex(e.color) : Session.instance.colorOf(e.ownerId));

/// "Thu 24 Dec · 18:00–20:00", "Fri 25 – Sun 27 Dec", ...
String fmtRange(EventView e) => fmtTimes(e.startsAt, e.endsAt, e.allDay, effectiveEnd(e));

String fmtTimes(DateTime s, DateTime e, bool allDay, [DateTime? exclusiveEnd]) {
  final day = DateFormat('EEE d MMM'), hm = DateFormat.Hm();
  if (allDay) {
    final last = addDays(exclusiveEnd ?? e, -1);
    if (!last.isAfter(dateOnly(s))) return day.format(s);
    return '${DateFormat(s.month == last.month ? 'EEE d' : 'EEE d MMM').format(s)} – ${day.format(last)}';
  }
  // Ending at the next midnight still reads as one evening.
  if (dateOnly(s) == dateOnly(e) || e == addDays(s, 1)) {
    return '${day.format(s)} · ${hm.format(s)}–${hm.format(e)}';
  }
  return '${day.format(s)} ${hm.format(s)} → ${day.format(e)} ${hm.format(e)}';
}

/// Spinner that turns into a calm "waking the server" note: the free server
/// can take ~50 s to start, and Api waits up to 90 s before failing.
class Loading extends StatefulWidget {
  const Loading({super.key});
  @override
  State<Loading> createState() => _LoadingState();
}

class _LoadingState extends State<Loading> {
  bool _slow = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 5), () => setState(() => _slow = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3, color: Palette.ink)),
          if (_slow) ...[
            const SizedBox(height: 16),
            Text('Waking the server…', style: HuddleTheme.display(20)),
            const SizedBox(height: 6),
            const Text('It naps when nobody’s around. Up to a minute.',
                textAlign: TextAlign.center, style: TextStyle(color: Palette.inkSoft)),
          ],
        ]),
      );
}

class ErrorRetry extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const ErrorRetry({super.key, required this.error, required this.onRetry});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('That didn’t load', style: HuddleTheme.display(20)),
          const SizedBox(height: 6),
          Text('$error', textAlign: TextAlign.center, style: const TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ]),
      );
}

/// Centered message for empty lists.
class EmptyNote extends StatelessWidget {
  final String title;
  final String? body;
  const EmptyNote(this.title, {super.key, this.body});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(children: [
          Text(title, textAlign: TextAlign.center, style: HuddleTheme.display(20)),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(body!, textAlign: TextAlign.center, style: const TextStyle(color: Palette.inkSoft)),
          ],
        ]),
      );
}

/// A person's initial on their colour.
class Avatar extends StatelessWidget {
  final int userId;
  final double size;
  const Avatar(this.userId, {super.key, this.size = 36});
  @override
  Widget build(BuildContext context) {
    final c = Session.instance.colorOf(userId);
    final name = Session.instance.nameOf(userId);
    return Semantics(
      label: name,
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Palette.ink, width: 1.5)),
        child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
            style: HuddleTheme.display(size * 0.45, color: onColor(c))),
      ),
    );
  }
}

/// Diagonal hatching for hidden ("Busy") blocks.
class HatchPainter extends CustomPainter {
  const HatchPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Palette.paperDeep);
    final p = Paint()
      ..color = Palette.busy
      ..strokeWidth = 2;
    for (double x = -size.height; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
  }

  @override
  bool shouldRepaint(HatchPainter oldDelegate) => false;
}

/// An event block: a solid slab in the event's colour, or hatched "Busy".
class Slab extends StatelessWidget {
  final EventView event;
  final bool showTime;
  final VoidCallback? onTap;
  const Slab(this.event, {super.key, this.showTime = true, this.onTap});

  @override
  Widget build(BuildContext context) {
    final busy = event.busy;
    final bg = eventColor(event);
    final fg = busy ? Palette.ink : onColor(bg);
    final label = busy ? 'Busy' : (event.title ?? '');
    // One paragraph that clips: short slabs (15 min, split lanes) must not overflow.
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          if (showTime && !busy && !event.allDay)
            TextSpan(text: '\n${DateFormat.Hm().format(event.startsAt)}', style: const TextStyle(fontSize: 11)),
        ]),
        overflow: TextOverflow.clip,
        style: TextStyle(color: fg, height: 1.2),
      ),
    );
    final box = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          color: busy ? null : bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Palette.ink, width: 1.5),
        ),
        child: busy ? CustomPaint(painter: const HatchPainter(), child: body) : body,
      ),
    );
    // Busy blocks are never tappable: their details are hidden from us.
    if (busy || onTap == null) return Semantics(label: label, child: box);
    return Semantics(button: true, label: label, child: GestureDetector(onTap: onTap, child: box));
  }
}

/// Ink/paper selection: the theme's default (tomato + white) is under 4.5:1.
final inkSegments = SegmentedButton.styleFrom(
  selectedBackgroundColor: Palette.ink,
  selectedForegroundColor: Palette.paper,
  foregroundColor: Palette.ink,
  side: const BorderSide(color: Palette.ink, width: 1.5),
);

/// Multi-select chip, ink when selected.
class PickChip extends StatelessWidget {
  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final Color? dot;
  const PickChip({super.key, required this.label, required this.selected, required this.onSelected, this.dot});
  @override
  Widget build(BuildContext context) => FilterChip(
        label: Text(label),
        avatar: dot == null ? null : CircleAvatar(backgroundColor: dot, radius: 7),
        selected: selected,
        showCheckmark: false,
        selectedColor: Palette.ink,
        side: const BorderSide(color: Palette.ink, width: 1.5),
        labelStyle: TextStyle(color: selected ? Palette.paper : Palette.ink, fontWeight: FontWeight.w600),
        materialTapTargetSize: MaterialTapTargetSize.padded,
        onSelected: onSelected,
      );
}

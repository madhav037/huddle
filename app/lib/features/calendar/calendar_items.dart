// What the calendar views draw: events, holidays and birthdays, plus their
// compact bar (month cells, all-day rows) and list tile (agenda, day list).
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../events/ui.dart';
import 'calendar_math.dart';
import '../challenges/challenge_model.dart';
import 'holidays.dart';

sealed class CalItem {
  const CalItem();
}

class EventItem extends CalItem {
  final EventView event;
  const EventItem(this.event);
}

class HolidayItem extends CalItem {
  final String name;
  final bool public; // a day off, not just a festival
  const HolidayItem(this.name, {this.public = true});
}

class BirthdayItem extends CalItem {
  final User user;
  const BirthdayItem(this.user);
}

/// One of my challenge check-ins ("Gym ✓"). Only ever my own, from GET /challenges/days.
class ChallengeItem extends CalItem {
  final ChallengeDay day;
  const ChallengeItem(this.day);
}

typedef Span = (CalItem, DateTime, DateTime); // item, first day, last day (inclusive)

/// Holidays, then birthdays of [visible] members, then events that involve
/// a visible member (owner or "going"), for the days in [from, to). With
/// [everyone], all events show, even from members not loaded yet.
List<Span> collectItems(List<EventView> events, List<User> visible, DateTime from, DateTime to,
    {bool everyone = false, List<ChallengeDay> checkIns = const []}) {
  final ids = visible.map((m) => m.id).toSet();
  final out = <Span>[];
  for (var d = dateOnly(from); d.isBefore(to); d = addDays(d, 1)) {
    final h = holidayOn(d);
    if (h != null) out.add((HolidayItem(h, public: isPublicHoliday(d)), d, d));
    for (final b in birthdaysOn(visible, d)) {
      out.add((BirthdayItem(b), d, d));
    }
  }
  for (final k in checkIns) {
    if (!k.day.isBefore(dateOnly(from)) && k.day.isBefore(to)) out.add((ChallengeItem(k), k.day, k.day));
  }
  final evs = events.where((e) => overlaps(e, from, to) && (everyone || busyIds(e).any(ids.contains))).toList()
    ..sort((a, b) => effectiveStart(a).compareTo(effectiveStart(b)));
  for (final e in evs) {
    out.add((EventItem(e), dateOnly(effectiveStart(e)), lastDayOf(e)));
  }
  return out;
}

List<CalItem> itemsOn(List<Span> spans, DateTime day) => [
      for (final (item, first, last) in spans)
        if (!day.isBefore(first) && !day.isAfter(last)) item,
    ];

IconData _checkInIcon(ChallengeDay d) => d.unverified ? Icons.location_off_outlined : Icons.check_circle_outline_rounded;

String _label(CalItem item) => switch (item) {
      EventItem(:final event) => event.busy ? 'Busy' : (event.title ?? ''),
      HolidayItem(:final name) => name,
      BirthdayItem(:final user) => '${user.displayName}’s birthday',
      ChallengeItem(:final day) => '${day.emoji ?? '🎯'} ${day.title}${day.unverified ? '' : ' ✓'}',
    };

/// Compact one-line bar. Events are slabs in their colour (busy: hatched
/// "Busy"); holidays are outlined paper with a small icon; birthdays carry a cake.
class ItemBar extends StatelessWidget {
  final CalItem item;
  final double height;
  final bool clippedStart, clippedEnd;
  const ItemBar(this.item, {super.key, this.height = 18, this.clippedStart = false, this.clippedEnd = false});

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.horizontal(
      left: Radius.circular(clippedStart ? 0 : 5),
      right: Radius.circular(clippedEnd ? 0 : 5),
    );
    final (Color? bg, Color fg, IconData? icon) = switch (item) {
      EventItem(:final event) when event.busy => (null, Palette.ink, null),
      EventItem(:final event) =>
        (eventColor(event), onColor(eventColor(event)), event.repeat != null ? Icons.repeat_rounded : null),
      HolidayItem() => (Palette.paper, Palette.ink, Icons.celebration_outlined),
      BirthdayItem(:final user) => (user.colorValue, onColor(user.colorValue), Icons.cake_rounded),
      ChallengeItem(:final day) => (Palette.paper, Palette.ink, _checkInIcon(day)),
    };
    final small = height < 22;
    final text = Padding(
      padding: EdgeInsets.symmetric(horizontal: small ? 3 : 6),
      child: Row(children: [
        if (icon != null) ...[Icon(icon, size: small ? 10 : 13, color: fg), const SizedBox(width: 2)],
        Expanded(
          child: Text(_label(item),
              maxLines: 1,
              overflow: TextOverflow.clip,
              softWrap: false,
              style: TextStyle(color: fg, fontSize: small ? 10.5 : 12.5, fontWeight: FontWeight.w700, height: 1.1)),
        ),
      ]),
    );
    final isBusy = item is EventItem && (item as EventItem).event.busy;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(color: Palette.ink, width: item is HolidayItem || item is ChallengeItem ? 1 : 1.2),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: isBusy ? CustomPaint(painter: const HatchPainter(), child: text) : Align(alignment: Alignment.centerLeft, child: text),
      ),
    );
  }
}

/// A list row for agenda, the month's day list and search.
class ItemTile extends StatelessWidget {
  final CalItem item;
  final DateTime? day; // the day this row sits under, for "continues" text
  final VoidCallback? onTap;
  const ItemTile(this.item, {super.key, this.day, this.onTap});

  @override
  Widget build(BuildContext context) {
    final (String time, String title, String? sub, Widget swatch) = switch (item) {
      HolidayItem(:final name, :final public) => (
          'All day',
          name,
          public ? 'Public holiday' : 'Festival',
          _Swatch(color: Palette.paper, icon: Icons.celebration_outlined, iconColor: Palette.ink),
        ),
      BirthdayItem(:final user) => (
          'All day',
          '${user.displayName}’s birthday',
          null,
          _Swatch(color: user.colorValue, icon: Icons.cake_rounded, iconColor: onColor(user.colorValue)),
        ),
      ChallengeItem(:final day) => (
          'All day',
          '${day.emoji ?? '🎯'} ${day.title}',
          day.unverified ? 'You checked in, not location-checked' : 'You checked in',
          _Swatch(color: Palette.paper, icon: _checkInIcon(day), iconColor: Palette.ink),
        ),
      EventItem(:final event) => (
          _when(event),
          event.busy ? '${Session.instance.nameOf(event.ownerId)} is busy' : (event.title ?? ''),
          event.busy
              ? 'Details kept secret'
              : [
                  if (event.ownerId != Session.instance.user?.id) Session.instance.nameOf(event.ownerId),
                  ?event.location,
                ].join(' · '),
          event.busy ? const _Swatch(hatched: true, bar: true) : _Swatch(color: eventColor(event), bar: true),
        ),
    };
    final repeat = item is EventItem && (item as EventItem).event.repeat != null;
    final tappable = item is EventItem && !(item as EventItem).event.busy && onTap != null;
    return InkWell(
      onTap: tappable ? onTap : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            SizedBox(
              width: 64,
              child: Text(time, style: TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w600, fontSize: 13)),
            ),
            swatch,
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                if (sub != null && sub.isNotEmpty)
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Palette.inkSoft)),
              ]),
            ),
            if (repeat) Icon(Icons.repeat_rounded, size: 18, color: Palette.inkSoft, semanticLabel: 'Repeats'),
          ]),
        ),
      ),
    );
  }

  String _when(EventView e) {
    if (e.allDay) return 'All day';
    final d = day;
    final hm = DateFormat.Hm();
    if (d != null && dateOnly(e.startsAt).isBefore(d)) return lastDayOf(e) == d ? 'until ${hm.format(e.endsAt)}' : 'All day';
    return hm.format(e.startsAt);
  }
}

class _Swatch extends StatelessWidget {
  final Color? color;
  final IconData? icon;
  final Color? iconColor;
  final bool hatched;
  final bool bar; // events: a tall colour bar instead of a square
  const _Swatch({this.color, this.icon, this.iconColor, this.hatched = false, this.bar = false});
  @override
  Widget build(BuildContext context) => Container(
        width: bar ? 8 : 28,
        height: bar ? 38 : 28,
        margin: bar ? const EdgeInsets.symmetric(horizontal: 10) : null,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Palette.ink, width: 1.5),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: hatched
              ? const CustomPaint(painter: HatchPainter(), size: Size(28, 38))
              : (icon == null ? null : Icon(icon, size: 16, color: iconColor)),
        ),
      );
}

/// "Thursday 24 December" style day header, with "Today"/"Tomorrow".
String dayHeading(DateTime day) {
  final today = dateOnly(DateTime.now());
  final base = DateFormat(day.year == today.year ? 'EEEE d MMMM' : 'EEEE d MMMM yyyy').format(day);
  if (day == today) return 'Today · $base';
  if (day == addDays(today, 1)) return 'Tomorrow · $base';
  return base;
}

/// Day tile colours, light (everyone free) -> dark (most busy); see busyLevel.
/// Ink text on 0-2, white on 3 (8:1).
const busyShades = [Color(0xFFEDE5D6), Color(0xFFF3C8B6), Color(0xFFE08A6E), Color(0xFFB5432C)];
const _busyShadesDark = [Color(0xFF2E2A24), Color(0xFF5A3A2E), Color(0xFF8E4A38), Color(0xFFB5432C)];

/// Tile shade for a busy level that follows the dark theme (ink text stays readable on 0-2).
Color busyShade(int level) => (Palette.dark ? _busyShadesDark : busyShades)[level];
List<Color> get currentBusyShades => Palette.dark ? _busyShadesDark : busyShades;
Color get freeGreenText => Palette.dark ? const Color(0xFF6FCF97) : const Color(0xFF2F6E48); // "8 of 10 free" on white: 6:1, the tile green is only 4:1

/// Overlapping avatars, "+N" past [max].
class FaceStack extends StatelessWidget {
  final List<int> ids;
  final double size;
  final int max;
  const FaceStack(this.ids, {super.key, this.size = 30, this.max = 6});
  @override
  Widget build(BuildContext context) {
    final shown = ids.take(max).toList();
    final extra = ids.length - shown.length;
    final step = size * 0.62;
    final count = shown.length + (extra > 0 ? 1 : 0);
    if (count == 0) return const SizedBox.shrink();
    return Semantics(
      label: ids.map(Session.instance.nameOf).join(', '),
      excludeSemantics: true,
      child: SizedBox(
        width: size + step * (count - 1),
        height: size,
        child: Stack(children: [
          for (var i = 0; i < shown.length; i++) Positioned(left: i * step, child: Avatar(shown[i], size: size)),
          if (extra > 0)
            Positioned(
              left: shown.length * step,
              child: Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Palette.paperDeep,
                  shape: BoxShape.circle,
                  border: Border.all(color: Palette.ink, width: 1.5),
                ),
                child: Text('+$extra', style: TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w800)),
              ),
            ),
        ]),
      ),
    );
  }
}

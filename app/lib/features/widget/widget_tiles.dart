// The four picture widgets for the Android home screen: what each one shows
// (pure functions) and how it looks. WidgetService renders them to PNGs in a
// single pass outside the app's tree: no Theme, no MediaQuery, nothing async.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../calendar/calendar_items.dart';
import '../calendar/calendar_math.dart';
import '../calendar/free_finder.dart';
import '../calendar/holidays.dart';
import '../calendar/month_view.dart' show HolidayCorner;

const _amber = Color(0xFFF2A541);

/// The soonest event I own or am going to that isn't over. Never a busy block.
EventView? nextPlan(List<EventView> events, int me, DateTime now) {
  final mine = events
      .where((e) => !e.busy && (e.ownerId == me || e.rsvpOf(me) == 'going') && effectiveEnd(e).isAfter(now))
      .toList()
    ..sort((a, b) => effectiveStart(a).compareTo(effectiveStart(b)));
  return mine.firstOrNull;
}

/// "in 12 days", "tomorrow", "tonight 8 pm", "today 2:30 pm", "on now".
String countdown(EventView e, DateTime now) {
  final start = effectiveStart(e);
  final days = dayDiff(now, start);
  if (days > 1) return 'in $days days';
  if (days == 1) return 'tomorrow';
  if (e.allDay && days == 0) return 'today';
  if (!start.isAfter(now)) return 'on now';
  final time = DateFormat(start.minute == 0 ? 'h' : 'h:mm').format(start);
  return '${start.hour >= 17 ? 'tonight' : 'today'} $time ${start.hour < 12 ? 'am' : 'pm'}';
}

typedef MonthCell = ({int day, int level, bool today, bool? publicHoliday}); // null = no holiday

/// This month's days, shaded like the month view.
List<MonthCell> monthCells(List<User> crew, List<EventView> events, DateTime now) => [
      for (var d = DateTime(now.year, now.month); d.month == now.month; d = addDays(d, 1))
        (
          day: d.day,
          level: busyLevel(freeTonight(crew, events, d).length, crew.length),
          today: d.day == now.day,
          publicHoliday: holidayOn(d) == null ? null : isPublicHoliday(d),
        ),
    ];

/// Same rule as the server's on_this_day: this date in an earlier year, or an earlier month of this year.
bool isOnThisDay(String day, DateTime now) {
  final d = DateTime.parse(day);
  return d.day == now.day && d.isBefore(dateOnly(now)) && (d.month == now.month || d.year == now.year);
}

/// A photo from this day in the past, else the newest one. Videos are skipped.
Media? memoryPhoto(List<Media> media, DateTime now) {
  final photos = media.where((m) => m.kind == 'photo').toList()..sort((a, b) => b.day.compareTo(a.day));
  return photos.where((m) => isOnThisDay(m.day, now)).firstOrNull ?? photos.firstOrNull;
}

/// Rounded tile with the ink outline. Fixed size: the renderer gives no height limit.
class _Tile extends StatelessWidget {
  final Size size;
  final Color color;
  final EdgeInsets padding;
  final Widget child;
  const _Tile({required this.size, required this.color, this.padding = const EdgeInsets.all(16), required this.child});

  @override
  Widget build(BuildContext context) => DefaultTextStyle(
        style: GoogleFonts.figtree(fontSize: 13, fontWeight: FontWeight.w700, color: Palette.ink),
        child: Container(
          width: size.width,
          height: size.height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(26)),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: Palette.ink, width: 2),
          ),
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// One line that shrinks instead of overflowing.
Widget _fit(String text, TextStyle style) =>
    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(text, maxLines: 1, style: style));

/// Faces of everyone free this evening.
class FreeTonightTile extends StatelessWidget {
  static const size = Size(320, 160);
  final List<int> freeIds;
  final int total;
  final DateTime day;
  const FreeTonightTile({super.key, required this.freeIds, required this.total, required this.day});

  @override
  Widget build(BuildContext context) => _Tile(
        size: size,
        color: Palette.paper, // friends' colours need a neutral ground
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(DateFormat('EEE d MMM').format(day), maxLines: 1, overflow: TextOverflow.ellipsis)),
            const Icon(Icons.nightlight_round, size: 22, color: Palette.tomato),
          ]),
          const SizedBox(height: 8),
          _fit(freeIds.isEmpty ? 'Nobody’s free tonight' : '${freeIds.length} of $total free tonight',
              HuddleTheme.display(33)),
          const Spacer(),
          if (freeIds.isEmpty)
            const Text('Try another evening?', maxLines: 1, overflow: TextOverflow.ellipsis)
          else
            FaceStack(freeIds, size: 46, max: 8),
        ]),
      );
}

/// Countdown to my next plan and who's going.
class NextPlanTile extends StatelessWidget {
  static const size = Size(320, 160);
  final EventView? plan;
  final DateTime now;
  final Color color; // the event's colour
  const NextPlanTile({super.key, required this.plan, required this.now, required this.color});

  @override
  Widget build(BuildContext context) {
    final p = plan;
    return _Tile(
      size: size,
      color: Palette.ink,
      padding: EdgeInsets.zero,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(width: 16, color: p == null ? Palette.tomato : color),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 16, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p == null ? 'Nothing planned yet' : (p.title ?? 'Your plan'),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: HuddleTheme.display(22, color: Palette.paper)),
              const SizedBox(height: 6),
              _fit(p == null ? 'Make a plan?' : countdown(p, now), HuddleTheme.display(44, color: _amber)),
              const Spacer(),
              if (p != null)
                Row(children: [
                  FaceStack(busyIds(p).toList(), size: 32, max: 5),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(DateFormat('EEE d MMM').format(p.startsAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: const TextStyle(color: Palette.paper)),
                  ),
                ]),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// This month, each day darker the more of the crew are busy that evening.
class MiniMonthTile extends StatelessWidget {
  static const size = Size(320, 320);
  final DateTime month;
  final List<MonthCell> cells;
  const MiniMonthTile({super.key, required this.month, required this.cells});

  @override
  Widget build(BuildContext context) {
    final lead = DateTime(month.year, month.month).weekday - 1; // Monday first
    final weeks = ((lead + cells.length) / 7).ceil();
    return _Tile(
      size: size,
      color: Palette.paper,
      padding: const EdgeInsets.fromLTRB(13, 16, 13, 13),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: _fit(DateFormat('MMMM').format(month), HuddleTheme.display(26)),
        ),
        const SizedBox(height: 8),
        Row(children: [
          for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
            Expanded(
              child: Text(d,
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Palette.inkSoft)),
            ),
        ]),
        const SizedBox(height: 3),
        for (var w = 0; w < weeks; w++)
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = w * 7 - lead; i < w * 7 - lead + 7; i++)
                Expanded(child: i < 0 || i >= cells.length ? const SizedBox() : _cell(cells[i])),
            ]),
          ),
      ]),
    );
  }

  Widget _cell(MonthCell c) => Container(
        margin: const EdgeInsets.all(1.5),
        clipBehavior: Clip.antiAlias, // trims the holiday corner
        decoration: BoxDecoration(color: busyShades[c.level], borderRadius: BorderRadius.circular(9)),
        foregroundDecoration: c.today
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(9), border: Border.all(color: Palette.tomato, width: 2.5))
            : null,
        child: Stack(children: [
          Positioned(
            left: 6,
            bottom: 5,
            child: Text('${c.day}', style: HuddleTheme.display(16, color: c.level == 3 ? Colors.white : Palette.ink)),
          ),
          if (c.publicHoliday != null)
            Positioned(top: 0, right: 0, child: HolidayCorner(public: c.publicHoliday!, size: 20)),
        ]),
      );
}

/// A photo with an ink caption band, or a nudge to add the first one.
class MemoryTile extends StatelessWidget {
  static const size = Size(240, 240);
  final ui.Image? photo; // already decoded: Image.memory would still be loading in a one-pass render
  final String title, sub;
  const MemoryTile({super.key, required ui.Image this.photo, required this.title, required this.sub});
  const MemoryTile.empty({super.key})
      : photo = null,
        title = 'No photos yet',
        sub = 'Add one to a day and it’ll show up here.';

  @override
  Widget build(BuildContext context) {
    if (photo == null) {
      return _Tile(
        size: size,
        color: Palette.paper,
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.photo_camera_rounded, size: 44, color: Palette.tomato),
          const Spacer(),
          _fit(title, HuddleTheme.display(28)),
          const SizedBox(height: 6),
          Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.inkSoft)),
        ]),
      );
    }
    return _Tile(
      size: size,
      color: Palette.paperDeep,
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: RawImage(image: photo, fit: BoxFit.cover)),
        Container(
          color: Palette.ink,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 13),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _fit(title, HuddleTheme.display(24, color: _amber)),
            const SizedBox(height: 3),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.paper)),
          ]),
        ),
      ]),
    );
  }
}

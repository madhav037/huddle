// Pure date/layout logic for the calendar. No widgets; unit-tested.
import 'package:flutter/painting.dart';

import '../../core/models.dart';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
// Calendar arithmetic, not Duration(days: 1), so DST days stay at midnight.
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// Exclusive end of an all-day event, on a local midnight. Accepts both
/// next-midnight (what this app sends) and an inclusive 23:59 style end.
DateTime allDayEnd(EventView e) {
  final end = e.endsAt;
  return end == dateOnly(end) && end.isAfter(e.startsAt) ? end : addDays(end, 1);
}

DateTime effectiveStart(EventView e) => e.allDay ? dateOnly(e.startsAt) : e.startsAt;
DateTime effectiveEnd(EventView e) => e.allDay ? allDayEnd(e) : e.endsAt;

/// Half-open overlap of the event with [start, end).
bool overlaps(EventView e, DateTime start, DateTime end) =>
    effectiveStart(e).isBefore(end) && effectiveEnd(e).isAfter(start);

bool occursOn(EventView e, DateTime day) => overlaps(e, dateOnly(day), addDays(day, 1));

/// Members an event makes busy: the owner, plus attendees who said "going".
/// Busy blocks carry no attendees, so only the owner.
Set<int> busyIds(EventView e) => {
      e.ownerId,
      for (final a in e.attendees)
        if (a.rsvp == 'going') a.userId,
    };

/// Members with no event overlapping [start, end).
List<User> freeMembers(List<User> members, List<EventView> events, DateTime start, DateTime end) {
  final busy = <int>{
    for (final e in events)
      if (overlaps(e, start, end)) ...busyIds(e),
  };
  return members.where((m) => !busy.contains(m.id)).toList();
}

/// Members whose birthday (any year) falls on [day]. Feb 29 shows on Feb 28
/// in non-leap years.
List<User> birthdaysOn(List<User> members, DateTime day) {
  final leap = DateTime(day.year, 2, 29).month == 2;
  return members.where((m) {
    final b = m.birthday;
    if (b == null || b.length < 10) return false;
    final month = int.tryParse(b.substring(5, 7));
    var dom = int.tryParse(b.substring(8, 10));
    if (month == 2 && dom == 29 && !leap) dom = 28;
    return month == day.month && dom == day.day;
  }).toList();
}

/// The 42 days (6 weeks, Monday first) shown for [month].
DateTime gridStart(DateTime month) {
  final first = DateTime(month.year, month.month, 1);
  return addDays(first, -(first.weekday - 1));
}

/// One event placed in a person's day column.
class Slot {
  final EventView event;
  final double top;
  final double height;
  final int lane;
  final int lanes;
  const Slot(this.event, this.top, this.height, this.lane, this.lanes);
}

/// Places timed events in one column for [day]: clipped to the day, at least
/// [minHeight] tall, overlapping events split side by side into lanes.
List<Slot> layoutColumn(List<EventView> events, DateTime day, double hourHeight, {double minHeight = 24}) {
  final dayStart = dateOnly(day), dayEnd = addDays(day, 1);
  final items = events.where((e) => overlaps(e, dayStart, dayEnd)).map((e) {
    final s = e.startsAt.isBefore(dayStart) ? dayStart : e.startsAt;
    final en = e.endsAt.isAfter(dayEnd) ? dayEnd : e.endsAt;
    return (e, s, en);
  }).toList()
    ..sort((a, b) => a.$2.compareTo(b.$2));

  double y(DateTime t) => t.difference(dayStart).inMinutes * hourHeight / 60;
  final out = <Slot>[];
  var cluster = <(EventView, DateTime, DateTime, int)>[];
  var laneEnds = <DateTime>[];
  DateTime? clusterEnd;

  void flush() {
    for (final c in cluster) {
      final top = y(c.$2);
      final h = (y(c.$3) - top).clamp(minHeight, double.infinity);
      out.add(Slot(c.$1, top, h, c.$4, laneEnds.length));
    }
    cluster = [];
    laneEnds = [];
  }

  for (final (e, s, en) in items) {
    if (clusterEnd != null && !s.isBefore(clusterEnd)) flush();
    var lane = laneEnds.indexWhere((end) => !end.isAfter(s));
    if (lane == -1) {
      lane = laneEnds.length;
      laneEnds.add(en);
    } else {
      laneEnds[lane] = en;
    }
    cluster.add((e, s, en, lane));
    clusterEnd = clusterEnd == null || en.isAfter(clusterEnd) ? en : clusterEnd;
  }
  flush();
  return out;
}

/// Ink or white, whichever has more contrast on [bg] (WCAG luminance ratio).
Color onColor(Color bg) {
  const inkL = 0.0072; // luminance of Palette.ink
  final l = bg.computeLuminance();
  return (l + 0.05) / (inkL + 0.05) >= 1.05 / (l + 0.05) ? const Color(0xFF161412) : const Color(0xFFFFFFFF);
}

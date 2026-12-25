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

/// Repeating events share an id across occurrences: key by id + start.
String occurrenceKey(EventView e) => '${e.id}@${e.startsAt.millisecondsSinceEpoch}';

/// Union of several fetched windows, one entry per occurrence.
List<EventView> mergeOccurrences(Iterable<List<EventView>> lists) {
  final seen = <String>{};
  return [
    for (final l in lists)
      for (final e in l)
        if (seen.add(occurrenceKey(e))) e,
  ];
}

/// Whole days between two dates, immune to DST.
int dayDiff(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Last local day an event touches; an end exactly at midnight belongs to the day before.
DateTime lastDayOf(EventView e) {
  final first = dateOnly(effectiveStart(e));
  final last = dateOnly(effectiveEnd(e).subtract(const Duration(microseconds: 1)));
  return last.isBefore(first) ? first : last;
}

bool isMultiDay(EventView e) => lastDayOf(e) != dateOnly(effectiveStart(e));

enum CalView { month, week, threeDay, day, agenda }

DateTime periodStart(CalView v, DateTime d) => switch (v) {
      CalView.month => DateTime(d.year, d.month),
      CalView.week => addDays(dateOnly(d), -(d.weekday - 1)),
      _ => dateOnly(d),
    };

/// The period [n] steps away from the one containing [d].
DateTime shiftPeriod(CalView v, DateTime d, int n) {
  final s = periodStart(v, d);
  return switch (v) {
    CalView.month => DateTime(s.year, s.month + n),
    CalView.week => addDays(s, 7 * n),
    CalView.threeDay => addDays(s, 3 * n),
    CalView.day || CalView.agenda => addDays(s, n),
  };
}

int daysShown(CalView v) => switch (v) { CalView.week => 7, CalView.threeDay => 3, _ => 1 };

/// Days on screen for the period containing [d]: [from, to).
(DateTime, DateTime) periodRange(CalView v, DateTime d) {
  if (v == CalView.month) {
    final s = gridStart(d);
    return (s, addDays(s, 42));
  }
  final s = periodStart(v, d);
  return (s, addDays(s, daysShown(v)));
}

/// A span drawn across columns [startCol..endCol] of one week row, in [lane].
class Bar<T> {
  final T item;
  final int startCol, endCol, lane;
  final bool clippedStart, clippedEnd; // continues before/after this row
  const Bar(this.item, this.startCol, this.endCol, this.lane, this.clippedStart, this.clippedEnd);
}

/// Lays spans (item, first day, last day inclusive) into a row of [cols] days
/// from [rowStart]: earlier and longer spans get the upper lanes, so a trip
/// stays one continuous bar. Spans that don't fit in [maxLanes] are counted
/// per day in `hidden` (for "+N").
({List<Bar<T>> bars, List<int> hidden}) layoutBars<T>(
    List<(T, DateTime, DateTime)> spans, DateTime rowStart, int cols, int maxLanes) {
  final placed = <(int, int, int, T, bool, bool)>[]; // start, end, input index, item, clipped
  for (var i = 0; i < spans.length; i++) {
    final (item, first, last) = spans[i];
    final s = dayDiff(rowStart, first), e = dayDiff(rowStart, last);
    if (e < 0 || s >= cols) continue;
    placed.add((s.clamp(0, cols - 1), e.clamp(0, cols - 1), i, item, s < 0, e >= cols));
  }
  placed.sort((a, b) {
    if (a.$1 != b.$1) return a.$1 - b.$1;
    final span = (b.$2 - b.$1) - (a.$2 - a.$1);
    return span != 0 ? span : a.$3 - b.$3;
  });
  final used = List.generate(maxLanes, (_) => List.filled(cols, false));
  final hidden = List.filled(cols, 0);
  final bars = <Bar<T>>[];
  for (final (s, e, _, item, cs, ce) in placed) {
    final lane = List.generate(maxLanes, (l) => l)
        .firstWhere((l) => [for (var c = s; c <= e; c++) used[l][c]].every((u) => !u), orElse: () => -1);
    if (lane == -1) {
      for (var c = s; c <= e; c++) {
        hidden[c]++;
      }
      continue;
    }
    for (var c = s; c <= e; c++) {
      used[lane][c] = true;
    }
    bars.add(Bar(item, s, e, lane, cs, ce));
  }
  return (bars: bars, hidden: hidden);
}

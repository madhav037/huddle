import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/features/calendar/calendar_items.dart';
import 'package:huddle/features/calendar/calendar_math.dart';
import 'package:huddle/features/calendar/day_view.dart';
import 'package:huddle/features/calendar/holidays.dart';
import 'package:huddle/features/calendar/search_screen.dart';

EventView ev(int id, DateTime s, DateTime e, {bool allDay = false, bool busy = false, String? title, int owner = 1}) =>
    EventView(id: id, ownerId: owner, startsAt: s, endsAt: e, allDay: allDay, busy: busy, title: title);

void main() {
  group('periods', () {
    final thu = DateTime(2026, 12, 24);
    test('start of period', () {
      expect(periodStart(CalView.month, thu), DateTime(2026, 12, 1));
      expect(periodStart(CalView.week, thu), DateTime(2026, 12, 21));
      expect(periodStart(CalView.threeDay, DateTime(2026, 12, 24, 15)), thu);
    });
    test('shifting crosses months and years', () {
      expect(shiftPeriod(CalView.month, thu, 1), DateTime(2027, 1, 1));
      expect(shiftPeriod(CalView.month, DateTime(2026, 1, 31), -1), DateTime(2025, 12, 1));
      expect(shiftPeriod(CalView.week, thu, 2), DateTime(2027, 1, 4));
      expect(shiftPeriod(CalView.threeDay, thu, -1), DateTime(2026, 12, 21));
      expect(shiftPeriod(CalView.day, thu, 8), DateTime(2027, 1, 1));
    });
    test('ranges', () {
      expect(periodRange(CalView.month, thu), (DateTime(2026, 11, 30), DateTime(2027, 1, 11)));
      expect(periodRange(CalView.week, thu), (DateTime(2026, 12, 21), DateTime(2026, 12, 28)));
      expect(periodRange(CalView.day, thu), (thu, DateTime(2026, 12, 25)));
    });
  });

  group('layoutBars', () {
    final mon = DateTime(2026, 12, 21);
    (String, DateTime, DateTime) s(String n, int from, int to) => (n, DateTime(2026, 12, from), DateTime(2026, 12, to));

    test('a trip is one bar per week row, clipped at the row edges', () {
      final trip = [s('trip', 25, 30)];
      final w1 = layoutBars(trip, mon, 7, 3).bars.single;
      expect((w1.startCol, w1.endCol, w1.clippedStart, w1.clippedEnd), (4, 6, false, true));
      final w2 = layoutBars(trip, DateTime(2026, 12, 28), 7, 3).bars.single;
      expect((w2.startCol, w2.endCol, w2.clippedStart, w2.clippedEnd), (0, 2, true, false));
      expect(layoutBars(trip, DateTime(2027, 1, 4), 7, 3).bars, isEmpty);
    });

    test('longer spans take upper lanes; lanes are reused; overflow counts per day', () {
      final r = layoutBars([s('a', 22, 22), s('long', 22, 24), s('b', 22, 22), s('c', 22, 22), s('d', 23, 23)], mon, 7, 3);
      final lanes = {for (final b in r.bars) b.item: b.lane};
      expect(lanes, {'long': 0, 'a': 1, 'b': 2, 'd': 1});
      expect(r.hidden, [0, 1, 0, 0, 0, 0, 0]); // 'c' didn't fit on Tuesday
    });
  });

  test('repeats: occurrences with one id are kept, duplicates across windows merged', () {
    final a = ev(7, DateTime(2026, 12, 1, 19), DateTime(2026, 12, 1, 20));
    final b = ev(7, DateTime(2026, 12, 8, 19), DateTime(2026, 12, 8, 20));
    final spill = ev(9, DateTime(2026, 11, 30, 22), DateTime(2026, 12, 1, 2));
    expect(mergeOccurrences([[spill, a], [spill, b]]).length, 3);
  });

  test('lastDayOf: midnight end belongs to the previous day', () {
    expect(lastDayOf(ev(1, DateTime(2026, 12, 24, 20), DateTime(2026, 12, 25))), DateTime(2026, 12, 24));
    expect(lastDayOf(ev(1, DateTime(2026, 12, 24), DateTime(2026, 12, 27), allDay: true)), DateTime(2026, 12, 26));
    expect(isMultiDay(ev(1, DateTime(2026, 12, 24, 22), DateTime(2026, 12, 25, 1))), isTrue);
  });

  test('holidays', () {
    expect(holidayOn(DateTime(2026, 11, 8)), 'Diwali');
    expect(holidayOn(DateTime(2027, 1, 26)), 'Republic Day');
    expect(holidayOn(DateTime(2026, 12, 24)), isNull);
  });

  test('collectItems: holidays and birthdays first, then visible members\' events', () {
    const me = User(id: 1, username: 'a', displayName: 'A', color: '#E8553D', birthday: '1999-12-25');
    final items = collectItems([
      ev(1, DateTime(2026, 12, 25, 10), DateTime(2026, 12, 25, 11)),
      ev(2, DateTime(2026, 12, 25, 9), DateTime(2026, 12, 25, 10), owner: 2),
    ], [me], DateTime(2026, 12, 25), DateTime(2026, 12, 26));
    expect(items.map((s) => s.$1.runtimeType), [HolidayItem, BirthdayItem, EventItem]);
  });

  test('search matches title, place and notes, never busy blocks', () {
    final events = [
      ev(1, DateTime(2026, 12, 24), DateTime(2026, 12, 25), title: 'Pizza night'),
      EventView(
          id: 2, ownerId: 1, startsAt: DateTime(2026, 12, 24), endsAt: DateTime(2026, 12, 25), allDay: false, busy: false, title: 'x', location: 'Pizza Hut'),
      ev(3, DateTime(2026, 12, 24), DateTime(2026, 12, 25), busy: true),
    ];
    expect(searchEvents(events, 'pizza').map((e) => e.id), [1, 2]);
    expect(searchEvents(events, '  '), isEmpty);
  });

  test('fmtGap', () {
    DateTime t(int h, [int m = 0]) => DateTime(2026, 12, 24, 0, h * 60 + m);
    expect(fmtGap(t(19), t(22)), '7–10 pm');
    expect(fmtGap(t(11), t(14)), '11 am–2 pm');
    expect(fmtGap(t(19, 30), t(23)), '7:30–11 pm');
    expect(fmtGap(t(20), t(24)), '8 pm–12 am');
  });
}

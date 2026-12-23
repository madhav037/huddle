import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/features/calendar/calendar_math.dart';

EventView ev(int owner, DateTime s, DateTime e,
        {bool allDay = false, bool busy = false, List<Attendee> attendees = const []}) =>
    EventView(id: s.hashCode ^ owner, ownerId: owner, startsAt: s, endsAt: e, allDay: allDay, busy: busy, attendees: attendees);

User u(int id, {String? birthday}) => User(id: id, username: 'u$id', displayName: 'U$id', color: '#E8553D', birthday: birthday);

void main() {
  final day = DateTime(2026, 12, 24);
  final evening = (DateTime(2026, 12, 24, 18), DateTime(2026, 12, 24, 23));
  final crew = [u(1), u(2), u(3)];

  List<int> free(List<EventView> events) =>
      freeMembers(crew, events, evening.$1, evening.$2).map((m) => m.id).toList();

  group('freeMembers', () {
    test('overlapping event makes the owner busy', () {
      expect(free([ev(1, DateTime(2026, 12, 24, 20), DateTime(2026, 12, 24, 21))]), [2, 3]);
    });

    test('touching edges are not an overlap', () {
      expect(free([
        ev(1, DateTime(2026, 12, 24, 16), DateTime(2026, 12, 24, 18)),
        ev(2, DateTime(2026, 12, 24, 23), DateTime(2026, 12, 25, 1)),
      ]), [1, 2, 3]);
    });

    test('all-day event blocks the whole day, next-midnight or 23:59 end', () {
      expect(free([ev(1, day, DateTime(2026, 12, 25), allDay: true)]), [2, 3]);
      expect(free([ev(2, day, DateTime(2026, 12, 24, 23, 59), allDay: true)]), [1, 3]);
      expect(free([ev(3, DateTime(2026, 12, 23), DateTime(2026, 12, 24), allDay: true)]), [1, 2, 3]);
    });

    test('multi-day trip blocks its middle days', () {
      expect(free([ev(1, DateTime(2026, 12, 22), DateTime(2026, 12, 27), allDay: true)]), [2, 3]);
      expect(free([ev(2, DateTime(2026, 12, 23, 9), DateTime(2026, 12, 26, 9))]), [1, 3]);
    });

    test('going attendees are busy, maybe/pending are not, busy blocks count', () {
      expect(free([
        ev(1, DateTime(2026, 12, 24, 19), DateTime(2026, 12, 24, 22),
            attendees: const [Attendee(2, 'going'), Attendee(3, 'maybe')]),
      ]), [3]);
      expect(free([ev(3, DateTime(2026, 12, 24, 19), DateTime(2026, 12, 24, 20), busy: true)]), [1, 2]);
    });
  });

  test('occursOn uses local days', () {
    final trip = ev(1, DateTime(2026, 12, 30), DateTime(2027, 1, 2), allDay: true);
    expect(occursOn(trip, DateTime(2026, 12, 29)), isFalse);
    expect(occursOn(trip, DateTime(2027, 1, 1)), isTrue);
    expect(occursOn(trip, DateTime(2027, 1, 2)), isFalse);
  });

  test('birthdays repeat yearly, Feb 29 shows on Feb 28 in non-leap years', () {
    final people = [u(1, birthday: '1999-12-24'), u(2, birthday: '2000-02-29'), u(3)];
    expect(birthdaysOn(people, day).map((m) => m.id), [1]);
    expect(birthdaysOn(people, DateTime(2027, 2, 28)).map((m) => m.id), [2]);
    expect(birthdaysOn(people, DateTime(2028, 2, 28)), isEmpty);
    expect(birthdaysOn(people, DateTime(2028, 2, 29)).map((m) => m.id), [2]);
  });

  test('gridStart is the Monday on or before the 1st', () {
    expect(gridStart(DateTime(2026, 12, 15)), DateTime(2026, 11, 30));
    expect(gridStart(DateTime(2026, 6, 1)), DateTime(2026, 6, 1));
  });

  group('layoutColumn', () {
    test('clips to the day and enforces min height', () {
      final slots = layoutColumn([
        ev(1, DateTime(2026, 12, 23, 22), DateTime(2026, 12, 24, 2)),
        ev(1, DateTime(2026, 12, 24, 10), DateTime(2026, 12, 24, 10, 5)),
      ], day, 60);
      expect(slots[0].top, 0);
      expect(slots[0].height, 120);
      expect(slots[1].top, 600);
      expect(slots[1].height, 24);
    });

    test('overlapping events share lanes, later ones reuse freed lanes', () {
      final slots = layoutColumn([
        ev(1, DateTime(2026, 12, 24, 9), DateTime(2026, 12, 24, 11)),
        ev(1, DateTime(2026, 12, 24, 10), DateTime(2026, 12, 24, 12)),
        ev(1, DateTime(2026, 12, 24, 11), DateTime(2026, 12, 24, 13)),
        ev(1, DateTime(2026, 12, 24, 15), DateTime(2026, 12, 24, 16)),
      ], day, 60);
      expect(slots.map((s) => (s.lane, s.lanes)).toList(), [(0, 2), (1, 2), (0, 2), (0, 1)]);
    });
  });

  test('onColor picks the higher-contrast text', () {
    expect(onColor(const Color(0xFFF2A541)), const Color(0xFF161412));
    expect(onColor(const Color(0xFF2F6FDE)), const Color(0xFFFFFFFF));
  });
}

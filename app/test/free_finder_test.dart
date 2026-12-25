import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/features/calendar/free_finder.dart';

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

  test('freeTonight looks at 18:00–23:00', () {
    expect(freeTonight(crew, [ev(1, DateTime(2026, 12, 24, 22), DateTime(2026, 12, 24, 23, 30))], day).map((m) => m.id), [2, 3]);
    expect(freeTonight(crew, [ev(1, DateTime(2026, 12, 24, 9), DateTime(2026, 12, 24, 17))], day).length, 3);
  });

  test('freeLevel thresholds', () {
    expect([for (final f in [10, 8, 7, 6, 4, 3, 0]) freeLevel(f, 10)], [3, 3, 2, 2, 1, 0, 0]);
    expect(freeLevel(0, 0), 0);
    expect([for (final f in [10, 7, 4, 0]) busyLevel(f, 10)], [0, 1, 2, 3]);
    expect(busyLevel(0, 0), 0);
  });

  group('bestGap', () {
    test('everyone free all day: a 4h window starting at 19:00', () {
      final g = bestGap(crew, const [], day)!;
      expect((g.start, g.end, g.free.length), (DateTime(2026, 12, 24, 19), DateTime(2026, 12, 24, 23), 3));
    });

    test('picks the window that keeps the most people', () {
      final g = bestGap(crew, [
        ev(1, DateTime(2026, 12, 24, 9), DateTime(2026, 12, 24, 19)),
        ev(2, DateTime(2026, 12, 24, 22), DateTime(2026, 12, 25, 2)),
      ], day)!;
      expect((g.start, g.end, g.free.length), (DateTime(2026, 12, 24, 19), DateTime(2026, 12, 24, 22), 3));
    });

    test('null when nobody can meet', () {
      expect(bestGap(crew, [ev(1, day, DateTime(2026, 12, 25), allDay: true), ev(2, day, DateTime(2026, 12, 25), allDay: true)], day), isNull);
    });
  });
}

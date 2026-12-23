import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/features/events/plans_screen.dart';

EventView plan(int id, int owner, int day, {String kind = 'plan', bool busy = false, List<Attendee> att = const []}) =>
    EventView(
      id: id,
      ownerId: owner,
      startsAt: DateTime(2026, 12, day, 19),
      endsAt: DateTime(2026, 12, day, 22),
      allDay: false,
      busy: busy,
      kind: kind,
      attendees: att,
    );

void main() {
  test('groupPlans: pending invites, then mine/joined, then others; past, busy and plain events dropped', () {
    final g = groupPlans([
      plan(1, 2, 28),
      plan(2, 1, 27),
      plan(3, 2, 26, att: const [Attendee(1, 'pending')]),
      plan(4, 3, 25, kind: 'trip', att: const [Attendee(1, 'going')]),
      plan(5, 2, 20), // already over
      plan(6, 2, 26, busy: true),
      plan(7, 2, 26, kind: 'event'),
    ], 1, DateTime(2026, 12, 24));
    expect(g.pending.map((e) => e.id), [3]);
    expect(g.mine.map((e) => e.id), [4, 2]);
    expect(g.others.map((e) => e.id), [1]);
  });
}

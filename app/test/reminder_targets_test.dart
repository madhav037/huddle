import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/features/reminders/reminder_service.dart';

const me = 1;
EventView ev(int id, DateTime s,
        {int owner = me, bool busy = false, bool allDay = false, List<Attendee> att = const [], String? loc}) =>
    EventView(
        id: id,
        ownerId: owner,
        startsAt: s,
        endsAt: s.add(const Duration(hours: 1)),
        allDay: allDay,
        busy: busy,
        title: 'E$id',
        location: loc,
        attendees: att);

void main() {
  final now = DateTime(2026, 12, 25, 12);
  const lead = Duration(minutes: 30);

  test('own events and plans I am going to; not busy, declined or others', () {
    final t = reminderTargets([
      ev(1, DateTime(2026, 12, 25, 18), loc: 'Cafe'),
      ev(2, DateTime(2026, 12, 25, 19), owner: 2, att: const [Attendee(me, 'going')]),
      ev(3, DateTime(2026, 12, 25, 20), owner: 2, att: const [Attendee(me, 'maybe')]),
      ev(4, DateTime(2026, 12, 25, 21), owner: 2),
      ev(5, DateTime(2026, 12, 25, 22), busy: true),
    ], me, now, lead);
    expect(t.map((r) => r.title), ['E1', 'E2']);
    expect(t.first.at, DateTime(2026, 12, 25, 17, 30));
    expect(t.first.body, 'Starts at 18:00 · Cafe');
  });

  test('skips events imported from the phone calendar', () {
    final phone = EventView(
        id: 9, ownerId: me, startsAt: DateTime(2026, 12, 25, 18), endsAt: DateTime(2026, 12, 25, 19),
        allDay: false, busy: false, title: 'Dentist', source: 'device');
    expect(reminderTargets([phone], me, now, lead), isEmpty);
  });

  test('skips past reminder times and events beyond 14 days', () {
    final t = reminderTargets([
      ev(1, DateTime(2026, 12, 25, 12, 20)), // reminder would be 11:50, already gone
      ev(2, DateTime(2027, 1, 9, 13)), // 15 days out
      ev(3, DateTime(2026, 12, 24, 10)), // past
    ], me, now, lead);
    expect(t, isEmpty);
  });

  test('repeat occurrences share an id but get separate reminders; duplicates collapse', () {
    final a = DateTime(2026, 12, 26, 9), b = DateTime(2026, 12, 27, 9);
    final t = reminderTargets([ev(7, a), ev(7, b), ev(7, b)], me, now, lead);
    expect(t.length, 2);
    expect(t[0].id, isNot(t[1].id));
  });

  test('all-day fires at 9:00 (day before for the 1-day option)', () {
    final e = ev(1, DateTime(2026, 12, 27), allDay: true);
    expect(reminderTargets([e], me, now, lead).single.at, DateTime(2026, 12, 27, 9));
    expect(reminderTargets([e], me, now, const Duration(days: 1)).single.at, DateTime(2026, 12, 26, 9));
  });

  test('keeps only the soonest 64', () {
    final many = [for (var i = 0; i < 100; i++) ev(i, now.add(Duration(hours: 2 + i)))];
    final t = reminderTargets(many.reversed.toList(), me, now, lead);
    expect(t.length, 64);
    expect(t.first.title, 'E0');
    expect(t.last.title, 'E63');
  });
}

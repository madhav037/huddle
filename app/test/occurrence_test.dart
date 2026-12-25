import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/features/events/event_detail_screen.dart';
import 'package:huddle/features/events/event_editor_screen.dart';

void main() {
  test('tapped slot time becomes a one-hour start; plain days keep 19–21', () {
    expect(initialSlot(DateTime(2026, 12, 24, 14, 30)), (DateTime(2026, 12, 24, 14, 30), DateTime(2026, 12, 24, 15, 30)));
    expect(initialSlot(DateTime(2026, 12, 24, 23, 30)).$2, DateTime(2026, 12, 25, 0, 30));
    expect(initialSlot(DateTime(2026, 12, 24)), (DateTime(2026, 12, 24, 19), DateTime(2026, 12, 24, 21)));
    expect(initialSlot(null, DateTime(2026, 12, 24, 10, 15)), (DateTime(2026, 12, 24, 19), DateTime(2026, 12, 24, 21)));
  });

  final series = EventView(
    id: 1, ownerId: 1, startsAt: DateTime(2026, 12, 3, 18), endsAt: DateTime(2026, 12, 3, 19),
    allDay: false, busy: false, title: 'Gym', repeat: const Repeat('weekly'),
  );

  test('detail header shows the tapped occurrence of a repeating event', () {
    expect(occurrenceText(series, DateTime(2026, 12, 24, 18), DateTime(2026, 12, 24, 19)), 'Thu 24 Dec · 18:00–19:00');
    expect(occurrenceText(series, DateTime(2026, 12, 24, 18), null), 'Thu 24 Dec · 18:00–19:00');
    expect(occurrenceText(series, null, null), 'Thu 3 Dec · 18:00–19:00');
  });

  test('repeat line', () {
    expect(repeatText(const Repeat('weekly')), 'Repeats every week');
    expect(repeatText(const Repeat('monthly', interval: 2, until: '2027-03-03')), 'Repeats every 2 months until 3 Mar 2027');
  });
}

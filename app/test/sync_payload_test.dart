import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/features/sync/sync_service.dart';

Event ev({
  String id = 'e1',
  String title = 'Dentist',
  required DateTime start,
  required DateTime end,
  bool allDay = false,
  bool recurring = false,
  String? location,
  EventStatus status = EventStatus.confirmed,
}) =>
    Event(
      eventId: id,
      instanceId: id,
      calendarId: 'c1',
      title: title,
      location: location,
      startDate: start,
      endDate: end,
      isAllDay: allDay,
      availability: EventAvailability.busy,
      status: status,
      isRecurring: recurring,
    );

void main() {
  test('timed event maps to UTC ISO strings', () {
    final s = DateTime(2026, 12, 24, 10);
    final p = eventPayload(ev(start: s, end: DateTime(2026, 12, 24, 11), location: '  Clinic '));
    expect(p, {
      'external_id': 'e1',
      'title': 'Dentist',
      'starts_at': s.toUtc().toIso8601String(),
      'ends_at': DateTime(2026, 12, 24, 11).toUtc().toIso8601String(),
      'all_day': false,
      'location': 'Clinic',
    });
  });

  test('all-day keeps the calendar day and gets at least one day', () {
    final p = eventPayload(ev(start: DateTime(2026, 12, 25, 0), end: DateTime(2026, 12, 25, 0), allDay: true));
    expect(p['all_day'], isTrue);
    expect(p['starts_at'], DateTime(2026, 12, 25).toUtc().toIso8601String());
    expect(p['ends_at'], DateTime(2026, 12, 26).toUtc().toIso8601String());
  });

  test('missing end (end <= start) becomes one hour', () {
    final s = DateTime(2026, 12, 24, 9);
    final p = eventPayload(ev(start: s, end: s, title: ' ', location: ''));
    expect(p['ends_at'], s.add(const Duration(hours: 1)).toUtc().toIso8601String());
    expect(p['title'], 'Busy');
    expect(p['location'], isNull);
  });

  test('recurring instances get distinct ids; duplicates and cancelled dropped', () {
    final a = DateTime(2026, 12, 21, 8), b = DateTime(2026, 12, 28, 8);
    final out = syncPayload([
      ev(id: 'r', start: a, end: a.add(const Duration(hours: 1)), recurring: true),
      ev(id: 'r', start: b, end: b.add(const Duration(hours: 1)), recurring: true),
      ev(id: 'r', start: b, end: b.add(const Duration(hours: 1)), recurring: true),
      ev(id: 'x', start: a, end: b, status: EventStatus.canceled),
    ]);
    expect(out.map((e) => e['external_id']), ['r@${a.toUtc().millisecondsSinceEpoch}', 'r@${b.toUtc().millisecondsSinceEpoch}']);
  });
}

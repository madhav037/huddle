import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/features/events/event_editor_screen.dart';

void main() {
  final day = DateTime(2026, 12, 24);
  const seven = TimeOfDay(hour: 19, minute: 0), nine = TimeOfDay(hour: 21, minute: 0);

  (dynamic, String?) build({
    String title = 'Pizza',
    DateTime? endDay,
    TimeOfDay start = seven,
    TimeOfDay end = nine,
    bool allDay = false,
    String kind = 'plan',
    String visibility = 'everyone',
    Set<int> lists = const {4},
    Set<int> attendees = const {1, 3, 2},
  }) =>
      buildDraft(
        title: title,
        location: '  ',
        startDay: day,
        endDay: endDay ?? day,
        startTime: start,
        endTime: end,
        allDay: allDay,
        kind: kind,
        visibility: visibility,
        listIds: lists,
        attendeeIds: attendees,
        myId: 1,
      );

  test('timed plan: invitees without me, sorted; lists cleared unless "lists"', () {
    final json = build().$1.toJson() as Map<String, dynamic>;
    expect(json['starts_at'], DateTime(2026, 12, 24, 19).toUtc().toIso8601String());
    expect(json['ends_at'], DateTime(2026, 12, 24, 21).toUtc().toIso8601String());
    expect(json['attendee_ids'], [2, 3]);
    expect(json['list_ids'], isEmpty);
    expect(json['location'], isNull);
  });

  test('all-day trip ends at midnight after the last day', () {
    final d = build(allDay: true, kind: 'trip', endDay: DateTime(2026, 12, 27)).$1;
    expect(d.startsAt, DateTime(2026, 12, 24));
    expect(d.endsAt, DateTime(2026, 12, 28));
  });

  test('plain events drop invitees; lists kept for "lists"', () {
    final json = build(kind: 'event', visibility: 'lists').$1.toJson() as Map<String, dynamic>;
    expect(json['attendee_ids'], isEmpty);
    expect(json['list_ids'], [4]);
  });

  test('validation', () {
    expect(build(title: ' ').$2, isNotNull);
    expect(build(start: nine, end: seven).$2, isNotNull);
    expect(build(visibility: 'lists', lists: {}).$2, isNotNull);
    expect(build(start: seven, end: seven, endDay: DateTime(2026, 12, 25)).$2, isNull);
  });
}

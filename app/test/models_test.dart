import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/models.dart';

void main() {
  test('busy block parses with no details', () {
    final e = EventView.fromJson({
      'id': 1, 'owner_id': 2, 'starts_at': '2026-12-24T10:00:00.000Z',
      'ends_at': '2026-12-24T11:00:00.000Z', 'all_day': false, 'busy': true,
    });
    expect(e.busy, isTrue);
    expect(e.title, isNull);
    expect(e.attendees, isEmpty);
  });

  test('colour hex round-trips', () {
    expect(toHex(parseHex('#E8553D')), '#E8553D');
    expect(dayKey(DateTime(2026, 3, 7)), '2026-03-07');
  });
}

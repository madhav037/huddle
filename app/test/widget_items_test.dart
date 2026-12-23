import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/core/theme.dart';
import 'package:huddle/features/widget/widget_service.dart';

EventView ev(int id, DateTime s, DateTime e, {bool busy = false, String? title, String? color}) =>
    EventView(id: id, ownerId: 7, startsAt: s, endsAt: e, allDay: false, busy: busy, title: title, color: color);

void main() {
  final now = DateTime(2026, 12, 24, 12);
  Color owner(int _) => const Color(0xFF2F6FDE);

  test('drops ended events, sorts by start, hides busy details', () {
    final items = widgetItems([
      ev(1, DateTime(2026, 12, 24, 18), DateTime(2026, 12, 24, 19), title: 'Dinner'),
      ev(2, DateTime(2026, 12, 24, 8), DateTime(2026, 12, 24, 9), title: 'Past'),
      ev(3, DateTime(2026, 12, 24, 11), DateTime(2026, 12, 24, 13), busy: true, title: 'secret'),
    ], now, owner);
    expect(items.map((i) => i['title']), ['Busy', 'Dinner']);
    expect(items[0]['color'], Palette.busy.toARGB32());
    expect(items[1]['color'], 0xFF2F6FDE);
    expect(items[1]['time'], '18:00');
  });

  test('event colour override wins and limit applies', () {
    final many = [for (var i = 0; i < 12; i++) ev(i, now.add(Duration(hours: i + 1)), now.add(Duration(hours: i + 2)), title: 'e$i', color: '#E8553D')];
    final items = widgetItems(many, now, owner);
    expect(items.length, 8);
    expect(items.first['color'], 0xFFE8553D);
  });
}

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/core/session.dart';
import 'package:huddle/features/calendar/month_view.dart' show HolidayCorner;
import 'package:huddle/features/widget/widget_tiles.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final now = DateTime(2026, 12, 24, 12);
  final crew = [
    for (var i = 1; i <= 12; i++) User(id: i, username: 'u$i', displayName: 'Friend $i', color: '#2F6FDE'),
  ];
  EventView ev(DateTime s, DateTime e,
          {int owner = 1, bool busy = false, bool allDay = false, String? title = 'Udaipur', List<Attendee> who = const []}) =>
      EventView(id: 1, ownerId: owner, startsAt: s, endsAt: e, allDay: allDay, busy: busy, title: title, attendees: who);
  EventView at(DateTime s, {bool allDay = false}) => ev(s, s.add(const Duration(hours: 2)), allDay: allDay);
  Media photo(int id, String day, {String kind = 'photo'}) =>
      Media(id: id, userId: 1, day: day, kind: kind, url: 'x', createdAt: now);

  setUp(() {
    Session.instance.user = crew.first;
    Session.instance.members = crew;
  });

  test('next plan: mine or going, never busy, declined, pending or over', () {
    final d = DateTime(2026, 12, 26, 18), end = DateTime(2026, 12, 26, 20);
    final going = ev(DateTime(2026, 12, 28), DateTime(2026, 12, 29), owner: 2, who: const [Attendee(1, 'going')]);
    expect(
      nextPlan([
        ev(d, end, owner: 2),
        ev(d, end, owner: 2, busy: true),
        ev(d, end, owner: 2, who: const [Attendee(1, 'pending')]),
        ev(d, end, owner: 2, who: const [Attendee(1, 'declined')]),
        ev(DateTime(2026, 12, 24, 8), DateTime(2026, 12, 24, 9)),
        at(DateTime(2027, 1, 5)),
        going,
      ], 1, now),
      same(going),
    );
    expect(nextPlan([], 1, now), isNull);
  });

  test('countdown', () {
    expect(countdown(at(DateTime(2027, 1, 5, 9)), now), 'in 12 days');
    expect(countdown(at(DateTime(2026, 12, 25, 0, 30)), now), 'tomorrow');
    expect(countdown(at(DateTime(2026, 12, 24, 20)), now), 'tonight 8 pm');
    expect(countdown(at(DateTime(2026, 12, 24, 14, 30)), now), 'today 2:30 pm');
    expect(countdown(at(DateTime(2026, 12, 24, 11)), now), 'on now');
    expect(countdown(at(DateTime(2026, 12, 24), allDay: true), now), 'today');
    expect(countdown(at(DateTime(2026, 12, 23), allDay: true), now), 'on now');
  });

  test('month cells: shade, today, holidays', () {
    final cells = monthCells(crew.take(1).toList(), [at(DateTime(2026, 12, 10, 19))], now);
    expect(cells.length, 31);
    expect((cells[9].level, cells[10].level), (3, 0));
    expect(cells.where((c) => c.today).single.day, 24);
    expect(cells[24].publicHoliday, isTrue); // Christmas
    expect(cells[23].publicHoliday, isNull);
  });

  test('memory: this day in the past first, else the newest photo, no videos', () {
    final media = [photo(1, '2026-12-20'), photo(2, '2026-11-24'), photo(3, '2025-12-24'), photo(4, '2025-11-24')];
    expect(memoryPhoto(media, now)!.id, 2);
    expect(memoryPhoto([media[3], media[0]], now)!.id, 1);
    expect(memoryPhoto([photo(5, '2025-12-24', kind: 'video')], now), isNull);
    expect(isOnThisDay('2026-12-24', now), isFalse); // today isn't a memory
  });

  // As WidgetService renders them: nothing above but a Directionality, in a Column.
  Future<void> pump(WidgetTester tester, Widget tile) async {
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Column(children: [tile])));
    expect(tester.takeException(), isNull);
  }

  testWidgets('free tonight', (tester) async {
    await pump(tester, FreeTonightTile(freeIds: [for (final m in crew) m.id], total: 12, day: now));
    expect(find.text('12 of 12 free tonight'), findsOneWidget);
    expect(find.text('+4'), findsOneWidget);
    await pump(tester, FreeTonightTile(freeIds: const [], total: 12, day: now));
    expect(find.text('Nobody’s free tonight'), findsOneWidget);
  });

  testWidgets('next plan', (tester) async {
    final trip = ev(DateTime(2027, 1, 5), DateTime(2027, 1, 9),
        title: 'Udaipur with a very long name that cannot fit', who: [for (final m in crew.skip(1)) Attendee(m.id, 'going')]);
    await pump(tester, NextPlanTile(plan: trip, now: now, color: Colors.blue));
    expect(find.text('in 12 days'), findsOneWidget);
    await pump(tester, NextPlanTile(plan: null, now: now, color: Colors.blue));
    expect(find.text('Make a plan?'), findsOneWidget);
  });

  testWidgets('mini month, in a six-week month too', (tester) async {
    await pump(tester, MiniMonthTile(month: now, cells: monthCells(crew, const [], now)));
    expect(find.text('31'), findsOneWidget);
    expect(find.byType(HolidayCorner), findsOneWidget);
    final aug = DateTime(2026, 8, 1); // starts on a Saturday
    await pump(tester, MiniMonthTile(month: aug, cells: monthCells(crew, const [], aug)));
    expect(find.text('31'), findsOneWidget);
  });

  testWidgets('memory', (tester) async {
    final ui.Image image = (await tester.runAsync(() => createTestImage(width: 40, height: 30)))!;
    await pump(tester, MemoryTile(photo: image, title: '11 months ago', sub: '24 Jan 2026 · A long caption that goes on'));
    expect(find.text('11 months ago'), findsOneWidget);
    await pump(tester, const MemoryTile.empty());
    expect(find.text('No photos yet'), findsOneWidget);
  });
}

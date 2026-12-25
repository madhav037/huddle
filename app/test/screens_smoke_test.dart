// Pumps the screens with fake data to catch layout overflows and exceptions.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/core/session.dart';
import 'package:huddle/features/auth/login_screen.dart';
import 'package:huddle/features/calendar/calendar_screen.dart';
import 'package:huddle/features/calendar/agenda_view.dart';
import 'package:huddle/features/calendar/calendar_items.dart';
import 'package:huddle/features/calendar/calendar_math.dart';
import 'package:huddle/features/calendar/day_view.dart';
import 'package:huddle/features/calendar/week_lanes_view.dart';
import 'package:intl/intl.dart';
import 'package:huddle/features/calendar/month_view.dart';
import 'package:huddle/features/calendar/time_grid_view.dart';
import 'package:huddle/features/events/event_editor_screen.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  const me = User(id: 1, username: 'me', displayName: 'Madhu', color: '#E8553D', birthday: '2000-12-24');
  final crew = [
    me,
    for (var i = 2; i <= 9; i++) User(id: i, username: 'u$i', displayName: 'Friend $i', color: '#2F6FDE', statusText: 'free tonight'),
  ];
  final day = DateTime(2026, 12, 24);
  final events = [
    EventView(id: 1, ownerId: 1, startsAt: DateTime(2026, 12, 24, 18), endsAt: DateTime(2026, 12, 24, 21), allDay: false, busy: false, title: 'Dinner with a very long name that wraps'),
    EventView(id: 2, ownerId: 2, startsAt: DateTime(2026, 12, 24, 19), endsAt: DateTime(2026, 12, 24, 20), allDay: false, busy: true),
    EventView(id: 3, ownerId: 1, startsAt: DateTime(2026, 12, 24, 19), endsAt: DateTime(2026, 12, 24, 19, 15), allDay: false, busy: false, title: 'Call'),
    EventView(id: 4, ownerId: 3, startsAt: DateTime(2026, 12, 23), endsAt: DateTime(2026, 12, 27), allDay: true, busy: false, title: 'Goa', kind: 'trip'),
    EventView(id: 6, ownerId: 5, startsAt: DateTime(2026, 12, 22, 22), endsAt: DateTime(2026, 12, 23, 1), allDay: false, busy: false, title: 'Late party'),
    EventView(id: 5, ownerId: 4, startsAt: DateTime(2026, 12, 24), endsAt: DateTime(2026, 12, 25), allDay: true, busy: true),
  ];

  setUp(() {
    Session.instance.user = me;
    Session.instance.members = crew;
  });

  Future<void> pump(WidgetTester tester, Widget w) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: w));
    await tester.pump(const Duration(seconds: 6)); // past the "waking" timer
  }

  Future<void> noop() async {}

  testWidgets('day view: columns, all-day row, birthdays, best-gap banner, other times', (tester) async {
    final dayEvents = events.where((e) => occursOn(e, day)).toList();
    await pump(tester, Scaffold(
      body: DayPersonPage(
        day: day, events: dayEvents, spans: collectItems(dayEvents, crew, day, addDays(day, 1), everyone: true),
        people: crew, crew: crew, onOpen: (_) {}, onNewAt: (_) {}, onPlan: (_) {}, onRefresh: noop),
    ));
    expect(find.text('Busy'), findsNWidgets(2));
    expect(find.text('Goa'), findsOneWidget);
    expect(find.text('Madhu’s birthday'), findsOneWidget);
    // 3 and 4 are out all day; before 18:00 the other 7 share 2–6 pm.
    expect(find.text('2–6 pm works for 7'), findsOneWidget);
    await tester.tap(find.text('Other times'));
    await tester.pumpAndSettle();
    // 18:00–23:00: me (dinner) and 2 (busy) are out, 3 (trip) and 4 (all-day busy) too.
    Finder inSheet(String t) => find.descendant(of: find.byType(BottomSheet), matching: find.text(t));
    expect(inSheet('Friend 5'), findsOneWidget);
    for (final busy in ['Madhu (you)', 'Friend 2', 'Friend 3', 'Friend 4']) {
      expect(inSheet(busy), findsNothing);
    }
  });

  testWidgets('calendar, editor and login render', (tester) async {
    await pump(tester, const CalendarScreen());
    expect(find.text('Everyone'), findsOneWidget);
    await pump(tester, EventEditorScreen(initialDay: day, kind: 'plan'));
    expect(find.text('Repeats'), findsOneWidget);
    await tester.scrollUntilVisible(find.text("Who's in?"), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text("Who's in?"), findsOneWidget);
    await pump(tester, const LoginScreen());
    expect(find.text('Ask your admin for an account.'), findsOneWidget);
  });

  testWidgets('every calendar view renders (API down -> error strip)', (tester) async {
    for (final v in CalView.values) {
      SharedPreferences.setMockInitialValues({'calendar_view': v.name});
      await pump(tester, CalendarScreen(key: ValueKey(v))); // fresh State, so the stored view is read
      await tester.pump();
      final type = switch (v) {
        CalView.month => MonthPage,
        CalView.week => WeekLanesPage,
        CalView.day => DayPersonPage,
        CalView.agenda => AgendaView,
        CalView.threeDay => TimeGridPage,
      };
      expect(find.byType(type), findsOneWidget, reason: v.name);
    }
  });

  testWidgets('Today returns to the current month after swiping', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pump(tester, const CalendarScreen());
    final now = DateTime.now();
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<MonthPage>(find.byType(MonthPage)).month, isNot(DateTime(now.year, now.month)));
    await tester.tap(find.byTooltip('Today'));
    await tester.pumpAndSettle();
    expect(tester.widget<MonthPage>(find.byType(MonthPage)).month, DateTime(now.year, now.month));
    // The selected day's card starts on screen, not below the fold.
    expect(tester.getTopLeft(find.text(DateFormat('EEE d MMM').format(now))).dy, lessThan(700));
  });

  testWidgets('month card, week lanes and 3-day grid draw their items', (tester) async {
    final (mf, mt) = periodRange(CalView.month, day);
    await pump(tester, Scaffold(
      body: MonthPage(
        month: DateTime(2026, 12), events: events, spans: collectItems(events, crew, mf, mt, everyone: true), crew: crew,
        selected: day, onSelect: (_) {}, onOpen: (_) {}, onPlan: (_) {}, onRefresh: noop),
    ));
    expect(find.text('5 of 9 free tonight'), findsOneWidget);
    expect(find.text('Goa'), findsOneWidget);
    expect(find.text('Friend 2 is busy'), findsOneWidget);
    expect(find.text('Plan something tonight'), findsOneWidget);

    final mon = DateTime(2026, 12, 21);
    final weekEvents = events.where((e) => overlaps(e, mon, addDays(mon, 7))).toList();
    await pump(tester, Scaffold(
      body: WeekLanesPage(
        start: mon, events: weekEvents, spans: collectItems(weekEvents, crew, mon, addDays(mon, 7), everyone: true),
        people: crew, crew: crew, onOpen: (_) {}, onNew: (_) {}, onOpenDay: (_) {}, onRefresh: noop),
    ));
    expect(find.text('Goa'), findsOneWidget); // one bar across the trip's days
    expect(find.text('Late party'), findsOneWidget);
    expect(find.text('Christmas'), findsOneWidget);

    for (final days in [7, 3]) {
      final from = days == 7 ? mon : day;
      await pump(tester, Scaffold(
        body: TimeGridPage(
          start: from, days: days, spans: collectItems(events, crew, from, addDays(from, days)),
          onOpen: (_) {}, onNewAt: (_) {}, onOpenDay: (_) {}, onRefresh: noop),
      ));
      expect(find.text('Goa'), findsOneWidget, reason: '$days days');
      if (days == 7) expect(find.textContaining('Late party'), findsNWidgets(2)); // in the grid on both days, not on top
    }
  });
}

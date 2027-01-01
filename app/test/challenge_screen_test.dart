import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:huddle/core/models.dart' show User;
import 'package:huddle/core/session.dart';
import 'package:huddle/features/calendar/calendar_math.dart';
import 'package:huddle/features/challenges/challenge_model.dart';
import 'package:huddle/features/challenges/challenge_screen.dart';

final _today = dateOnly(DateTime.now());

Future<void> _show(WidgetTester tester, {bool check = true, List<Map> spots = const [], List<Map> checkins = const []}) async {
  final body = {
    'id': 1, 'owner_id': 1, 'title': 'Gym', 'goal_per_week': 3, 'my_status': 'owner', 'location_check': check,
    'start_day': dayKey(addDays(_today, -7)), 'end_day': dayKey(addDays(_today, 7)),
    'photos': [], 'spots': spots, 'checkins': checkins,
  };
  await http.runWithClient(() async {
    await tester.pumpWidget(const MaterialApp(home: ChallengeScreen(1)));
    await tester.pumpAndSettle();
  }, () => MockClient((_) async => http.Response(jsonEncode(body), 200)));
}

Map _spot(DateTime from) => {'user_id': 1, 'name': 'Cult', 'lat': 12.9, 'lng': 77.5, 'active_from': dayKey(from)};
Map _done(int daysAgo, bool verified) => {'user_id': 1, 'day': dayKey(addDays(_today, -daysAgo)), 'minutes': null, 'verified': verified};
bool _enabled(WidgetTester t, String label) =>
    t.widget<ButtonStyleButton>(find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>()).first).enabled;

void main() {
  setUp(() => Session.instance.user = const User(id: 1, username: 'me', displayName: 'Me', color: '#2F6FDE'));
  tearDown(() => Session.instance.user = null);

  testWidgets('without the location check nothing changes', (tester) async {
    await _show(tester, check: false, checkins: [_done(1, false)]);
    expect(find.text('I did it today'), findsOneWidget);
    expect(find.text('Other day'), findsOneWidget);
    expect(find.textContaining('location-checked'), findsNothing);
  });

  testWidgets('with it: save a spot first, then check in there, today only', (tester) async {
    await _show(tester);
    expect(find.text("I'm there, save my spot"), findsOneWidget);
    expect(find.text('Other day'), findsNothing);
  });

  testWidgets('with a spot: check in there; a changed spot waits', (tester) async {
    await _show(tester, spots: [_spot(_today)], checkins: [_done(1, true), _done(2, false)]);
    expect(_enabled(tester, "I'm at Cult"), true);
    expect(find.text('1 not location-checked (faded)'), findsOneWidget);
  });

  testWidgets('a spot changed today waits until tomorrow', (tester) async {
    await _show(tester, spots: [_spot(addDays(_today, 1))]);
    expect(_enabled(tester, "I'm at Cult"), false);
    expect(find.text('Your new spot counts from tomorrow.'), findsOneWidget);
  });

  testWidgets('today is done once verified; an unverified today can still be verified', (tester) async {
    await _show(tester, spots: [_spot(_today)], checkins: [_done(0, true)]);
    expect(_enabled(tester, 'Checked in today'), false);
    await tester.pumpWidget(const SizedBox());
    await _show(tester, spots: [_spot(_today)], checkins: [_done(0, false)]);
    expect(_enabled(tester, "I'm at Cult"), true);
  });
}

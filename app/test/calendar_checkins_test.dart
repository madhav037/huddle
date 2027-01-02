import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:huddle/core/models.dart' show User;
import 'package:huddle/core/session.dart';
import 'package:huddle/features/calendar/calendar_items.dart';
import 'package:huddle/features/calendar/calendar_screen.dart';
import 'package:huddle/features/challenges/challenge_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    Session.instance.user = const User(id: 1, username: 'me', displayName: 'Me', color: '#2F6FDE');
    myChallengeDays.value = const [];
  });
  tearDown(() {
    Session.instance.user = null;
    myChallengeDays.value = const [];
  });

  for (final view in ['month', 'agenda']) {
    testWidgets('$view: ticks missed at start come back on refresh and on resume', (tester) async {
      SharedPreferences.setMockInitialValues({'calendar_view': view});
      var awake = false;
      var title = 'Gym';
      final today = dayKey(DateTime.now());
      Future<http.Response> server(http.Request r) async {
        if (r.url.path == '/challenges/days') {
          if (!awake) return http.Response('{"error":"asleep"}', 503);
          return http.Response(jsonEncode([{'challenge_id': 1, 'title': title, 'emoji': null, 'day': today, 'unverified': false}]), 200);
        }
        return http.Response('{"error":"down"}', 503); // events don't matter here
      }

      await http.runWithClient(() async {
        await tester.pumpWidget(const MaterialApp(home: CalendarScreen()));
        await tester.pumpAndSettle();
        expect(myChallengeDays.value, isEmpty);

        awake = true;
        final pull = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator).first).onRefresh();
        await tester.pumpAndSettle();
        await pull;
        expect(find.textContaining('Gym'), findsWidgets);

        title = 'Run';
        for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
            AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
        await tester.pumpAndSettle();
        expect(find.textContaining('Run'), findsWidgets);

        awake = false; // a failed reload keeps what was there
        tester.widget<RefreshIndicator>(find.byType(RefreshIndicator).first).onRefresh();
        await tester.pumpAndSettle();
        expect(find.textContaining('Run'), findsWidgets);
      }, () => MockClient(server));
    });
  }

  testWidgets('a day that was not location-checked has no tick', (tester) async {
    final day = DateTime(2027, 1, 5);
    Map<String, dynamic> j(bool u) => {'challenge_id': 1, 'title': 'Gym', 'emoji': null, 'day': '2027-01-05', 'unverified': u};
    final ok = ChallengeItem(ChallengeDay.fromJson(j(false))), not = ChallengeItem(ChallengeDay.fromJson(j(true)));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Column(children: [ItemBar(ok), ItemBar(not), ItemTile(ok, day: day), ItemTile(not, day: day)])),
    ));
    expect(find.text('🎯 Gym ✓'), findsOneWidget);
    expect(find.text('You checked in'), findsOneWidget);
    expect(find.text('You checked in, not location-checked'), findsOneWidget);
    expect(find.byIcon(Icons.location_off_outlined), findsNWidgets(2));
  });
}

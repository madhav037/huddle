import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:huddle/app_shell.dart';
import 'package:huddle/core/session.dart';
import 'package:huddle/features/bets/bet_model.dart';
import 'package:huddle/features/bets/bets_screen.dart';
import 'package:huddle/features/bets/new_bet_sheet.dart';
import 'package:huddle/features/calendar/calendar_math.dart';
import 'package:huddle/features/challenges/challenge_model.dart';
import 'package:huddle/features/challenges/challenge_screen.dart';
import 'package:huddle/features/friends/crew_screen.dart';
import 'package:huddle/features/friends/groups.dart';

import 'bet_fixtures.dart';

Map<String, dynamic> challengeJson({required int endsIn, List<int> members = const [2], List<int> pending = const [4]}) {
  final today = dateOnly(DateTime.now());
  return {
    'id': 5, 'owner_id': 1, 'title': 'Gym', 'goal_per_week': 3, 'start_day': dayKey(addDays(today, -20)),
    'end_day': dayKey(addDays(today, endsIn)), 'member_ids': members, 'pending_ids': pending, 'my_status': 'owner',
    'checkins': <Object>[], 'photos': <Object>[],
  };
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() {
    Session.instance.user = crew.first;
    Session.instance.members = crew;
    betsNeedingMe.value = 0;
    pendingInvites.value = 0;
  });

  testWidgets('chips filter the cards by where the bet stands', (tester) async {
    Map<String, dynamic> b(String status) => betJson({'title': 'b-$status', 'status': status, 'winner': status == 'owed' ? 'a' : null});
    final all = [for (final s in ['waiting', 'live', 'deciding', 'disputed', 'owed', 'done', 'even', 'off']) b(s)];
    await withApi((_) => all, () async {
      await pumpPhone(tester, const BetsScreen());
      List<String> shown() => tester.widgetList<BetCard>(find.byType(BetCard, skipOffstage: false)).map((c) => c.bet.status).toList();
      expect(shown(), ['waiting', 'live', 'deciding', 'disputed']);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Dare owed'));
      await tester.pumpAndSettle();
      expect(shown(), ['owed']);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Done'));
      await tester.pumpAndSettle();
      expect(shown(), ['done', 'even', 'off']);
    });
  });

  testWidgets('pulling down reloads the list', (tester) async {
    var title = 'Before';
    await withApi((_) => [betJson({'title': title})], () async {
      await pumpPhone(tester, const BetsScreen());
      title = 'After';
      await tester.drag(find.text('Before'), const Offset(0, 400));
      await tester.pumpAndSettle();
    });
    expect(find.text('After'), findsOneWidget);
  });

  testWidgets('a card that needs me has a dot, others do not', (tester) async {
    await pumpPhone(tester, Scaffold(body: BetCard(bet({'status': 'deciding'}))));
    expect(find.bySemanticsLabel(RegExp('Needs you')), findsOneWidget);
    await pumpPhone(tester, Scaffold(body: BetCard(bet())));
    expect(find.bySemanticsLabel(RegExp('Needs you')), findsNothing);
    expect(find.text('Madhav'), findsOneWidget);
    expect(find.text('Hemang'), findsOneWidget);
    expect(find.text('Dare: 50 push-ups'), findsOneWidget);
  });

  testWidgets('a short dare still shows when the status line happens to contain it', (tester) async {
    await pumpPhone(tester, Scaffold(body: BetCard(bet({'dare': 'Run', 'decider': 'auto', 'deadline': null}))));
    expect(find.text('Dare: Run'), findsOneWidget);
  });

  testWidgets('a running challenge bet shows its score; hidden or finished ones do not', (tester) async {
    Future<void> card(Map<String, dynamic> over) =>
        pumpPhone(tester, Scaffold(body: BetCard(bet({'decider': 'auto', 'deadline': null, 'score_a': 5.5, 'score_b': 3.0, ...over}))));
    final score = find.textContaining('–', findRichText: true);
    await card({'side_a': [1, 3]});
    expect(find.text('5.5 – 3 check-ins each'), findsOneWidget);
    await card({'score_a': 4});
    expect(find.text('4 – 3 check-ins'), findsOneWidget);
    await card({'score_a': null, 'score_b': null});
    expect(score, findsNothing);
    await card({'status': 'owed', 'winner': 'a'});
    expect(score, findsNothing);
  });

  testWidgets('a chip counts the bets waiting on me', (tester) async {
    await withApi((_) => [betJson({'status': 'owed', 'winner': 'b'})], () => pumpPhone(tester, const BetsScreen()));
    expect(find.text('Dare owed · 1'), findsOneWidget);
    expect(find.text('Live'), findsOneWidget);
  });

  testWidgets('coming back to the app refreshes what is waiting on me', (tester) async {
    var bets = <Object>[];
    await withApi((r) => r.url.path == '/bets' ? bets : [], () async {
      await pumpPhone(tester, const CrewScreen());
      expect(betsNeedingMe.value, 0);
      bets = [betJson({'status': 'deciding'})];
      for (final s in ['inactive', 'hidden', 'paused', 'hidden', 'inactive', 'resumed']) {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.values.byName(s));
      }
      await tester.pumpAndSettle();
    });
    expect(betsNeedingMe.value, 1);
  });

  group('new bet', () {
    Future<void> open(WidgetTester tester, {Challenge? challenge}) async {
      await pumpPhone(tester, Scaffold(body: Builder(
        builder: (c) => TextButton(onPressed: () => showNewBetSheet(c, challenge: challenge), child: const Text('open')),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    bool canSave(WidgetTester tester) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Place bet', skipOffstage: false)).onPressed != null;
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Finder inSection(String key, String name) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.text(name));

    Future<void> fill(WidgetTester tester) async {
      await tester.enterText(find.widgetWithText(TextField, "What's the bet?"), 'India wins');
      await tester.enterText(find.widgetWithText(TextField, 'Dare for the losers'), 'Chai');
      await tester.pumpAndSettle();
    }

    testWidgets('a free bet needs title, dare, side B and a deadline; a judge bet needs a judge', (tester) async {
      Map<String, dynamic>? sent;
      await withApi((r) {
        if (r.method == 'GET') return [];
        sent = jsonDecode(r.body) as Map<String, dynamic>;
        return betJson();
      }, () async {
        await open(tester);
        expect(canSave(tester), isFalse);
        await fill(tester);
        await tap(tester, inSection('side-b', 'Hemang'));
        expect(canSave(tester), isFalse, reason: 'no deadline');
        await tap(tester, find.text('Pick a deadline'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(canSave(tester), isTrue);
        await tap(tester, find.text('A judge'));
        expect(canSave(tester), isFalse, reason: 'no judge');
        expect(inSection('judge', 'Hemang'), findsNothing, reason: 'on side B');
        await tap(tester, inSection('judge', 'Asha'));
        expect(canSave(tester), isTrue);
        await tap(tester, inSection('side-a', 'Asha'));
        expect(canSave(tester), isFalse, reason: 'the judge joined a side');
        await tap(tester, inSection('judge', 'Riya'));
        await tap(tester, find.text('Place bet'));
      });
      expect(DateTime.parse(sent!.remove('deadline') as String).isAfter(DateTime.now()), isTrue);
      expect(sent, {
        'title': 'India wins', 'dare': 'Chai', 'emoji': null, 'secret': false,
        'side_a': [4], 'side_b': [2], 'decider': 'judge', 'judge_id': 3,
      });
    });

    testWidgets('Place bet stays above the phone navigation bar', (tester) async {
      tester.view.padding = tester.view.viewPadding = const FakeViewPadding(bottom: 144); // 48 at 3x
      await withApi((_) => [], () => open(tester));
      expect(tester.getBottomLeft(find.widgetWithText(FilledButton, 'Place bet')).dy, lessThanOrEqualTo(780 - 48));
    });

    testWidgets('a challenge bet offers only its members and sends no deadline or decider', (tester) async {
      Map<String, dynamic>? sent;
      await withApi((r) {
        if (r.method == 'GET') return [];
        sent = jsonDecode(r.body) as Map<String, dynamic>;
        return betJson();
      }, () async {
        await open(tester, challenge: Challenge.fromJson(challengeJson(endsIn: 9)));
        expect(inSection('side-b', 'Hemang'), findsOneWidget);
        expect(inSection('side-b', 'Riya'), findsNothing);
        expect(inSection('side-b', 'Asha'), findsNothing, reason: 'only invited');
        expect(find.text('Pick a deadline'), findsNothing);
        await fill(tester);
        await tap(tester, inSection('side-b', 'Hemang'));
        await tap(tester, find.text('Place bet'));
      });
      expect(sent, {
        'title': 'India wins', 'dare': 'Chai', 'emoji': null, 'secret': false,
        'side_a': <int>[], 'side_b': [2], 'challenge_id': 5,
      });
    });
  });

  testWidgets('the Crew badge adds up group invites and bets', (tester) async {
    await pumpPhone(tester, Scaffold(bottomNavigationBar: Dock(selected: 0, onSelect: (_) {})));
    pendingInvites.value = 1;
    betsNeedingMe.value = 2;
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('+ sheet: the Bet tile opens the new bet sheet', (tester) async {
    await withApi((_) => [], () async {
      await pumpPhone(tester, Scaffold(body: Builder(
        builder: (c) => TextButton(onPressed: () => showAddSheet(c), child: const Text('add')),
      )));
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Bet'));
      await tester.tap(find.text('Bet'));
      await tester.pumpAndSettle();
      expect(find.text('New bet'), findsOneWidget);
    });
  });

  group('challenge screen', () {
    Future<List<http.Request>> show(WidgetTester tester, int endsIn) async {
      final asked = <http.Request>[];
      await withApi((r) {
        asked.add(r);
        return r.url.path == '/bets'
            ? [betJson({'challenge_id': 5, 'decider': 'auto', 'deadline': null, 'title': 'Who skips first'})]
            : challengeJson(endsIn: endsIn);
      }, () => pumpPhone(tester, const ChallengeScreen(5)));
      return asked;
    }

    testWidgets('lists its bets and offers a new one', (tester) async {
      final asked = await show(tester, 9);
      expect(asked.any((r) => '${r.url.path}?${r.url.query}' == '/bets?challenge_id=5'), isTrue);
      await tester.scrollUntilVisible(find.text('Who skips first'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Place a bet'), findsOneWidget);
    });

    testWidgets('no new bet on the last day', (tester) async {
      await show(tester, 0);
      await tester.scrollUntilVisible(find.text('Who skips first'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Place a bet'), findsNothing);
    });

    testWidgets('the day after the end you can still log a missed day, then not', (tester) async {
      await show(tester, -1);
      expect(find.text('Log a day you missed'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await show(tester, -2);
      expect(find.text('Log a day you missed'), findsNothing);
    });
  });
}

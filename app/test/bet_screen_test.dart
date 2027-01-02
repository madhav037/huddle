import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/core/session.dart';
import 'package:huddle/features/bets/bet_screen.dart';
import 'package:huddle/features/bets/bets_screen.dart';
import 'package:huddle/features/bets/done_card.dart';
import 'package:huddle/features/media/media_viewer.dart';
import 'package:huddle/features/memories/memories_screen.dart';

import 'bet_fixtures.dart';

const _actions = [
  'Accept', 'Decline', 'Ask a judge', 'Pick a new judge', "I can't judge this", 'Change your answer', 'Post proof', 'Accept proof',
  'Not enough', 'Let it go', 'Share',
];

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => Session.instance.members = crew);

  void login(int id) => Session.instance.user = crew.firstWhere((u) => u.id == id);

  Future<void> show(WidgetTester tester, int me, Map<String, dynamic> over) async {
    login(me);
    await tester.pumpWidget(const SizedBox()); // drop the last screen, so this one loads its own bet
    await withApi((_) => betJson(over), () => pumpPhone(tester, const BetScreen(7)));
  }

  const owed = {'status': 'owed', 'winner': 'a', 'decided_at': '2027-01-05T10:00:00.000Z'};
  final pending = {...owed, 'proofs': [proofJson(2, 'pending')]};

  group('shows exactly the actions I have:', () {
    void check(String name, int me, Map<String, dynamic> over, List<String> want, {bool whoWon = false}) =>
        testWidgets(name, (tester) async {
          await show(tester, me, over);
          expect([for (final a in _actions) if (find.text(a).evaluate().isNotEmpty) a], want);
          expect(find.byKey(const ValueKey('who-won')), whoWon ? findsOneWidget : findsNothing);
          if (whoWon) {
            final inBox = find.descendant(of: find.byKey(const ValueKey('who-won')), matching: find.byType(OutlinedButton));
            expect(inBox, findsNWidgets(3));
          }
        });
    check('pending invitee', 2, {'status': 'waiting', 'pending_ids': [2]}, ['Accept', 'Decline']);
    check('creator while waiting', 1, {'status': 'waiting', 'pending_ids': [2]}, []);
    check('live', 1, {}, []);
    check('deciding', 1, {'status': 'deciding', 'deadline': DateTime.now().toUtc().toIso8601String()}, [], whoWon: true);
    check('deciding, my side answered', 1,
        {'status': 'deciding', 'deadline': DateTime.now().toUtc().toIso8601String(), 'answers': {'a': 'a', 'b': null}}, ['Change your answer']);
    check('disputed', 1, {'status': 'disputed', 'answers': {'a': 'a', 'b': 'b'}}, ['Ask a judge', 'Change your answer']);
    check('disputed, and the judge has been silent for days', 1,
        {'status': 'disputed', 'judge_id': 4, 'judge_since': '2020-01-01T00:00:00.000Z', 'deadline': '2020-01-01T00:00:00.000Z',
          'answers': {'a': 'a', 'b': 'b'}}, ['Pick a new judge', 'Change your answer']);
    check('dispute judge', 4, {'status': 'disputed', 'judge_id': 4, 'judge_since': DateTime.now().toUtc().toIso8601String()},
        ["I can't judge this"], whoWon: true);
    check('loser', 2, owed, ['Post proof']);
    check('loser whose proof is waiting', 2, pending, []);
    check('winner before proof', 1, owed, ['Let it go']);
    check('winner with a proof to check', 1, pending, ['Accept proof', 'Not enough', 'Let it go']);
    check('judge with a proof to check', 4, {...pending, 'judge_id': 4}, ['Accept proof', 'Not enough']);
    check('stranger', 3, pending, []);
    check('done', 3, {...owed, 'status': 'done', 'proofs': [proofJson(2, 'accepted')]}, ['Share']);
    check('even', 1, {'status': 'even', 'winner': 'even'}, []);
  });

  testWidgets('the done card has the stamp, title, sides and dare', (tester) async {
    await show(tester, 3, {...owed, 'status': 'done', 'side_a': [1, 3], 'proofs': [proofJson(2, 'accepted')]});
    Finder inCard(String t) => find.descendant(of: find.byType(DoneCard), matching: find.text(t));
    for (final t in ['DONE ✓', 'India wins Sunday', 'Madhav & Riya beat Hemang', '50 push-ups']) {
      expect(inCard(t), findsOneWidget, reason: t);
    }
  });

  testWidgets('a sent-back proof tells the loser why; let off is marked', (tester) async {
    await show(tester, 2, {...owed, 'proofs': [proofJson(2, 'rejected', note: 'do them on camera')]});
    expect(find.textContaining('do them on camera'), findsOneWidget);
    await show(tester, 1, {...owed, 'status': 'done', 'let_off_ids': [2]});
    expect(find.text('Let off'), findsOneWidget);
  });

  testWidgets('challenge bets show scores, whole numbers without a decimal', (tester) async {
    await show(tester, 1, {'decider': 'auto', 'deadline': null, 'challenge_id': 5, 'challenge_title': 'Gym', 'score_a': 4.0, 'score_b': 3.5});
    expect(find.text('4'), findsOneWidget);
    expect(find.text('3.5'), findsOneWidget);
  });

  testWidgets('both sides end in one status line at the same height', (tester) async {
    Future<void> lines(Map<String, dynamic> over, String a, String b) async {
      await tester.pumpWidget(const SizedBox());
      await show(tester, 1, over);
      final first = find.byKey(const ValueKey('side-a-status')), second = find.byKey(const ValueKey('side-b-status'));
      expect([tester.widget<Text>(first).data, tester.widget<Text>(second).data], [a, b]);
      expect(tester.getBottomLeft(first).dy, tester.getBottomLeft(second).dy);
    }

    await lines({...owed, 'side_a': [1, 3]}, 'Won', 'Owes the dare');
    await lines({...owed, 'winner': 'b'}, 'Owes the dare', 'Won');
    await lines({...owed, 'status': 'done', 'proofs': [proofJson(2, 'accepted')]}, 'Won', 'Did the dare');
    await lines({'status': 'even', 'winner': 'even'}, 'Even', 'Even');
    await lines({...owed, 'side_b': [2, 3], 'proofs': [proofJson(2, 'accepted')]}, 'Won', 'Hemang did the dare · Riya owes the dare');
    await lines({...owed, 'side_b': [2, 3]}, 'Won', 'Owe the dare');
  });

  testWidgets('the timeline ends with the dare done, or let off', (tester) async {
    await show(tester, 1, {...owed, 'status': 'done', 'done_at': '2027-01-06T10:00:00.000Z', 'proofs': [proofJson(2, 'accepted')]});
    expect(find.textContaining('Dare done ✓'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await show(tester, 1, {...owed, 'status': 'done', 'done_at': '2027-01-06T10:00:00.000Z', 'let_off_ids': [2]});
    expect(find.textContaining('Dare done'), findsNothing);
  });

  testWidgets('a location-checked challenge bet says which days count', (tester) async {
    for (final check in [true, false]) {
      await tester.pumpWidget(const SizedBox());
      login(1);
      await withApi((r) => r.url.path == '/challenges/5'
          ? {'id': 5, 'owner_id': 1, 'title': 'Gym', 'goal_per_week': 3, 'start_day': '2027-01-01', 'end_day': '2027-01-31',
              'my_status': 'owner', 'location_check': check}
          : betJson({'decider': 'auto', 'deadline': null, 'challenge_id': 5, 'challenge_title': 'Gym'}), () => pumpPhone(tester, const BetScreen(7)));
      expect(find.textContaining('Only location-checked days count.'), check ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('scores the server hides are not shown', (tester) async {
    await show(tester, 4, {'decider': 'auto', 'deadline': null, 'challenge_id': 5, 'challenge_title': 'Gym'});
    expect(find.textContaining('check-ins each'), findsNothing);
    expect(find.text('check-ins'), findsNothing);
  });

  testWidgets('accepting too late shows the bet as called off', (tester) async {
    login(2);
    await withApi((r) => r.url.path == '/bets' ? [] : betJson(r.method == 'POST' ? {'status': 'off'} : {'status': 'waiting', 'pending_ids': [2]}), () async {
      await pumpPhone(tester, const BetScreen(7));
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
    });
    expect(find.text('Called off'), findsOneWidget);
    expect(find.text('Accept'), findsNothing);
  });

  testWidgets('a bet cancelled while I look at it goes away', (tester) async {
    login(2);
    var gone = false;
    await http.runWithClient(() async {
      await pumpPhone(tester, const BetScreen(7));
      gone = true;
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
    }, () => MockClient((r) async => gone
        ? http.Response('{"error":"bet not found"}', 404)
        : http.Response.bytes(utf8.encode(jsonEncode(r.url.path == '/bets' ? [] : betJson({'status': 'waiting', 'pending_ids': [2]}))), 200)));
    expect(find.text('Accept'), findsNothing);
    expect(find.text('This bet is gone.'), findsOneWidget);
  });

  testWidgets('a judge bet without a judge does not claim both sides decide', (tester) async {
    await show(tester, 1, {'status': 'disputed', 'decider': 'judge'});
    expect(find.text('Both sides agree on who won.'), findsNothing);
    expect(find.text('A judge decides.'), findsOneWidget);
  });

  testWidgets('answers and reviews reach the server and the screen updates', (tester) async {
    login(1);
    final sent = <String>[];
    var now = betJson({'status': 'deciding'});
    await withApi((r) {
      if (r.method == 'POST') {
        sent.add('${r.url.path} ${r.body}');
        now = r.url.path.endsWith('/answer') ? betJson(pending) : betJson({...owed, 'proofs': [proofJson(2, 'rejected', note: 'on camera')]});
      }
      return r.url.path == '/bets' ? [] : now;
    }, () async {
      await pumpPhone(tester, const BetScreen(7));
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('who-won')), matching: find.text('Madhav')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Not enough'));
      await tester.tap(find.text('Not enough'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'on camera');
      await tester.tap(find.text('Send back'));
      await tester.pumpAndSettle();
    });
    expect(sent, [
      '/bets/7/answer ${jsonEncode({'winner': 'a'})}',
      '/bets/7/proofs/9/review ${jsonEncode({'ok': false, 'note': 'on camera'})}',
    ]);
    expect(find.text('Accept proof'), findsNothing);
  });

  testWidgets('a judge can only be someone outside the bet', (tester) async {
    login(1);
    await withApi((_) => betJson({'status': 'disputed'}), () async {
      await pumpPhone(tester, const BetScreen(7));
      await tester.tap(find.text('Ask a judge'));
      await tester.pumpAndSettle();
      Finder inSheet(String t) => find.descendant(of: find.byType(BottomSheet), matching: find.text(t));
      expect(inSheet('Riya'), findsOneWidget);
      expect(inSheet('Asha'), findsOneWidget);
      expect(inSheet('Hemang'), findsNothing);
      expect(inSheet('Madhav'), findsNothing);
    });
  });

  testWidgets('only the creator can cancel while waiting; the admin can delete later', (tester) async {
    await show(tester, 1, {'status': 'waiting', 'pending_ids': [2]});
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Cancel bet'), findsOneWidget);
    await show(tester, 2, {'status': 'waiting', 'pending_ids': [2]});
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    await show(tester, 1, {});
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    final plain = crew.first;
    Session.instance.user = User(id: plain.id, username: plain.username, displayName: plain.displayName, color: plain.color, isAdmin: true);
    await tester.pumpWidget(const SizedBox());
    await withApi((_) => betJson(), () => pumpPhone(tester, const BetScreen(7)));
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Delete bet'), findsOneWidget);
  });

  testWidgets('proofs open without Delete: it would hit an unrelated photo', (tester) async {
    await show(tester, 2, pending);
    await tester.ensureVisible(find.bySemanticsLabel(RegExp('^Photo')));
    await tester.tap(find.bySemanticsLabel(RegExp('^Photo')));
    await tester.pumpAndSettle();
    expect(find.byType(MediaViewer), findsOneWidget);
    expect(find.byTooltip('Delete'), findsNothing);
  });

  testWidgets('tapping a card opens the bet', (tester) async {
    login(1);
    await withApi((r) => r.url.path == '/bets' ? [betJson()] : betJson(), () async {
      await pumpPhone(tester, const BetsScreen());
      await tester.tap(find.byType(BetCard));
      await tester.pumpAndSettle();
      expect(find.byType(BetScreen), findsOneWidget);
    });
  });

  test('memories without bets still parse (older server)', () {
    expect(Memory.fromJson({'day': '2027-01-05'}).bets, isEmpty);
  });

  testWidgets('a day with only a finished bet shows up in Memories', (tester) async {
    login(3);
    final done = betJson({...owed, 'status': 'done', 'let_off_ids': [2], 'done_at': '2027-01-06T10:00:00.000Z'});
    await withApi((_) => {
          'on_this_day': [{'day': '2026-01-06', 'bets': [done]}],
          'timeline': [{'day': '2027-01-06', 'bets': [done]}],
          'next_before': null,
        }, () => pumpPhone(tester, const MemoriesScreen()));
    await tester.pump(const Duration(seconds: 3)); // the home-screen widget update waits 2 s
    expect(find.byType(DoneCard), findsOneWidget);
    expect(find.text('Madhav beat Hemang'), findsOneWidget);
    expect(find.text('India wins Sunday'), findsNWidgets(2), reason: 'on this day, and the timeline');
  });
}

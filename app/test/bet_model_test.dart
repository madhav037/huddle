import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/core/session.dart';
import 'package:huddle/features/bets/bet_model.dart';

import 'bet_fixtures.dart';

void main() {
  test('parses the contract', () {
    final b = bet({
      'challenge_id': 5, 'challenge_title': 'Gym', 'decider': 'auto', 'deadline': null,
      'score_a': 3.5, 'score_b': 4, 'proofs': [proofJson(2, 'rejected', kind: 'video', note: 'on camera')],
      'done_at': '2027-01-06T10:00:00.000Z', 'winner': 'a', 'let_off_ids': [2],
    });
    expect([b.sideA, b.sideB, b.challengeId, b.challengeTitle, b.deadline], [[1], [2], 5, 'Gym', null]);
    expect([b.scoreA, b.scoreB, b.letOffIds, b.winnerIds, b.loserIds], [3.5, 4, [2], [1], [2]]);
    expect([b.proofs.single.isVideo, b.proofs.single.note], [true, 'on camera']);
    expect(b.doneAt!.isUtc, isFalse);
  });

  test('myRole', () {
    final b = bet({'side_b': [2, 3], 'judge_id': 4});
    expect([for (final id in [1, 2, 3, 4, 9]) myRole(b, id)], ['a', 'b', 'b', 'judge', null]);
  });

  group('needsMe', () {
    void check(String why, Map<String, dynamic> over, List<int> who) => test(why, () {
          final b = bet(over);
          expect([for (final id in [1, 2, 3, 4]) if (needsMe(b, id)) id], who);
        });
    check('waiting: only the people who have not answered', {'status': 'waiting', 'judge_id': 4, 'pending_ids': [2, 4]}, [2, 4]);
    check('live: nobody', {}, []);
    check('deciding: the side without an answer', {'status': 'deciding', 'answers': {'a': 'a', 'b': null}}, [2]);
    check('deciding with a judge: only the judge', {'status': 'deciding', 'decider': 'judge', 'judge_id': 4}, [4]);
    check('disputed: the judge until they answer', {'status': 'disputed', 'judge_id': 4, 'answers': {'a': 'a', 'b': 'b'}}, [4]);
    check('owed: a loser without proof', {'status': 'owed', 'winner': 'a', 'side_b': [2, 3]}, [2, 3]);
    check('owed: sent back means post again', {'status': 'owed', 'winner': 'a', 'proofs': [proofJson(2, 'rejected')]}, [2]);
    check('owed: pending proof needs a winner or the judge',
        {'status': 'owed', 'winner': 'a', 'side_a': [1, 3], 'judge_id': 4, 'proofs': [proofJson(2, 'pending')]}, [1, 3, 4]);
    check('owed: accepted proof needs nobody', {'status': 'owed', 'winner': 'a', 'proofs': [proofJson(2, 'accepted')]}, []);
    for (final s in ['done', 'off', 'even']) {
      check('$s: nobody', {'status': s, 'winner': 'a', 'judge_id': 4, 'proofs': [proofJson(2, 'pending')]}, []);
    }
  });

  group('statusLine', () {
    void check(String want, int me, Map<String, dynamic> over) =>
        test(want, () => expect(statusLine(bet(over), me, nameOf), want));
    const owed = {'status': 'owed', 'winner': 'a', 'side_b': [3]};
    check('Waiting for Hemang', 1, {'status': 'waiting', 'pending_ids': [2]});
    check('Waiting for you', 2, {'status': 'waiting', 'pending_ids': [2, 3]});
    check('Runs until the challenge ends', 1, {'deadline': null, 'challenge_id': 5, 'decider': 'auto'});
    check('Who won?', 1, {'status': 'deciding'});
    check('Waiting for the other side', 1, {'status': 'deciding', 'answers': {'a': 'a', 'b': null}});
    check('Waiting for Asha to decide', 1, {'status': 'deciding', 'decider': 'judge', 'judge_id': 4});
    check('You decide: who won?', 4, {'status': 'disputed', 'judge_id': 4});
    const split = {'status': 'disputed', 'answers': {'a': 'a', 'b': 'b'}};
    check("You don't agree. Ask a judge?", 1, split);
    check("The two sides don't agree", 4, split);
    check('Needs a judge', 1, {'status': 'disputed', 'decider': 'judge'}); // the judge dropped out
    check('Needs a judge', 2, {'status': 'disputed', 'answers': {'a': 'a', 'b': null}}); // one side never answered
    check('You owe: 50 push-ups', 3, owed);
    check('Riya owes you: 50 push-ups', 1, owed);
    check('Riya owes: 50 push-ups', 4, owed);
    check('Hemang & Riya owe you: 50 push-ups', 1, {...owed, 'side_b': [2, 3]});
    check('Riya posted proof', 1, {...owed, 'proofs': [proofJson(3, 'pending')]});
    check('Your proof is being checked', 3, {...owed, 'proofs': [proofJson(3, 'pending')]});
    check('Hemang owes: 50 push-ups', 3, {...owed, 'side_b': [2, 3], 'proofs': [proofJson(3, 'accepted')]});
    check('Even — nobody owes a dare', 1, {'status': 'even', 'winner': 'even'});
    check('Done ✓', 1, {'status': 'done', 'winner': 'a'});
    check('Called off', 1, {'status': 'off'});
  });

  test('live line says when the deadline is, and when it has passed', () {
    final d = DateTime.utc(2027, 1, 4, 12, 30).toLocal();
    expect(statusLine(bet(), 1, nameOf, now: d.subtract(const Duration(days: 1))), startsWith('Until Mon 4 Jan'));
    expect(statusLine(bet(), 1, nameOf, now: d.add(const Duration(hours: 1))), "Time's up, getting the result");
  });

  test('a judge can be asked when disputed, or after three silent days', () {
    final d = DateTime.utc(2027, 1, 4, 12, 30);
    final early = d.add(const Duration(days: 2, hours: 23)), late = d.add(const Duration(days: 3));
    List<bool> ask(Map<String, dynamic> over, {int me = 1}) =>
        [for (final now in [early, late]) canAskJudge(bet(over), me, now)];
    expect(ask({'status': 'disputed'}), [true, true]);
    expect(ask({'status': 'disputed'}, me: 4), [false, false], reason: 'not in the bet');
    expect(ask({'status': 'deciding'}), [false, true]);
    expect(ask({'status': 'disputed', 'judge_id': 4, 'judge_since': d.toIso8601String()}), [false, true]);
    expect(ask({'status': 'live'}), [false, false]);
    // The three days count from the later of the deadline and when the judge was set.
    final before = d.subtract(const Duration(days: 9)).toIso8601String();
    final after = d.add(const Duration(days: 1)).toIso8601String();
    expect(ask({'status': 'disputed', 'judge_id': 4, 'judge_since': before}), [false, true]);
    expect(ask({'status': 'deciding', 'decider': 'judge', 'judge_id': 4, 'judge_since': after}), [false, false]);
  });

  test('only the full list sets the dock count', () async {
    Session.instance.user = const User(id: 2, username: 'h', displayName: 'Hemang', color: '#2F6FDE');
    addTearDown(() => Session.instance.user = null);
    final paths = <String>[];
    await http.runWithClient(() async {
      await fetchBets();
      expect(betsNeedingMe.value, 1);
      expect((await fetchBets(challengeId: 5)).length, 0);
      expect(betsNeedingMe.value, 1);
    }, () => MockClient((r) async {
          paths.add('${r.url.path}?${r.url.query}');
          final list = r.url.query.isEmpty ? [betJson({'status': 'waiting', 'pending_ids': [2]}), betJson()] : [];
          return http.Response.bytes(utf8.encode(jsonEncode(list)), 200);
        }));
    expect(paths, ['/bets?', '/bets?challenge_id=5']);
  });
}

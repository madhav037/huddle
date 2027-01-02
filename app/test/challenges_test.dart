import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/features/calendar/calendar_items.dart';
import 'package:huddle/features/challenges/challenge_model.dart';

Challenge gym({String start = '2027-01-04', String end = '2027-01-24', int goal = 3}) => Challenge.fromJson({
      'id': 1, 'owner_id': 1, 'title': 'Gym', 'emoji': null, 'place': 'Cult', 'reward': 'Dinner',
      'goal_per_week': goal, 'start_day': start, 'end_day': end,
      'member_ids': [2], 'pending_ids': [], 'my_status': 'owner',
    });

void main() {
  test('parses the contract', () {
    final c = gym();
    expect([c.participants, c.goalPerWeek, c.reward, c.isOwner], [[1, 2], 3, 'Dinner', true]);
    final d = ChallengeDetail.fromJson({
      'id': 1, 'owner_id': 1, 'title': 'Gym', 'goal_per_week': 3, 'start_day': '2027-01-04', 'end_day': '2027-01-24',
      'member_ids': [], 'pending_ids': [], 'my_status': 'pending',
      'checkins': [{'user_id': 1, 'day': '2027-01-04', 'minutes': 50}],
      'photos': [{'id': 9, 'user_id': 1, 'url': 'https://x/a.jpg', 'thumb_url': null, 'caption': 'hi'}],
    });
    expect(d.daysOf(1), {'2027-01-04'});
    expect(d.photos.single.caption, 'hi');
  });

  test('location check: spots, and a changed spot waits a day', () {
    expect(gym().locationCheck, false, reason: 'an older server does not send it');
    final d = ChallengeDetail.fromJson({
      'id': 1, 'owner_id': 1, 'title': 'Gym', 'goal_per_week': 3, 'start_day': '2027-01-04', 'end_day': '2027-01-24',
      'my_status': 'owner', 'location_check': true, 'checkins': [], 'photos': [],
      'spots': [{'user_id': 2, 'name': 'Cult', 'lat': 12.5, 'lng': 77, 'active_from': '2027-01-06'}],
    });
    expect([d.challenge.locationCheck, d.spotOf(1)], [true, null]);
    final s = d.spotOf(2)!;
    expect([s.activeOn(DateTime(2027, 1, 5)), s.activeOn(DateTime(2027, 1, 6))], [false, true]);
    expect(s.mapUrl.queryParameters['query'], '12.5,77.0');
  });

  test('unverified days show only where the location check has been used', () {
    ChallengeDetail detail({required bool check, required bool verified}) => ChallengeDetail.fromJson({
          'id': 1, 'owner_id': 1, 'title': 'Gym', 'goal_per_week': 3, 'start_day': '2027-01-04', 'end_day': '2027-01-24',
          'my_status': 'owner', 'location_check': check, 'photos': [],
          'checkins': [
            {'user_id': 1, 'day': '2027-01-04', 'verified': verified},
            {'user_id': 1, 'day': '2027-01-05'},
          ],
        });
    expect(detail(check: false, verified: false).unverifiedDaysOf(1), isEmpty);
    expect(detail(check: true, verified: true).unverifiedDaysOf(1), {'2027-01-05'});
    expect(detail(check: false, verified: true).unverifiedDaysOf(1), {'2027-01-05'}, reason: 'turning it off hides nothing');
    expect(detail(check: true, verified: true).daysOf(1).length, 2, reason: 'they still count');
  });

  test('weekly goal: weeks hit, streak and total', () {
    final c = gym(); // Mon 4 Jan .. Sun 24 Jan = 3 full weeks
    final days = {'2027-01-04', '2027-01-05', '2027-01-06', '2027-01-11', '2027-01-12', '2027-01-13', '2027-01-14'};
    final mid = DateTime(2027, 1, 18); // Monday of week 3, nothing yet
    final p = progressOf(c, days, mid);
    expect([p.total, p.weeksHit, p.weeksTotal, p.streak], [7, 2, 2, 2], reason: 'the open week neither counts nor breaks the streak');
    final end = progressOf(c, days, DateTime(2027, 1, 25));
    expect([end.weeksHit, end.weeksTotal, end.streak, end.perfect], [2, 3, 0, false]);
  });

  test('a short first week only needs the days it has', () {
    final c = gym(start: '2027-01-08', end: '2027-01-17', goal: 5); // Fri..Sun, then a full week
    final weeks = weekResults(c, {'2027-01-08', '2027-01-09', '2027-01-10'}, DateTime(2027, 1, 20));
    expect([weeks[0].possible, weeks[0].target, weeks[0].hit], [3, 3, true]);
    expect([weeks[1].possible, weeks[1].target, weeks[1].hit], [7, 5, false]);
  });

  test('winners only once it is over, and only perfect weeks', () {
    final c = gym(start: '2027-01-04', end: '2027-01-10', goal: 2);
    final d = ChallengeDetail(c, [
      const Checkin(userId: 1, day: '2027-01-04'), const Checkin(userId: 1, day: '2027-01-06'),
      const Checkin(userId: 2, day: '2027-01-05'),
    ], const []);
    expect(winners(d, DateTime(2027, 1, 10)), isEmpty, reason: 'last day is still running');
    expect(winners(d, DateTime(2027, 1, 11)), [1]);
  });

  test('my check-ins show on the calendar on their day only', () {
    final k = [ChallengeDay(1, 'Gym', null, DateTime(2027, 1, 5)), ChallengeDay(1, 'Gym', null, DateTime(2027, 2, 5))];
    final spans = collectItems(const [], const [], DateTime(2027, 1, 1), DateTime(2027, 2, 1), checkIns: k);
    final mine = spans.where((s) => s.$1 is ChallengeItem).toList();
    expect(mine.length, 1);
    expect(mine.single.$2, DateTime(2027, 1, 5));
  });
}

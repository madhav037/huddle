// Contract check against a real backend: parses live responses with the app's models.
// Skipped unless run with: flutter test test/live_api_test.dart --dart-define=API_URL=... --dart-define=LIVE_ADMIN=user:pass
// Use a throwaway local backend — it creates users and events.
import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/api.dart';
import 'package:huddle/core/models.dart';

const _admin = String.fromEnvironment('LIVE_ADMIN');

void main() {
  test('live API responses parse with app models', () async {
    final api = Api.instance;
    final creds = _admin.split(':');
    final login = await api.post('/auth/login', {'username': creds[0], 'password': creds[1]}) as Map<String, dynamic>;
    api.token = login['token'] as String;
    final me = User.fromJson(login['user'] as Map<String, dynamic>);
    expect(me.isAdmin, isTrue);

    final suffix = DateTime.now().millisecondsSinceEpoch % 100000;
    User mk(Map<String, dynamic> j) => User.fromJson(j);
    final friend = mk(await api.post('/admin/users',
        {'username': 'friend$suffix', 'display_name': 'Friend', 'password': 'secret12', 'color': '#2F6FDE'}));
    final outsider = mk(await api.post('/admin/users',
        {'username': 'out$suffix', 'display_name': 'Out', 'password': 'secret12', 'color': '#3E8E5E'}));
    (await api.get('/admin/users') as List).map((j) => User.fromJson(j as Map<String, dynamic>)).toList();
    final users = (await api.get('/users') as List).map((j) => User.fromJson(j as Map<String, dynamic>)).toList();
    expect(users.any((u) => u.id == friend.id), isTrue);
    await api.patch('/me', {'birthday': '1999-02-28', 'status_text': 'free tonight'});
    expect(User.fromJson(await api.get('/me') as Map<String, dynamic>).birthday, '1999-02-28');

    final list = FriendList.fromJson(await api.post('/lists', {'name': 'close', 'member_ids': [friend.id]}));
    final start = DateTime.now().add(const Duration(days: 1));
    final draft = EventDraft(
        title: 'Secret dinner', startsAt: start, endsAt: start.add(const Duration(hours: 2)),
        kind: 'plan', visibility: 'lists', listIds: [list.id]);
    final ev = EventView.fromJson(await api.post('/events', draft.toJson()) as Map<String, dynamic>);
    expect(ev.busy, isFalse);
    await api.post('/events/${ev.id}/comments', {'body': 'yum'});
    final withPoll = EventView.fromJson(await api.post('/events/${ev.id}/poll-options', {
      'starts_at': start.toUtc().toIso8601String(),
      'ends_at': start.add(const Duration(hours: 1)).toUtc().toIso8601String(),
    }) as Map<String, dynamic>);
    expect(withPoll.pollOptions, isNotEmpty);
    final today = dayKey(DateTime.now());
    final media = Media.fromJson(await api.post('/media', {
      'day': today, 'event_id': ev.id, 'kind': 'photo', 'url': 'https://example.com/a.jpg',
      'public_id': 'x/a', 'width': 100, 'height': 50,
    }) as Map<String, dynamic>);
    expect(media.day, today);
    await api.post('/events/sync', {
      'from': DateTime.now().toUtc().toIso8601String(),
      'to': DateTime.now().add(const Duration(days: 3)).toUtc().toIso8601String(),
      'events': [
        {'external_id': 'dev1', 'title': 'Dentist', 'starts_at': start.toUtc().toIso8601String(),
         'ends_at': start.add(const Duration(hours: 1)).toUtc().toIso8601String(), 'all_day': false},
      ],
    });

    final from = DateTime.now().subtract(const Duration(days: 1)).toUtc().toIso8601String();
    final to = DateTime.now().add(const Duration(days: 5)).toUtc().toIso8601String();
    final mine = (await api.get('/events?from=$from&to=$to') as List)
        .map((j) => EventView.fromJson(j as Map<String, dynamic>)).toList();
    expect(mine.where((e) => e.source == 'device'), isNotEmpty);
    final detail = EventView.fromJson(await api.get('/events/${ev.id}') as Map<String, dynamic>);
    expect(detail.commentCount, 1);
    expect(detail.mediaCount, 1);
    (await api.get('/events/${ev.id}/comments') as List).map((j) => Comment.fromJson(j as Map<String, dynamic>)).toList();
    (await api.get('/media?from=$today&to=$today') as List).map((j) => Media.fromJson(j as Map<String, dynamic>)).toList();
    final mem = await api.get('/memories') as Map<String, dynamic>;
    for (final k in ['on_this_day', 'timeline']) {
      (mem[k] as List).map((j) => Memory.fromJson(j as Map<String, dynamic>)).toList();
    }

    // The outsider sees only busy blocks for the hidden plan and the private import.
    final o = await api.post('/auth/login', {'username': 'out$suffix', 'password': 'secret12'}) as Map<String, dynamic>;
    api.token = o['token'] as String;
    final seen = (await api.get('/events?from=$from&to=$to') as List)
        .map((j) => EventView.fromJson(j as Map<String, dynamic>)).where((e) => e.ownerId == me.id).toList();
    expect(seen, isNotEmpty);
    expect(seen.every((e) => e.busy && e.title == null), isTrue);
    expect(outsider.id, isNot(me.id));
  }, skip: _admin.isEmpty ? 'needs LIVE_ADMIN and a throwaway backend' : false);
}

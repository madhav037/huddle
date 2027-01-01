import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/models.dart';
import 'package:huddle/features/events/event_detail_screen.dart';
import 'package:huddle/features/events/event_editor_screen.dart';
import 'package:huddle/features/friends/groups.dart';

FriendList g(int id, String status, {bool secret = false, int owner = 1, List<int> members = const [], List<int> pending = const []}) =>
    FriendList(id: id, name: 'G$id', memberIds: members, pendingIds: pending, ownerId: owner, secret: secret, myStatus: status);

void main() {
  test('parses a group per the contract', () {
    final l = FriendList.fromJson({
      'id': 1, 'name': 'Udaipur', 'emoji': null, 'owner_id': 4, 'secret': false,
      'member_ids': [2], 'pending_ids': [3], 'my_status': 'pending',
    });
    expect(l.ownerId, 4);
    expect(l.pendingIds, [3]);
    expect(l.myStatus, 'pending');
  });

  final all = [g(1, 'pending', owner: 4), g(2, 'owner', secret: true), g(3, 'accepted', owner: 5), g(4, 'owner')];

  test('crew sections split invites, owned and joined', () {
    final s = splitGroups(all);
    expect(s.invites.map((l) => l.id), [1]);
    expect(s.owned.map((l) => l.id), [2, 4]);
    expect(s.joined.map((l) => l.id), [3]);
  });

  test('event picker offers owned and accepted shared groups only', () {
    final withSecretOther = [...all, g(5, 'accepted', secret: true, owner: 6)];
    expect(pickableGroups(withSecretOther).map((l) => l.id), [2, 3, 4]);
  });

  test('people search matches name or @username', () {
    const people = [
      User(id: 2, username: 'maya_k', displayName: 'Maya', color: '#000000'),
      User(id: 3, username: 'raj', displayName: 'Rajat Mehta', color: '#000000'),
    ];
    expect(searchPeople(people, '').length, 2);
    expect(searchPeople(people, '@MAYA').map((u) => u.id), [2]);
    expect(searchPeople(people, 'meh').map((u) => u.id), [3]);
    expect(searchPeople(people, 'zz'), isEmpty);
  });

  test('editor statuses follow the secret flip rules', () {
    final shared = g(1, 'owner', members: [2], pending: [3]);
    expect(groupMemberStatus(shared, 2, secret: false), 'Member');
    expect(groupMemberStatus(shared, 3, secret: false), 'Invited');
    expect(groupMemberStatus(shared, 9, secret: false), 'Will be invited');
    expect(groupMemberStatus(shared, 3, secret: true), 'Invite dropped');
    expect(groupMemberStatus(shared, 2, secret: true), 'Member');
    final secret = g(2, 'owner', secret: true, members: [2]);
    expect(groupMemberStatus(secret, 2, secret: false), 'Will be invited');
    expect(groupMemberStatus(null, 2, secret: true), 'Will be added');
  });

  test('visibility switch maps to the contract values', () {
    expect(visibilityFor(secret: false), 'everyone');
    expect(visibilityFor(secret: false, groups: true), 'everyone');
    expect(visibilityFor(secret: true), 'private');
    expect(visibilityFor(secret: true, groups: true), 'lists');
  });

  test('photos and chat locked for pending/maybe invitees of attendee-only events', () {
    EventView ev(String rsvp, {String vis = 'private'}) => EventView(
          id: 1, ownerId: 1, startsAt: DateTime(2026), endsAt: DateTime(2026, 1, 2), allDay: true, busy: false,
          visibility: vis, attendees: [Attendee(2, rsvp)]);
    expect(mediaLocked(ev('pending'), 2), isTrue);
    expect(mediaLocked(ev('maybe'), 2), isTrue);
    expect(mediaLocked(ev('going'), 2), isFalse);
    expect(mediaLocked(ev('pending'), 1), isFalse); // owner
    expect(mediaLocked(ev('pending', vis: 'everyone'), 2), isFalse);
  });

  test('saving drops groups I can no longer share with', () {
    expect(keepPickable({2, 3, 1, 99}, all), {2, 3});
    expect(keepPickable({99}, null), {99});
  });

  test('deactivated people already picked can still be shown and removed', () {
    const crew = [
      User(id: 1, username: 'me', displayName: 'Me', color: '#000000'),
      User(id: 2, username: 'maya_k', displayName: 'Maya', color: '#000000'),
    ];
    expect(formerMembers({2, 9, 7, 1}, crew, 1), [7, 9]);
    expect(formerMembers({2, 9}, const [], 1), isEmpty, reason: 'crew not loaded yet');
  });
}

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../events/ui.dart' show bumpEvents;
import 'common.dart';

/// Pending group invites, for the badge on the Crew tab. Updated whenever groups load.
final pendingInvites = ValueNotifier<int>(0);

Future<List<FriendList>> loadGroups() async {
  final groups = (await Api.instance.get('/lists') as List)
      .map((j) => FriendList.fromJson(j as Map<String, dynamic>))
      .toList();
  pendingInvites.value = groups.where((g) => g.myStatus == 'pending').length;
  return groups;
}

/// Crew sections: invites waiting on me, groups I own, groups I've joined.
({List<FriendList> invites, List<FriendList> owned, List<FriendList> joined}) splitGroups(List<FriendList> all) => (
      invites: all.where((g) => g.myStatus == 'pending').toList(),
      owned: all.where((g) => g.myStatus == 'owner').toList(),
      joined: all.where((g) => g.myStatus == 'accepted').toList(),
    );

/// Groups I may share an event with: my own, plus non-secret ones I've accepted.
List<FriendList> pickableGroups(List<FriendList> all) =>
    all.where((g) => g.myStatus == 'owner' || (g.myStatus == 'accepted' && !g.secret)).toList();

/// [ids] minus groups I can no longer share with (left, or turned secret). Unchanged until groups load.
Set<int> keepPickable(Set<int> ids, List<FriendList>? groups) {
  if (groups == null) return ids;
  final ok = pickableGroups(groups).map((g) => g.id).toSet();
  return ids.where(ok.contains).toSet();
}

/// People picked earlier who aren't in the crew any more (deactivated). Empty until the crew has loaded.
List<int> formerMembers(Set<int> picked, List<User> members, int? myId) {
  if (members.isEmpty) return const [];
  final known = {...members.map((m) => m.id), ?myId};
  return picked.where((id) => !known.contains(id)).toList()..sort();
}

/// Members matching [query] by display name or username (a leading @ is ignored).
List<User> searchPeople(List<User> people, String query) {
  final q = query.trim().toLowerCase().replaceFirst(RegExp('^@'), '');
  if (q.isEmpty) return people;
  return people.where((u) => u.username.toLowerCase().contains(q) || u.displayName.toLowerCase().contains(q)).toList();
}

/// Owner's view of what a person in the editor becomes on save.
String groupMemberStatus(FriendList? l, int id, {required bool secret}) {
  final accepted = l != null && l.memberIds.contains(id);
  final pending = l != null && l.pendingIds.contains(id);
  if (secret) return accepted ? 'Member' : (pending ? 'Invite dropped' : 'Will be added');
  if (l == null || l.secret) return 'Will be invited'; // shared now: everyone is (re)invited
  return accepted ? 'Member' : (pending ? 'Invited' : 'Will be invited');
}

String groupLabel(FriendList g) => [?g.emoji?.isNotEmpty == true ? g.emoji : null, g.name].join(' ');

class GroupBadge extends StatelessWidget {
  final FriendList g;
  final double size;
  const GroupBadge(this.g, {super.key, this.size = 44});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Palette.paperDeep,
          borderRadius: BorderRadius.circular(12),
          border: Border.fromBorderSide(inkSide),
        ),
        child: Text(g.emoji?.isNotEmpty == true ? g.emoji! : g.name.characters.first.toUpperCase(),
            style: HuddleTheme.display(size * 0.45)),
      );
}

class SecretTag extends StatelessWidget {
  const SecretTag({super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: Palette.ink, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.lock_rounded, size: 13, color: Palette.paper),
          SizedBox(width: 4),
          Text('Secret', style: TextStyle(color: Palette.paper, fontWeight: FontWeight.w700, fontSize: 12)),
        ]),
      );
}

/// Overlapping avatars of a group's people.
class AvatarRow extends StatelessWidget {
  final List<int> ids;
  final int max;
  const AvatarRow(this.ids, {super.key, this.max = 6});
  @override
  Widget build(BuildContext context) {
    final shown = ids.take(max).toList();
    return Semantics(
      label: ids.map(Session.instance.nameOf).join(', '),
      child: SizedBox(
        height: 28,
        width: shown.isEmpty ? 0 : 28 + (shown.length - 1) * 18.0 + (ids.length > max ? 34 : 0),
        child: Stack(children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(left: i * 18.0, child: Avatar(Session.instance.memberById(shown[i]), size: 28)),
          if (ids.length > max)
            Positioned(
              left: shown.length * 18.0 + 14,
              top: 5,
              child: Text('+${ids.length - max}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            ),
        ]),
      ),
    );
  }
}

/// Invite card with Accept / Decline.
class InviteCard extends StatefulWidget {
  final FriendList g;
  final VoidCallback onDone;
  const InviteCard(this.g, {super.key, required this.onDone});
  @override
  State<InviteCard> createState() => _InviteCardState();
}

class _InviteCardState extends State<InviteCard> {
  bool _busy = false;

  Future<void> _answer(String action) async {
    setState(() => _busy = true);
    try {
      await Api.instance.post('/lists/${widget.g.id}/$action');
      bumpEvents(); // shared events flip between Busy and visible
      if (mounted) toast(context, action == 'accept' ? "You're in ${widget.g.name}" : 'Invite declined');
      widget.onDone();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final owner = g.ownerId == null ? 'Someone' : Session.instance.nameOf(g.ownerId!);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Palette.paperDeep,
        borderRadius: BorderRadius.circular(18),
        border: Border.fromBorderSide(inkSide),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          GroupBadge(g),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(g.name, style: HuddleTheme.display(19, weight: FontWeight.w700)),
              Text('$owner invited you', style: TextStyle(color: Palette.inkSoft)),
            ]),
          ),
        ]),
        if (g.memberIds.isNotEmpty) ...[const SizedBox(height: 10), AvatarRow(g.memberIds)],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton(onPressed: _busy ? null : () => _answer('accept'), child: const Text('Accept')),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton(onPressed: _busy ? null : () => _answer('decline'), child: const Text('Decline')),
          ),
        ]),
      ]),
    );
  }
}

/// Read-only view of someone else's group, with Leave. Resolves to true if I left.
Future<bool> showGroupView(BuildContext context, FriendList g) async =>
    await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => _GroupView(g)) ??
    false;

class _GroupView extends StatefulWidget {
  final FriendList g;
  const _GroupView(this.g);
  @override
  State<_GroupView> createState() => _GroupViewState();
}

class _GroupViewState extends State<_GroupView> {
  bool _busy = false;
  String? _error;

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Leave ${widget.g.name}?'),
        content: const Text("You'll stop seeing what's shared with this group. The owner can invite you again."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Stay')),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            style: TextButton.styleFrom(foregroundColor: Palette.danger),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.instance.post('/lists/${widget.g.id}/leave');
      bumpEvents();
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final meId = Session.instance.user?.id;
    final people = [?g.ownerId, ...g.memberIds, ...g.pendingIds];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          Row(children: [
            GroupBadge(g, size: 52),
            const SizedBox(width: 14),
            Expanded(child: Text(g.name, style: HuddleTheme.display(26))),
          ]),
          const SizedBox(height: 16),
          for (final id in people)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Avatar(Session.instance.memberById(id), size: 40),
              title: Text(id == meId ? '${Session.instance.nameOf(id)} (you)' : Session.instance.nameOf(id),
                  style: const TextStyle(fontSize: 16)),
              trailing: Text(
                id == g.ownerId ? 'Owner' : (g.pendingIds.contains(id) ? 'Invited' : ''),
                style: TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(height: 16),
          FormError(_error),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                foregroundColor: Palette.danger, side: const BorderSide(color: Palette.danger, width: 1.5)),
            onPressed: _busy ? null : _leave,
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Leave group'),
          ),
        ]),
      ),
    );
  }
}

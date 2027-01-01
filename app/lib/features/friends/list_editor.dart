import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import 'common.dart';
import 'groups.dart';

/// Create (list == null) or edit a group I own. Resolves to true if anything changed.
Future<bool> showListEditor(BuildContext context, FriendList? list) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _GroupEditor(list),
    ) ??
    false;

class _GroupEditor extends StatefulWidget {
  final FriendList? list;
  const _GroupEditor(this.list);
  @override
  State<_GroupEditor> createState() => _GroupEditorState();
}

class _GroupEditorState extends State<_GroupEditor> {
  late final _name = TextEditingController(text: widget.list?.name);
  late final _emoji = TextEditingController(text: widget.list?.emoji);
  final _search = TextEditingController();
  late final Set<int> _people = {...?widget.list?.memberIds, ...?widget.list?.pendingIds};
  late bool _secret = widget.list?.secret ?? false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _emoji.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _error = 'Give the group a name.');
    final emoji = _emoji.text.trim();
    // Going secret drops pending invites; don't re-add them directly.
    final ids = _people.where((id) => groupMemberStatus(widget.list, id, secret: _secret) != 'Invite dropped');
    final body = {'name': name, 'emoji': emoji.isEmpty ? null : emoji, 'member_ids': ids.toList(), 'secret': _secret};
    _run(() => widget.list == null
        ? Api.instance.post('/lists', body)
        : Api.instance.patch('/lists/${widget.list!.id}', body));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete "${widget.list!.name}"?'),
        content: const Text("Events shared with this group won't be visible to its people anymore."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) _run(() => Api.instance.delete('/lists/${widget.list!.id}'));
  }

  /// What happens to this person when I save (docs/api.md secret flip rules).
  String _statusOf(int id) => groupMemberStatus(widget.list, id, secret: _secret);

  @override
  Widget build(BuildContext context) {
    final meId = Session.instance.user?.id;
    final everyone = Session.instance.members.where((m) => m.id != meId).toList();
    final chosen = everyone.where((m) => _people.contains(m.id)).toList();
    final results = searchPeople(everyone.where((m) => !_people.contains(m.id)).toList(), _search.text);
    final wasSecret = widget.list?.secret ?? false;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Flexible(
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(horizontal: 20), children: [
                Row(children: [
                  Expanded(
                      child: Text(widget.list == null ? 'New group' : 'Edit group', style: HuddleTheme.display(24))),
                  if (widget.list != null)
                    IconButton(
                      tooltip: 'Delete group',
                      onPressed: _busy ? null : _delete,
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  SizedBox(
                    width: 72,
                    child: TextField(
                      controller: _emoji,
                      textAlign: TextAlign.center,
                      maxLength: 8,
                      decoration: const InputDecoration(hintText: 'Emoji', counterText: ''),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _name,
                      autofocus: widget.list == null,
                      maxLength: 40,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(hintText: 'Udaipur crew', counterText: ''),
                    ),
                  ),
                ]),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Row(children: [
                    Icon(Icons.lock_outline_rounded, size: 18),
                    SizedBox(width: 6),
                    Text('Secret', style: TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                  subtitle: const Text("Only you can see a secret group. Members aren't told they're in it."),
                  value: _secret,
                  activeThumbColor: Palette.paper,
                  activeTrackColor: Palette.ink,
                  onChanged: (v) => setState(() => _secret = v),
                ),
                if (widget.list != null && wasSecret != _secret)
                  Text(
                    _secret
                        ? 'Pending invites will be dropped. Members stay.'
                        : 'Everyone in it gets an invite and joins once they accept.',
                    style: TextStyle(color: Palette.inkSoft),
                  ),
                const SizedBox(height: 12),
                Text(
                  _secret
                      ? 'People are added straight away.'
                      : 'People get an invite. They join, and see what you share here, once they accept.',
                  style: TextStyle(color: Palette.inkSoft),
                ),
                for (final p in chosen)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Avatar(p, size: 40),
                    title: Text(p.displayName, style: const TextStyle(fontSize: 16)),
                    subtitle: Text('@${p.username} · ${_statusOf(p.id)}'),
                    trailing: IconButton(
                      tooltip: 'Remove ${p.displayName}',
                      onPressed: () => setState(() => _people.remove(p.id)),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                for (final id in formerMembers(_people, Session.instance.members, meId))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Avatar(null, size: 40),
                    title: const Text('Former member', style: TextStyle(fontSize: 16)),
                    trailing: IconButton(
                      tooltip: 'Remove former member',
                      onPressed: () => setState(() => _people.remove(id)),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  autocorrect: false,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Add people by name or @username',
                  ),
                ),
                if (results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(everyone.isEmpty ? 'Nobody else in the crew yet.' : 'No one matches that.',
                        style: TextStyle(color: Palette.inkSoft)),
                  ),
                for (final p in results)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Avatar(p, size: 40),
                    title: Text(p.displayName, style: const TextStyle(fontSize: 16)),
                    subtitle: Text('@${p.username}'),
                    trailing: const Icon(Icons.add_rounded),
                    onTap: () => setState(() {
                      _people.add(p.id);
                      _search.clear();
                    }),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FormError(_error),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? 'Saving…' : (widget.list == null ? 'Create group' : 'Save')),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

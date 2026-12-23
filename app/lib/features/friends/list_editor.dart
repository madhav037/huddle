import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import 'common.dart';

/// Create (list == null) or edit a friend list. Resolves to true if anything changed.
Future<bool> showListEditor(BuildContext context, FriendList? list) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ListEditor(list),
    ) ??
    false;

class _ListEditor extends StatefulWidget {
  final FriendList? list;
  const _ListEditor(this.list);
  @override
  State<_ListEditor> createState() => _ListEditorState();
}

class _ListEditorState extends State<_ListEditor> {
  late final _name = TextEditingController(text: widget.list?.name);
  late final _emoji = TextEditingController(text: widget.list?.emoji);
  late final Set<int> _members = {...?widget.list?.memberIds};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _emoji.dispose();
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
    if (name.isEmpty) return setState(() => _error = 'Give the list a name.');
    final emoji = _emoji.text.trim();
    final body = {'name': name, 'emoji': emoji.isEmpty ? null : emoji, 'member_ids': _members.toList()};
    _run(() => widget.list == null
        ? Api.instance.post('/lists', body)
        : Api.instance.patch('/lists/${widget.list!.id}', body));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete "${widget.list!.name}"?'),
        content: const Text("Events shared with this list won't be visible to its people anymore."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) _run(() => Api.instance.delete('/lists/${widget.list!.id}'));
  }

  @override
  Widget build(BuildContext context) {
    final meId = Session.instance.user?.id;
    final people = Session.instance.members.where((m) => m.id != meId).toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(children: [
                Expanded(
                    child: Text(widget.list == null ? 'New list' : 'Edit list', style: HuddleTheme.display(24))),
                if (widget.list != null)
                  IconButton(
                    tooltip: 'Delete list',
                    onPressed: _busy ? null : _delete,
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(children: [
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
                    decoration: const InputDecoration(hintText: 'Close friends', counterText: ''),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: people.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('Nobody else in the crew yet.', style: TextStyle(color: Palette.inkSoft)),
                    )
                  : ListView(shrinkWrap: true, children: [
                      for (final p in people)
                        CheckboxListTile(
                          value: _members.contains(p.id),
                          onChanged: (v) => setState(() => v == true ? _members.add(p.id) : _members.remove(p.id)),
                          secondary: Avatar(p, size: 40),
                          title: Text(p.displayName, style: const TextStyle(fontSize: 16)),
                          activeColor: Palette.ink,
                        ),
                    ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FormError(_error),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? 'Saving…' : 'Save (${_members.length} ${_members.length == 1 ? 'person' : 'people'})'),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

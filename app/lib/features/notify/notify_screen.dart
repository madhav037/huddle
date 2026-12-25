import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../events/ui.dart' show PickChip, inkSegments;
import '../friends/common.dart';

/// Admin: send a notification or pop-up now or later, and set automatic rules.
class NotifyScreen extends StatelessWidget {
  const NotifyScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        bottom: const TabBar(
          labelColor: Palette.ink,
          indicatorColor: Palette.ink,
          tabs: [
            Tab(text: 'Send'),
            Tab(text: 'Rules'),
          ],
        ),
      ),
      body: const TabBarView(children: [_SendTab(), _RulesTab()]),
    ),
  );
}

const _nameHint = 'Write {name} and it becomes each person’s name.';

String _audience(List? ids) {
  if (ids == null) return 'Everyone';
  final names = [for (final id in ids) Session.instance.nameOf(id as int)];
  return names.length <= 2 ? names.join(' & ') : '${names.take(2).join(', ')} +${names.length - 2}';
}

String _styleName(String s) => s == 'popup' ? 'Pop-up' : 'Notification';

/// Everyone, or the people picked. null = everyone.
class _AudiencePicker extends StatelessWidget {
  final Set<int>? picked;
  final ValueChanged<Set<int>?> onChanged;
  const _AudiencePicker({required this.picked, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final people = [
      for (final m in Session.instance.members)
        if (m.active) m,
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        PickChip(label: 'Everyone', selected: picked == null, onSelected: (_) => onChanged(null)),
        for (final m in people)
          PickChip(
            label: m.id == Session.instance.user?.id ? 'Me' : m.displayName,
            dot: m.colorValue,
            selected: picked?.contains(m.id) ?? false,
            onSelected: (on) {
              final next = {...?picked};
              on ? next.add(m.id) : next.remove(m.id);
              onChanged(next.isEmpty ? null : next);
            },
          ),
      ],
    );
  }
}

class _StylePicker extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const _StylePicker(this.value, this.onChanged);
  @override
  Widget build(BuildContext context) => SegmentedButton<String>(
    style: inkSegments,
    showSelectedIcon: false,
    segments: const [
      ButtonSegment(value: 'push', label: Text('Notification'), icon: Icon(Icons.notifications_none_rounded)),
      ButtonSegment(value: 'popup', label: Text('Pop-up'), icon: Icon(Icons.web_asset_rounded)),
    ],
    selected: {value},
    onSelectionChanged: (s) => onChanged(s.first),
  );
}

Widget _label(String text) => Padding(
  padding: const EdgeInsets.only(top: 18, bottom: 8),
  child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
);

const _styleNote =
    'Pop-ups show as a card the next time they open the app, iPhones included. '
    'Notifications reach Android phones only.';

// ---- Send ------------------------------------------------------------------

class _SendTab extends StatefulWidget {
  const _SendTab();
  @override
  State<_SendTab> createState() => _SendTabState();
}

class _SendTabState extends State<_SendTab> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  Set<int>? _to;
  String _style = 'push';
  DateTime? _at; // null = now
  bool _busy = false;
  String? _error;
  late Future<List> _sent = _load();

  Future<List> _load() async => await Api.instance.get('/admin/messages') as List;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _at ?? now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at ?? now.add(const Duration(hours: 1))),
    );
    if (t == null) return;
    setState(() => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Future<void> _send() async {
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      return setState(() => _error = 'Add a title and a message.');
    }
    if (_at != null && _at!.isBefore(DateTime.now())) return setState(() => _error = 'Pick a time in the future.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.instance.post('/admin/messages', {
        'title': _title.text.trim(),
        'body': _body.text.trim(),
        'style': _style,
        'user_ids': _to?.toList(),
        if (_at != null) 'send_at': _at!.toUtc().toIso8601String(),
      });
      if (!mounted) return;
      toast(context, _at == null ? 'Sent' : 'Scheduled for ${DateFormat('EEE d MMM, HH:mm').format(_at!)}');
      _title.clear();
      _body.clear();
      setState(() {
        _at = null;
        _sent = _load();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(int id) async {
    try {
      await Api.instance.delete('/admin/messages/$id');
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) setState(() => _sent = _load());
  }

  @override
  Widget build(BuildContext context) {
    // Not a lazy ListView: the history below must load even before it's scrolled to.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _title,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Title', hintText: 'Hey {name}!'),
          ),
          TextField(
            controller: _body,
            maxLength: 500,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Message', helperText: _nameHint, helperMaxLines: 2),
          ),
          _label('Send to'),
          _AudiencePicker(picked: _to, onChanged: (v) => setState(() => _to = v)),
          _label('Show as'),
          _StylePicker(_style, (v) => setState(() => _style = v)),
          const SizedBox(height: 6),
          const Text(_styleNote, style: TextStyle(color: Palette.inkSoft, fontSize: 13)),
          _label('When'),
          Wrap(
            spacing: 8,
            children: [
              PickChip(label: 'Now', selected: _at == null, onSelected: (_) => setState(() => _at = null)),
              PickChip(
                label: _at == null ? 'Later…' : DateFormat('EEE d MMM, HH:mm').format(_at!),
                selected: _at != null,
                onSelected: (_) => _pickTime(),
              ),
            ],
          ),
          const SizedBox(height: 18),
          FormError(_error),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
            onPressed: _busy ? null : _send,
            icon: Icon(_at == null ? Icons.send_rounded : Icons.schedule_send_rounded),
            label: Text(_at == null ? 'Send now' : 'Schedule'),
          ),
          const SizedBox(height: 28),
          Text('Scheduled and sent', style: HuddleTheme.display(22)),
          AsyncView(
            future: _sent,
            onRetry: () => setState(() => _sent = _load()),
            builder: (context, List rows) => rows.isEmpty
                ? const EmptyNote('Nothing yet', 'Messages you send or schedule show up here.')
                : Column(children: [for (final m in rows) _messageTile(m as Map<String, dynamic>)]),
          ),
        ],
      ),
    );
  }

  Widget _messageTile(Map<String, dynamic> m) {
    final sentAt = m['sent_at'] == null ? null : DateTime.parse(m['sent_at'] as String).toLocal();
    final sendAt = DateTime.parse(m['send_at'] as String).toLocal();
    final when = sentAt != null
        ? 'Sent ${DateFormat('d MMM, HH:mm').format(sentAt)}'
        : 'Goes out ${DateFormat('EEE d MMM, HH:mm').format(sendAt)}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(m['title'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
        [
          _audience(m['user_ids'] as List?),
          _styleName(m['style'] as String),
          when,
          if (m['rule_id'] != null) 'by a rule',
        ].join(' · '),
      ),
      trailing: sentAt == null
          ? IconButton(
              tooltip: 'Cancel',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => _cancel(m['id'] as int),
            )
          : null,
    );
  }
}

// ---- Rules -----------------------------------------------------------------

String _ruleWhen(Map<String, dynamic> r) {
  final d = r['days'] as int;
  final days = d == 1 ? 'a day' : '$d days';
  return r['kind'] == 'no_events' ? 'Nothing planned in the next $days' : 'Hasn’t posted in $days';
}

class _RulesTab extends StatefulWidget {
  const _RulesTab();
  @override
  State<_RulesTab> createState() => _RulesTabState();
}

class _RulesTabState extends State<_RulesTab> {
  late Future<List> _rules = _load();
  Future<List> _load() async => await Api.instance.get('/admin/rules') as List;
  void _reload() => setState(() => _rules = _load());

  Future<void> _edit([Map<String, dynamic>? rule]) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _RuleSheet(rule),
    );
    if (changed == true) _reload();
  }

  Future<void> _toggle(Map<String, dynamic> r, bool on) async {
    try {
      await Api.instance.patch('/admin/rules/${r['id']}', {'active': on});
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      children: [
        const Text(
          'Rules check by themselves through the day (10 am to 9 pm) and message each person at most once '
          'per period. They run while the server is awake, so one can go out a bit late.',
          style: TextStyle(color: Palette.inkSoft, fontSize: 13),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _edit(),
          icon: const Icon(Icons.add_rounded),
          label: const Text('New rule'),
        ),
        AsyncView(
          future: _rules,
          onRetry: _reload,
          builder: (context, List rows) => rows.isEmpty
              ? const EmptyNote(
                  'No rules yet',
                  'For example: if someone has nothing planned in the next 3 days, nudge them.',
                )
              : Column(
                  children: [
                    for (final r in rows.cast<Map<String, dynamic>>())
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => _edit(r),
                        title: Text(_ruleWhen(r), style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          '“${r['title']}” · ${_audience(r['user_ids'] as List?)} · ${_styleName(r['style'] as String)}',
                        ),
                        trailing: Switch(value: r['active'] as bool, onChanged: (on) => _toggle(r, on)),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _RuleSheet extends StatefulWidget {
  final Map<String, dynamic>? rule;
  const _RuleSheet(this.rule);
  @override
  State<_RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends State<_RuleSheet> {
  Map<String, dynamic>? get r => widget.rule;
  late String _kind = r?['kind'] as String? ?? 'no_events';
  late final _days = TextEditingController(text: '${r?['days'] ?? 3}');
  late final _title = TextEditingController(text: r?['title'] as String?);
  late final _body = TextEditingController(text: r?['body'] as String?);
  late Set<int>? _to = (r?['user_ids'] as List?)?.cast<int>().toSet();
  late String _style = r?['style'] as String? ?? 'push';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _days.dispose();
    _title.dispose();
    _body.dispose();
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
    final days = int.tryParse(_days.text.trim());
    if (days == null || days < 1 || days > 365) return setState(() => _error = 'Days must be 1 to 365.');
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      return setState(() => _error = 'Add a title and a message.');
    }
    final body = {
      'kind': _kind,
      'days': days,
      'title': _title.text.trim(),
      'body': _body.text.trim(),
      'style': _style,
      'user_ids': _to?.toList(),
    };
    _run(
      () => r == null ? Api.instance.post('/admin/rules', body) : Api.instance.patch('/admin/rules/${r!['id']}', body),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            children: [
              Row(
                children: [
                  Expanded(child: Text(r == null ? 'New rule' : 'Edit rule', style: HuddleTheme.display(24))),
                  if (r != null)
                    IconButton(
                      tooltip: 'Delete rule',
                      onPressed: _busy ? null : () => _run(() => Api.instance.delete('/admin/rules/${r!['id']}')),
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                ],
              ),
              _label('When someone'),
              SegmentedButton<String>(
                style: inkSegments,
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'no_events', label: Text('Has nothing planned')),
                  ButtonSegment(value: 'no_posts', label: Text('Hasn’t posted')),
                ],
                selected: {_kind},
                onSelectionChanged: (s) => setState(() => _kind = s.first),
              ),
              const SizedBox(height: 12),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(_kind == 'no_events' ? 'in the next' : 'for', style: const TextStyle(fontSize: 16)),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 72,
                    child: TextField(
                      controller: _days,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(isDense: true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text('days', style: TextStyle(fontSize: 16)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _kind == 'no_events'
                    ? 'Counts their own events and plans they’re going to. Events imported from the phone calendar don’t count.'
                    : 'A post is a photo, video, comment or new event.',
                style: const TextStyle(color: Palette.inkSoft, fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _title,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Title', hintText: 'Free this week, {name}?'),
              ),
              TextField(
                controller: _body,
                maxLength: 500,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Message', helperText: _nameHint, helperMaxLines: 2),
              ),
              _label('Who it watches'),
              _AudiencePicker(picked: _to, onChanged: (v) => setState(() => _to = v)),
              _label('Show as'),
              _StylePicker(_style, (v) => setState(() => _style = v)),
              const SizedBox(height: 18),
              FormError(_error),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
                onPressed: _busy ? null : _save,
                child: Text(r == null ? 'Create rule' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

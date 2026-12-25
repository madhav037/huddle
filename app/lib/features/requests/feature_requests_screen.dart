import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../friends/common.dart';

class FeatureRequest {
  final int id;
  final int userId;
  final String title;
  final String? details;
  final String status; // new | planned | doing | done | declined
  final String? adminNote;
  final DateTime createdAt;
  const FeatureRequest({
    required this.id,
    required this.userId,
    required this.title,
    this.details,
    required this.status,
    this.adminNote,
    required this.createdAt,
  });

  factory FeatureRequest.fromJson(Map<String, dynamic> j) => FeatureRequest(
        id: j['id'] as int,
        userId: j['user_id'] as int,
        title: j['title'] as String,
        details: j['details'] as String?,
        status: (j['status'] ?? 'new') as String,
        adminNote: j['admin_note'] as String?,
        createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
      );
}

const requestStatuses = [
  ('new', 'New', Palette.tomato),
  ('planned', 'Planned', Color(0xFFF2A541)),
  ('doing', 'Doing', Color(0xFF1C9C9C)),
  ('done', 'Done', Color(0xFF3E8E5E)),
  ('declined', 'Declined', Palette.busy),
];

/// Body for the admin's PATCH: a blank note clears it.
Map<String, dynamic> requestPatch(String status, String note) =>
    {'status': status, 'admin_note': note.trim().isEmpty ? null : note.trim()};

Future<List<FeatureRequest>> loadFeatureRequests() async {
  final list = (await Api.instance.get('/feature-requests') as List)
      .map((j) => FeatureRequest.fromJson(j as Map<String, dynamic>))
      .toList();
  return list..sort((a, b) => b.createdAt.compareTo(a.createdAt));
}

class FeatureRequestsScreen extends StatefulWidget {
  const FeatureRequestsScreen({super.key});
  @override
  State<FeatureRequestsScreen> createState() => _FeatureRequestsScreenState();
}

class _FeatureRequestsScreenState extends State<FeatureRequestsScreen> {
  late Future<List<FeatureRequest>> _items = loadFeatureRequests();

  void _reload() => setState(() => _items = loadFeatureRequests());

  Future<void> _openSheet(Widget sheet) async {
    final changed = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => sheet);
    if (changed == true) _reload();
  }

  Future<void> _delete(FeatureRequest r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this request?'),
        content: Text('"${r.title}" goes for everyone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            style: TextButton.styleFrom(foregroundColor: Palette.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Api.instance.delete('/feature-requests/${r.id}');
      _reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meId = Session.instance.user?.id;
    final admin = Session.instance.isAdmin;
    return Scaffold(
      appBar: AppBar(title: const Text('Feature requests')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Palette.ink,
        foregroundColor: Palette.paper,
        onPressed: () => _openSheet(const _NewRequestSheet()),
        icon: const Icon(Icons.lightbulb_outline_rounded),
        label: const Text('Request a feature'),
      ),
      body: AsyncView(
        future: _items,
        onRetry: _reload,
        builder: (context, List<FeatureRequest> items) => RefreshIndicator(
          color: Palette.ink,
          onRefresh: () async {
            _reload();
            await _items;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
            children: [
              if (items.isEmpty)
                const EmptyNote('Nothing requested yet', 'What would make ETP better?'),
              for (final r in items)
                _RequestCard(
                  r,
                  onTap: admin ? () => _openSheet(_AdminSheet(r)) : null,
                  onDelete: admin || r.userId == meId ? () => _delete(r) : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  final String status;
  const StatusPill(this.status, {super.key});
  @override
  Widget build(BuildContext context) {
    final (_, label, color) = requestStatuses.firstWhere((s) => s.$1 == status, orElse: () => requestStatuses.first);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
        border: Border.fromBorderSide(inkSide),
      ),
      child: Text(label, style: TextStyle(color: onColor(color), fontWeight: FontWeight.w700, fontSize: 13)),
    );
  }
}

class _RequestCard extends StatelessWidget {
  final FeatureRequest r;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  const _RequestCard(this.r, {this.onTap, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final who = Session.instance.memberById(r.userId);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Palette.paper,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: inkSide),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(r.title, style: HuddleTheme.display(19, weight: FontWeight.w700))),
                const SizedBox(width: 8),
                StatusPill(r.status),
                if (onDelete != null)
                  IconButton(
                    tooltip: 'Delete request',
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline_rounded, color: Palette.inkSoft),
                  )
                else
                  const SizedBox(width: 8),
              ]),
              if (r.details != null && r.details!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: Text(r.details!, style: const TextStyle(fontSize: 15, height: 1.35)),
                ),
              const SizedBox(height: 10),
              Row(children: [
                Avatar(who, size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${Session.instance.nameOf(r.userId)} · ${DateFormat('d MMM').format(r.createdAt)}',
                      style: const TextStyle(color: Palette.inkSoft)),
                ),
              ]),
              if (r.adminNote != null && r.adminNote!.isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 10, right: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Palette.paperDeep, borderRadius: BorderRadius.circular(12)),
                  child: Text.rich(TextSpan(children: [
                    const TextSpan(text: 'Admin: ', style: TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: r.adminNote),
                  ])),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _NewRequestSheet extends StatefulWidget {
  const _NewRequestSheet();
  @override
  State<_NewRequestSheet> createState() => _NewRequestSheetState();
}

class _NewRequestSheetState extends State<_NewRequestSheet> {
  final _title = TextEditingController();
  final _details = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    if (title.isEmpty) return setState(() => _error = 'Give it a short title.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final details = _details.text.trim();
      await Api.instance.post('/feature-requests', {'title': title, if (details.isNotEmpty) 'details': details});
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Request a feature', style: HuddleTheme.display(24)),
          const SizedBox(height: 6),
          const Text('Everyone in the crew can see requests.', style: TextStyle(color: Palette.inkSoft)),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            autofocus: true,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'What should ETP do?', hintText: 'Dark mode for late nights'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _details,
            minLines: 3,
            maxLines: 6,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Details (optional)'),
          ),
          const SizedBox(height: 12),
          FormError(_error),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Sending…' : 'Send request')),
        ]),
      );
}

class _AdminSheet extends StatefulWidget {
  final FeatureRequest r;
  const _AdminSheet(this.r);
  @override
  State<_AdminSheet> createState() => _AdminSheetState();
}

class _AdminSheetState extends State<_AdminSheet> {
  late String _status = widget.r.status;
  late final _note = TextEditingController(text: widget.r.adminNote);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.instance.patch('/feature-requests/${widget.r.id}', requestPatch(_status, _note.text));
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.r.title, style: HuddleTheme.display(22)),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (value, label, color) in requestStatuses)
              ChoiceChip(
                label: Text(label),
                selected: _status == value,
                showCheckmark: false,
                selectedColor: color,
                side: inkSide,
                labelStyle: TextStyle(
                  color: _status == value ? onColor(color) : Palette.ink,
                  fontWeight: FontWeight.w700,
                ),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: (_) => setState(() => _status = value),
              ),
          ]),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Note to the crew (optional)', hintText: 'Coming next week'),
          ),
          const SizedBox(height: 16),
          FormError(_error),
          FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save')),
        ]),
      );
}

/// Admin entry row for the Crew screen, with the count of new requests.
class FeatureRequestsRow extends StatefulWidget {
  const FeatureRequestsRow({super.key});
  @override
  State<FeatureRequestsRow> createState() => _FeatureRequestsRowState();
}

class _FeatureRequestsRowState extends State<FeatureRequestsRow> {
  int? _newCount;

  @override
  void initState() {
    super.initState();
    _count();
  }

  Future<void> _count() async {
    try {
      final items = await loadFeatureRequests();
      if (mounted) setState(() => _newCount = items.where((r) => r.status == 'new').length);
    } catch (_) {
      // The row still opens the screen, which shows its own error and retry.
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FeatureRequestsScreen()));
          _count();
        },
        child: Row(children: [
          const Icon(Icons.lightbulb_outline_rounded),
          const SizedBox(width: 8),
          const Expanded(child: Text('Feature requests')),
          if ((_newCount ?? 0) > 0)
            Semantics(
              label: '$_newCount new',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(color: Palette.tomato, borderRadius: BorderRadius.circular(999)),
                child: Text('$_newCount new',
                    style: TextStyle(color: onColor(Palette.tomato), fontWeight: FontWeight.w700, fontSize: 13)),
              ),
            ),
        ]),
      );
}

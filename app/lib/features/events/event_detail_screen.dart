import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../calendar/calendar_math.dart';
import '../media/media_strip.dart';
import 'event_editor_screen.dart';
import 'ui.dart';

// Entry point used by other features:
// Navigator.push(context, MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: id)))
class EventDetailScreen extends StatefulWidget {
  final int eventId;
  // The tapped occurrence of a repeating event (the API returns the series' first one).
  final DateTime? occurrenceStart;
  final DateTime? occurrenceEnd;
  const EventDetailScreen({super.key, required this.eventId, this.occurrenceStart, this.occurrenceEnd});
  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  EventView? _event;
  Object? _error;
  bool _gone = false; // 404: deleted, or hidden from us
  bool _busy = false; // a mutation is in flight

  List<Comment>? _comments;
  Object? _commentsError;
  bool _locked = false; // server refused comments: invitee hasn't said Going yet
  final _commentText = TextEditingController();

  String get _path => '/events/${widget.eventId}';
  int? get _me => Session.instance.user?.id;

  @override
  void initState() {
    super.initState();
    _load();
    _loadComments();
  }

  @override
  void dispose() {
    _commentText.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      _set(await Api.instance.get(_path));
    } catch (e) {
      if (!mounted) return;
      setState(() => e is ApiException && e.status == 404 ? _gone = true : _error = e);
    }
  }

  void _set(dynamic json) {
    if (mounted) setState(() => _event = EventView.fromJson(json as Map<String, dynamic>));
  }

  Future<void> _loadComments() async {
    setState(() => _commentsError = null);
    try {
      final list = await Api.instance.get('$_path/comments') as List;
      if (mounted) {
        setState(() {
          _locked = false;
          _comments = list.map((j) => Comment.fromJson(j as Map<String, dynamic>)).toList();
        });
      }
    } catch (e) {
      if (mounted && e is ApiException && e.status == 403) return setState(() => _locked = true);
      if (mounted && !(e is ApiException && e.status == 404)) setState(() => _commentsError = e);
    }
  }

  /// Runs a POST that returns EventDetail and shows the result.
  Future<void> _mutate(String path, [Object? body]) async {
    setState(() => _busy = true);
    try {
      _set(await Api.instance.post(path, body));
      bumpEvents();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit() async {
    await Navigator.push<EventView>(
        context, MaterialPageRoute(builder: (_) => EventEditorScreen(existing: _event)));
    if (mounted) await _load(); // null can mean cancelled or deleted: ask the server
    if (mounted && _gone) Navigator.pop(context);
  }

  Future<void> _delete() async {
    if (!await confirmDelete(context) || !mounted) return;
    try {
      await Api.instance.delete(_path);
      bumpEvents();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _sendComment() async {
    final body = _commentText.text.trim();
    if (body.isEmpty) return;
    try {
      final c = Comment.fromJson(await Api.instance.post('$_path/comments', {'body': body}) as Map<String, dynamic>);
      _commentText.clear();
      if (mounted) setState(() => _comments = [...?_comments, c]);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _addPollOption(EventView e) async {
    final d = await showDatePicker(
        context: context, initialDate: e.startsAt, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d == null || !mounted) return;
    DateTime s, end;
    if (e.allDay) {
      s = dateOnly(d);
      end = addDays(s, allDayEnd(e).difference(dateOnly(e.startsAt)).inDays.clamp(1, 60));
    } else {
      final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(e.startsAt));
      if (t == null) return;
      s = DateTime(d.year, d.month, d.day, t.hour, t.minute);
      end = s.add(e.endsAt.difference(e.startsAt));
    }
    await _mutate('$_path/poll-options',
        {'starts_at': s.toUtc().toIso8601String(), 'ends_at': end.toUtc().toIso8601String()});
  }

  @override
  Widget build(BuildContext context) {
    final e = _event;
    final isOwner = e != null && e.ownerId == _me;
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (isOwner) ...[
            IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: _edit),
            IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded), onPressed: _delete),
          ],
        ],
      ),
      body: _gone
          ? const Center(
              child: EmptyNote('You can’t see this one', body: 'It was deleted, or its owner kept the details private.'))
          : _error != null
              ? Center(child: ErrorRetry(error: _error!, onRetry: _load))
              : e == null
                  ? const Center(child: Loading())
                  : RefreshIndicator(
                      color: Palette.ink,
                      onRefresh: () => Future.wait([_load(), _loadComments()]),
                      child: _body(e, isOwner),
                    ),
    );
  }

  Widget _body(EventView e, bool isOwner) {
    final bg = eventColor(e);
    final fg = onColor(bg);
    final me = _me;
    final canPoll = isOwner || (me != null && e.isAttendee(me));
    final showPoll = e.kind != 'event' && (e.pollOptions.isNotEmpty || canPoll);
    return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
      // Header slab in the event's colour.
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Palette.ink, width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e.title ?? '', style: HuddleTheme.display(32, color: fg)),
          const SizedBox(height: 10),
          Text(occurrenceText(e, widget.occurrenceStart, widget.occurrenceEnd),
              style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w600)),
          if (e.repeat != null) ...[
            const SizedBox(height: 4),
            Row(children: [
              Icon(Icons.repeat_rounded, size: 16, color: fg),
              const SizedBox(width: 6),
              Flexible(child: Text(repeatText(e.repeat!), style: TextStyle(color: fg, fontSize: 14))),
            ]),
          ],
        ]),
      ),
      const SizedBox(height: 16),
      if (e.location != null) _infoRow(Icons.place_outlined, e.location!),
      _infoRow(Icons.person_outline_rounded,
          isOwner ? 'Your ${e.kind}' : '${Session.instance.nameOf(e.ownerId)}’s ${e.kind}'),
      if (isOwner) _infoRow(Icons.visibility_outlined, _visibilityText(e)),
      if (e.notes != null) ...[
        const SizedBox(height: 8),
        Text(e.notes!, style: const TextStyle(fontSize: 16, height: 1.4)),
      ],
      if (e.kind != 'event' || e.attendees.isNotEmpty) ...[
        _heading("Who's in"),
        _personRow(e.ownerId, 'Going (host)'),
        for (final a in e.attendees) _personRow(a.userId, rsvpLabels[a.rsvp] ?? a.rsvp),
      ],
      if (me != null && !isOwner && e.isAttendee(me)) ...[
        const SizedBox(height: 12),
        SegmentedButton<String>(
          style: inkSegments,
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          segments: [for (final r in ['going', 'maybe', 'declined']) ButtonSegment(value: r, label: Text(rsvpLabels[r]!))],
          selected: {if (e.rsvpOf(me) != 'pending') e.rsvpOf(me)!},
          onSelectionChanged: _busy
              ? null
              : (s) {
                  if (s.isNotEmpty) _mutate('$_path/rsvp', {'rsvp': s.first}).then((_) => _loadComments());
                },
        ),
      ],
      if (showPoll) ...[
        _heading('Which day works?'),
        if (e.pollOptions.isEmpty)
          const Text('No dates suggested yet.', style: TextStyle(color: Palette.inkSoft)),
        for (final o in e.pollOptions) _pollTile(e, o, isOwner),
        if (canPoll)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : () => _addPollOption(e),
              icon: const Icon(Icons.add_rounded, color: Palette.ink),
              label: const Text('Suggest a date', style: TextStyle(color: Palette.ink, fontWeight: FontWeight.w700)),
            ),
          ),
      ],
      if (_locked || mediaLocked(e, me)) ...[
        _heading('Photos & chat'),
        const _LockedNote(),
      ] else ...[
        _heading('Photos & clips'),
        MediaStrip(eventId: e.id),
        _heading('Chat'),
        ..._commentsSection(),
      ],
    ]);
  }

  String _visibilityText(EventView e) => switch (e.visibility) {
        'everyone' => 'Everyone sees the details',
        'lists' => 'Your groups see the details (${e.listIds.length}); others see “Busy”',
        _ => 'Only you (and invitees) see the details; others see “Busy”',
      };

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 10),
        child: Text(text, style: HuddleTheme.display(20)),
      );

  Widget _infoRow(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: Palette.inkSoft),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 16))),
        ]),
      );

  Widget _personRow(int userId, String state) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Avatar(userId),
          const SizedBox(width: 12),
          Expanded(
            child: Text(userId == _me ? 'You' : Session.instance.nameOf(userId),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          Text(state, style: const TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w600)),
        ]),
      );

  Widget _pollTile(EventView e, PollOption o, bool isOwner) {
    final voted = o.voteUserIds.contains(_me);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: voted ? Palette.ink : Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Palette.ink, width: 1.5)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _busy ? null : () => _mutate('/poll-options/${o.id}/vote'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(fmtTimes(o.startsAt, o.endsAt, e.allDay),
                      style: TextStyle(fontWeight: FontWeight.w700, color: voted ? Palette.paper : Palette.ink)),
                  const SizedBox(height: 6),
                  if (o.voteUserIds.isEmpty)
                    Text('No votes yet', style: TextStyle(color: voted ? Palette.paper : Palette.inkSoft))
                  else
                    Wrap(spacing: 4, children: [for (final id in o.voteUserIds) Avatar(id, size: 26)]),
                ]),
              ),
              Semantics(
                label: voted ? 'Your vote. Tap to remove' : 'Tap to vote',
                child: Icon(voted ? Icons.check_circle_rounded : Icons.circle_outlined,
                    color: voted ? Palette.paper : Palette.ink),
              ),
              if (isOwner)
                IconButton(
                  tooltip: 'Remove this date',
                  icon: Icon(Icons.close_rounded, color: voted ? Palette.paper : Palette.inkSoft),
                  onPressed: _busy ? null : () => _deletePollOption(o),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _deletePollOption(PollOption o) async {
    setState(() => _busy = true);
    try {
      _set(await Api.instance.delete('/poll-options/${o.id}'));
    } catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Widget> _commentsSection() {
    if (_commentsError != null) return [ErrorRetry(error: _commentsError!, onRetry: _loadComments)];
    if (_comments == null) return [const Center(child: Loading())];
    return [
      if (_comments!.isEmpty)
        const Text('Nothing yet. Say something?', style: TextStyle(color: Palette.inkSoft)),
      for (final c in _comments!)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Avatar(c.userId, size: 32),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(children: [
                  TextSpan(
                      text: c.userId == _me ? 'You' : Session.instance.nameOf(c.userId),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(
                      text: '  ${DateFormat('d MMM, HH:mm').format(c.createdAt)}',
                      style: const TextStyle(color: Palette.inkSoft, fontSize: 12)),
                ])),
                const SizedBox(height: 2),
                Text(c.body, style: const TextStyle(fontSize: 15, height: 1.35)),
              ]),
            ),
          ]),
        ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _commentText,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Add a comment'),
            onSubmitted: (_) => _sendComment(),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          tooltip: 'Send',
          style: IconButton.styleFrom(backgroundColor: Palette.ink, foregroundColor: Palette.paper, minimumSize: const Size(52, 52)),
          onPressed: _sendComment,
          icon: const Icon(Icons.arrow_upward_rounded),
        ),
      ]),
    ];
  }
}

/// Invitees who haven't said Going don't get photos or chat on attendee-only events.
/// (For group-shared events the server's 403 on comments decides.)
bool mediaLocked(EventView e, int? me) {
  if (me == null || e.ownerId == me || e.visibility != 'private') return false;
  final r = e.rsvpOf(me);
  return r == 'pending' || r == 'maybe';
}

class _LockedNote extends StatelessWidget {
  const _LockedNote();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Palette.paperDeep,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Palette.ink, width: 1.5),
        ),
        child: const Row(children: [
          Icon(Icons.lock_outline_rounded, color: Palette.ink),
          SizedBox(width: 12),
          Expanded(
            child: Text('Tap Going to see photos and chat', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
        ]),
      );
}

/// Header time: the tapped occurrence for repeating events, else the event's own.
String occurrenceText(EventView e, DateTime? start, DateTime? end) {
  if (e.repeat == null || start == null) return fmtRange(e);
  final occ = EventView(
    id: e.id,
    ownerId: e.ownerId,
    startsAt: start,
    endsAt: end ?? start.add(e.endsAt.difference(e.startsAt)),
    allDay: e.allDay,
    busy: false,
  );
  return fmtRange(occ);
}

/// "Repeats every week", "Repeats every 2 months until 3 Mar 2027".
String repeatText(Repeat r) {
  final unit = switch (r.freq) { 'daily' => 'day', 'weekly' => 'week', 'monthly' => 'month', _ => 'year' };
  final every = r.interval <= 1 ? 'every $unit' : 'every ${r.interval} ${unit}s';
  final until = r.until == null ? null : DateTime.tryParse(r.until!);
  return 'Repeats $every${until == null ? '' : ' until ${DateFormat('d MMM y').format(until)}'}';
}

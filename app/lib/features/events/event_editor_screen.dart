import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../calendar/calendar_math.dart';
import '../friends/groups.dart';
import 'ui.dart';

/// Builds the POST/PATCH body from the form. All-day events go out as local
/// midnight of [startDay] to local midnight after [endDay] (inclusive days).
/// Returns an error message instead when the form isn't valid.
(EventDraft?, String?) buildDraft({
  required String title,
  String notes = '',
  String location = '',
  required DateTime startDay,
  required DateTime endDay,
  required TimeOfDay startTime,
  required TimeOfDay endTime,
  required bool allDay,
  required String kind,
  required String visibility,
  required Set<int> listIds,
  required Set<int> attendeeIds,
  String? color,
  int? myId,
  Repeat? repeat,
}) {
  if (title.trim().isEmpty) return (null, 'Give it a name');
  final s = allDay
      ? dateOnly(startDay)
      : DateTime(startDay.year, startDay.month, startDay.day, startTime.hour, startTime.minute);
  final e = allDay
      ? addDays(endDay, 1)
      : DateTime(endDay.year, endDay.month, endDay.day, endTime.hour, endTime.minute);
  if (!e.isAfter(s)) return (null, 'It has to end after it starts');
  if (visibility == 'lists' && listIds.isEmpty) return (null, 'Pick at least one group, or turn group sharing off');
  if (repeat?.until != null && repeat!.until!.compareTo(dayKey(startDay)) < 0) {
    return (null, 'The repeat has to end after it starts');
  }
  String? orNull(String v) => v.trim().isEmpty ? null : v.trim();
  return (
    EventDraft(
      title: title.trim(),
      notes: orNull(notes),
      location: orNull(location),
      startsAt: s,
      endsAt: e,
      allDay: allDay,
      kind: kind,
      visibility: visibility,
      listIds: visibility == 'lists' ? (listIds.toList()..sort()) : [],
      attendeeIds: kind == 'event' ? [] : (attendeeIds.where((id) => id != myId).toList()..sort()),
      color: color,
      repeat: repeat,
    ),
    null
  );
}

/// Everything starts public. "Keep it secret" hides details (others see Busy);
/// sharing with groups is a secret event that some groups can still see.
String visibilityFor({required bool secret, bool groups = false}) =>
    !secret ? 'everyone' : (groups ? 'lists' : 'private');

/// Start/end for a new item. A tapped calendar slot (initialDay with a time)
/// gives a one-hour event; a plain day (or none) defaults to 19:00–21:00.
(DateTime, DateTime) initialSlot(DateTime? initialDay, [DateTime? now]) {
  final d = initialDay ?? now ?? DateTime.now();
  if (initialDay != null && (d.hour != 0 || d.minute != 0)) {
    final s = DateTime(d.year, d.month, d.day, d.hour, d.minute);
    return (s, s.add(const Duration(hours: 1)));
  }
  return (DateTime(d.year, d.month, d.day, 19), DateTime(d.year, d.month, d.day, 21));
}

// Pops with the saved EventView (or null when cancelled or deleted).
// kind: 'event' | 'plan' | 'trip'
class EventEditorScreen extends StatefulWidget {
  final EventView? existing;
  final DateTime? initialDay;
  final String kind;
  const EventEditorScreen({super.key, this.existing, this.initialDay, this.kind = 'event'});
  @override
  State<EventEditorScreen> createState() => _EventEditorScreenState();
}

class _EventEditorScreenState extends State<EventEditorScreen> {
  final _title = TextEditingController();
  final _location = TextEditingController();
  final _notes = TextEditingController();
  late String _kind;
  late bool _allDay;
  late DateTime _startDay, _endDay;
  late TimeOfDay _startTime, _endTime;
  String _visibility = 'everyone';
  final _listIds = <int>{};
  final _attendeeIds = <int>{};
  String? _color;
  bool _saving = false;
  String _freq = 'none'; // none | daily | weekly | monthly | yearly
  int _interval = 1;
  DateTime? _until;
  bool _seriesLoaded = false; // existing events are re-read so a repeat's first occurrence is edited
  Object? _seriesError;

  List<FriendList>? _lists;
  Object? _listsError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _fill(e);
      _loadSeries();
    } else {
      _kind = widget.kind;
      _allDay = _kind == 'trip';
      final (start, end) = initialSlot(widget.initialDay);
      _startDay = dateOnly(start);
      _endDay = _kind == 'trip' ? addDays(_startDay, 2) : dateOnly(end);
      _startTime = TimeOfDay.fromDateTime(start);
      _endTime = TimeOfDay.fromDateTime(end);
    }
    _loadLists();
  }

  void _fill(EventView e) {
    _title.text = e.title ?? '';
    _location.text = e.location ?? '';
    _notes.text = e.notes ?? '';
    _kind = e.kind;
    _allDay = e.allDay;
    _startDay = dateOnly(e.startsAt);
    _endDay = e.allDay ? addDays(allDayEnd(e), -1) : dateOnly(e.endsAt);
    _startTime = TimeOfDay.fromDateTime(e.startsAt);
    _endTime = TimeOfDay.fromDateTime(e.endsAt);
    _visibility = e.visibility;
    _color = e.color;
    _listIds.clear();
    _attendeeIds.clear();
    _listIds.addAll(e.listIds);
    _attendeeIds.addAll(e.attendees.map((a) => a.userId));
    _freq = e.repeat?.freq ?? 'none';
    _interval = e.repeat?.interval ?? 1;
    _until = e.repeat?.until == null ? null : DateTime.tryParse(e.repeat!.until!);
  }

  /// An occurrence carries its own start; GET /events/:id gives the series (first occurrence).
  Future<void> _loadSeries() async {
    setState(() => _seriesError = null);
    try {
      final ev = EventView.fromJson(await Api.instance.get('/events/${widget.existing!.id}') as Map<String, dynamic>);
      if (mounted) {
        setState(() {
          _fill(ev);
          _seriesLoaded = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _seriesError = e);
    }
  }

  bool get _canRepeat => widget.existing?.source != 'device';

  Repeat? get _repeat => !_canRepeat || _freq == 'none'
      ? null
      : Repeat(_freq, interval: _interval, until: _until == null ? null : dayKey(_until!));

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadLists() async {
    setState(() => _listsError = null);
    try {
      final res = await Api.instance.get('/lists') as List;
      if (mounted) setState(() => _lists = res.map((j) => FriendList.fromJson(j as Map<String, dynamic>)).toList());
    } catch (e) {
      if (mounted) setState(() => _listsError = e);
    }
  }

  void _snack(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _save() async {
    final (draft, error) = buildDraft(
      title: _title.text,
      notes: _notes.text,
      location: _location.text,
      startDay: _startDay,
      endDay: _endDay,
      startTime: _startTime,
      endTime: _endTime,
      allDay: _allDay,
      kind: _kind,
      visibility: _visibility,
      listIds: keepPickable(_listIds, _lists), // drop groups I've left: the API would refuse them
      attendeeIds: _attendeeIds,
      color: _color,
      myId: Session.instance.user?.id,
      repeat: _repeat,
    );
    if (draft == null) return _snack(error!);
    setState(() => _saving = true);
    try {
      final e = widget.existing;
      final res = e == null
          ? await Api.instance.post('/events', draft.toJson())
          : await Api.instance.patch('/events/${e.id}', draft.toJson());
      bumpEvents();
      if (mounted) Navigator.pop(context, EventView.fromJson(res as Map<String, dynamic>));
    } catch (err) {
      if (mounted) {
        setState(() => _saving = false);
        _snack('$err');
      }
    }
  }

  Future<void> _delete() async {
    final ok = await confirmDelete(context);
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      await Api.instance.delete('/events/${widget.existing!.id}');
      bumpEvents();
      if (mounted) Navigator.pop(context);
    } catch (err) {
      if (mounted) {
        setState(() => _saving = false);
        _snack('$err');
      }
    }
  }

  Future<void> _pickDay(bool start) async {
    final d = await showDatePicker(
      context: context,
      initialDate: start ? _startDay : _endDay,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d == null) return;
    setState(() {
      if (start) {
        final span = _endDay.difference(_startDay).inDays;
        _startDay = d;
        _endDay = addDays(d, span); // keep the length when moving the start
      } else {
        _endDay = d;
      }
    });
  }

  Future<void> _pickTime(bool start) async {
    final t = await showTimePicker(context: context, initialTime: start ? _startTime : _endTime);
    if (t == null) return;
    setState(() {
      if (start) {
        _startTime = t;
        if (_startDay == _endDay && t.hour * 60 + t.minute >= _endTime.hour * 60 + _endTime.minute) {
          _endTime = TimeOfDay(hour: (t.hour + 2).clamp(0, 23), minute: t.minute);
        }
      } else {
        _endTime = t;
      }
    });
  }

  String get _noun => switch (_kind) { 'plan' => 'plan', 'trip' => 'trip', _ => 'event' };

  @override
  Widget build(BuildContext context) {
    final me = Session.instance.user;
    final others = Session.instance.members.where((m) => m.id != me?.id).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'New $_noun' : 'Edit $_noun'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving || (widget.existing != null && !_seriesLoaded) ? null : _save,
              child: _saving
                  ? SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Palette.paper))
                  : const Text('Save'),
            ),
          ),
        ],
      ),
      body: widget.existing != null && !_seriesLoaded
          ? (_seriesError != null
              ? ErrorRetry(error: _seriesError!, onRetry: _loadSeries)
              : const Center(child: Loading()))
          : ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
        SegmentedButton<String>(
          style: inkSegments,
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'event', label: Text('Event')),
            ButtonSegment(value: 'plan', label: Text('Plan')),
            ButtonSegment(value: 'trip', label: Text('Trip')),
          ],
          selected: {_kind},
          onSelectionChanged: (s) => setState(() {
            _kind = s.first;
            if (_kind == 'trip') _allDay = true;
          }),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _title,
          autofocus: widget.existing == null,
          textCapitalization: TextCapitalization.sentences,
          style: HuddleTheme.display(24, weight: FontWeight.w700),
          decoration: InputDecoration(hintText: switch (_kind) {
            'plan' => 'Pizza at Marco’s?',
            'trip' => 'Goa, finally',
            _ => 'What’s on?',
          }),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('All day', style: TextStyle(fontWeight: FontWeight.w600)),
          value: _allDay,
          activeThumbColor: Palette.paper,
          activeTrackColor: Palette.ink,
          onChanged: (v) => setState(() => _allDay = v),
        ),
        _whenRow('Starts', _startDay, _startTime, true),
        const SizedBox(height: 8),
        _whenRow('Ends', _endDay, _endTime, false),
        if (_canRepeat) _repeatSection(),
        const SizedBox(height: 16),
        TextField(
          controller: _location,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Where', prefixIcon: Icon(Icons.place_outlined)),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          minLines: 2,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Notes'),
        ),
        if (_kind != 'event') ...[
          _heading("Who's in?"),
          if (others.isEmpty)
            Text('No one else in the crew yet.', style: TextStyle(color: Palette.inkSoft))
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final m in others)
                PickChip(
                  dot: m.colorValue,
                  label: m.displayName,
                  selected: _attendeeIds.contains(m.id),
                  onSelected: (v) => setState(() => v ? _attendeeIds.add(m.id) : _attendeeIds.remove(m.id)),
                ),
              for (final id in formerMembers(_attendeeIds, Session.instance.members, me?.id))
                PickChip(
                  label: 'Former member',
                  selected: true,
                  onSelected: (_) => setState(() => _attendeeIds.remove(id)),
                ),
            ]),
        ],
        _heading('Who can see it'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Keep it secret', style: HuddleTheme.display(19, weight: FontWeight.w700)),
          subtitle: Text(_kind == 'event'
              ? 'Others just see you’re busy, no details.'
              : 'Others just see you’re busy, no details. People you invite still see it.'),
          value: _visibility != 'everyone',
          activeThumbColor: Palette.paper,
          activeTrackColor: Palette.ink,
          onChanged: (v) => setState(() => _visibility = visibilityFor(secret: v)),
        ),
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: Palette.ink,
            title: const Text('Share with some groups instead', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('People in the groups you pick see the details too.'),
            value: _visibility == 'lists',
            onChanged: (v) => setState(() => _visibility = visibilityFor(secret: true, groups: v ?? false)),
          ),
        if (_visibility == 'lists') _listPicker(),
        _heading('Colour'),
        _colorPicker(me),
        if (widget.existing != null) ...[
          const SizedBox(height: 32),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                foregroundColor: Palette.danger, side: const BorderSide(color: Palette.danger, width: 1.5)),
            onPressed: _saving ? null : _delete,
            icon: const Icon(Icons.delete_outline_rounded),
            label: Text('Delete $_noun'),
          ),
        ],
      ]),
    );
  }

  static const _freqs = [
    ('none', "Doesn't repeat"),
    ('daily', 'Every day'),
    ('weekly', 'Every week'),
    ('monthly', 'Every month'),
    ('yearly', 'Every year'),
  ];

  Widget _repeatSection() {
    final unit = switch (_freq) { 'daily' => 'day', 'weekly' => 'week', 'monthly' => 'month', _ => 'year' };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading('Repeats'),
      if (widget.existing != null && _freq != 'none')
        Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text('Changes apply to every repeat.', style: TextStyle(color: Palette.inkSoft)),
        ),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (value, label) in _freqs)
          PickChip(label: label, selected: _freq == value, onSelected: (_) => setState(() => _freq = value)),
      ]),
      if (_freq != 'none') ...[
        const SizedBox(height: 14),
        Row(children: [
          SizedBox(width: 56, child: Text('Every', style: TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w600))),
          IconButton.outlined(
            tooltip: 'Fewer',
            onPressed: _interval > 1 ? () => setState(() => _interval--) : null,
            icon: const Icon(Icons.remove_rounded),
          ),
          SizedBox(
            width: 44,
            child: Text('$_interval', textAlign: TextAlign.center, style: HuddleTheme.display(22)),
          ),
          IconButton.outlined(
            tooltip: 'More',
            onPressed: _interval < 99 ? () => setState(() => _interval++) : null,
            icon: const Icon(Icons.add_rounded),
          ),
          const SizedBox(width: 10),
          Text(_interval == 1 ? unit : '${unit}s', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          SizedBox(width: 56, child: Text('Until', style: TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w600))),
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _until != null && !_until!.isBefore(_startDay) ? _until! : addDays(_startDay, 30),
                  firstDate: _startDay,
                  lastDate: DateTime(2100),
                );
                if (d != null) setState(() => _until = d);
              },
              child: Text(_until == null ? 'Forever' : DateFormat('EEE d MMM yyyy').format(_until!)),
            ),
          ),
          if (_until != null)
            IconButton(
              tooltip: 'Repeat forever',
              onPressed: () => setState(() => _until = null),
              icon: const Icon(Icons.close_rounded),
            ),
        ]),
      ],
    ]);
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 10),
        child: Text(text, style: HuddleTheme.display(20)),
      );

  Widget _whenRow(String label, DateTime day, TimeOfDay time, bool start) => Row(children: [
        SizedBox(width: 56, child: Text(label, style: TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w600))),
        Expanded(
          child: OutlinedButton(
            onPressed: () => _pickDay(start),
            child: Text(DateFormat('EEE d MMM yyyy').format(day)),
          ),
        ),
        if (!_allDay) ...[
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () => _pickTime(start),
            child: Text(time.format(context)),
          ),
        ],
      ]);

  Widget _listPicker() {
    if (_listsError != null) return ErrorRetry(error: _listsError!, onRetry: _loadLists);
    if (_lists == null) return const Center(child: Loading());
    final groups = pickableGroups(_lists!);
    if (groups.isEmpty) {
      return Text('You’re not in any groups yet. Make one in Crew, then come back.',
          style: TextStyle(color: Palette.inkSoft));
    }
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final l in groups)
        PickChip(
          label: l.myStatus == 'owner' || l.ownerId == null
              ? groupLabel(l)
              : '${groupLabel(l)} · ${Session.instance.nameOf(l.ownerId!)}’s',
          selected: _listIds.contains(l.id),
          onSelected: (v) => setState(() => v ? _listIds.add(l.id) : _listIds.remove(l.id)),
        ),
    ]);
  }

  Widget _colorPicker(User? me) {
    Widget swatch(String? hex, Color c, String label) {
      final selected = _color == hex;
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkResponse(
          onTap: () => setState(() => _color = hex),
          radius: 26,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(color: Palette.ink, width: selected ? 3 : 1.5),
                ),
                child: selected ? Icon(Icons.check_rounded, size: 20, color: onColor(c)) : null,
              ),
            ),
          ),
        ),
      );
    }

    return Wrap(children: [
      swatch(null, me?.colorValue ?? Palette.busy, 'My colour'),
      for (final c in Palette.friendColors)
        if (toHex(c) != me?.color.toUpperCase()) swatch(toHex(c), c, 'Colour ${toHex(c)}'),
    ]);
  }
}

Future<bool> confirmDelete(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.paper,
        title: const Text('Delete this?'),
        content: const Text('It’s gone for everyone, along with its comments. Photos stay only for whoever added them.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Palette.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    ) ??
    false;

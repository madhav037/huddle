import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../calendar/calendar_math.dart';
import '../calendar/calendar_screen.dart';
import '../widget/widget_service.dart';
import 'event_detail_screen.dart';
import 'event_editor_screen.dart';
import 'ui.dart';

/// Upcoming plans/trips split for the Plans tab: invites waiting on me,
/// ones I host or joined, and everything else I can see. Each by start time.
({List<EventView> pending, List<EventView> mine, List<EventView> others}) groupPlans(
    List<EventView> events, int me, DateTime now) {
  final plans = events.where((e) => !e.busy && e.kind != 'event' && effectiveEnd(e).isAfter(now)).toList()
    ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  final pending = <EventView>[], mine = <EventView>[], others = <EventView>[];
  for (final e in plans) {
    final rsvp = e.rsvpOf(me);
    if (e.ownerId != me && rsvp == 'pending') {
      pending.add(e);
    } else if (e.ownerId == me || rsvp != null) {
      mine.add(e);
    } else {
      others.add(e);
    }
  }
  return (pending: pending, mine: mine, others: others);
}

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});
  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  List<EventView>? _events;
  Object? _error;

  @override
  void initState() {
    super.initState();
    eventsChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    eventsChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final now = DateTime.now();
      final events = await fetchEvents(dateOnly(now), addDays(now, 183));
      if (!mounted) return; // logged out meanwhile
      WidgetService.updatePlans(events);
      setState(() => _events = events);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _rsvp(EventView e, String rsvp) async {
    try {
      await Api.instance.post('/events/${e.id}/rsvp', {'rsvp': rsvp});
      bumpEvents(); // reloads this list too
    } catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err')));
    }
  }

  void _new(String kind) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => EventEditorScreen(kind: kind)));

  void _open(EventView e) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e.id, occurrenceStart: e.startsAt, occurrenceEnd: e.endsAt)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(toolbarHeight: 64, title: Text('Plans', style: HuddleTheme.display(34))),
      body: RefreshIndicator(
        color: Palette.ink,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                    onPressed: () => _new('plan'), icon: const Icon(Icons.add_rounded), label: const Text('New plan')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                    onPressed: () => _new('trip'), icon: const Icon(Icons.luggage_outlined), label: const Text('New trip')),
              ),
            ]),
            const SizedBox(height: 8),
            ..._content(),
          ],
        ),
      ),
    );
  }

  List<Widget> _content() {
    if (_error != null) return [ErrorRetry(error: _error!, onRetry: _load)];
    if (_events == null) return [const Center(child: Loading())];
    final me = Session.instance.user?.id ?? -1;
    final g = groupPlans(_events!, me, DateTime.now());
    if (g.pending.isEmpty && g.mine.isEmpty && g.others.isEmpty) {
      return const [EmptyNote('Nothing planned yet', body: 'Start one and see who’s in.')];
    }
    return [
      if (g.pending.isNotEmpty) ...[
        _heading('You’re invited'),
        for (final e in g.pending) _inviteCard(e),
      ],
      if (g.mine.isNotEmpty) ...[
        _heading('Yours'),
        for (final e in g.mine) _planCard(e, me),
      ],
      if (g.others.isNotEmpty) ...[
        _heading('Also happening'),
        for (final e in g.others) _planCard(e, me),
      ],
    ];
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10),
        child: Text(text, style: HuddleTheme.display(22)),
      );

  Widget _inviteCard(EventView e) {
    final bg = eventColor(e);
    final fg = onColor(bg);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Palette.ink, width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          onTap: () => _open(e),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${Session.instance.nameOf(e.ownerId)} asks: who’s in?',
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(e.title ?? '', style: HuddleTheme.display(24, color: fg)),
              const SizedBox(height: 6),
              Text(fmtRange(e), style: TextStyle(color: fg)),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Row(children: [
            for (final r in ['going', 'maybe', 'declined'])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: r == 'going'
                      ? FilledButton(onPressed: () => _rsvp(e, r), child: Text(rsvpLabels[r]!))
                      : OutlinedButton(
                          style: OutlinedButton.styleFrom(
                              foregroundColor: fg,
                              side: BorderSide(color: fg, width: 1.5),
                              backgroundColor: bg),
                          onPressed: () => _rsvp(e, r),
                          child: Text(rsvpLabels[r]!)),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _planCard(EventView e, int me) {
    final bg = eventColor(e);
    final fg = onColor(bg);
    final going = 1 + e.attendees.where((a) => a.rsvp == 'going').length;
    final rsvp = e.ownerId == me ? 'Hosting' : rsvpLabels[e.rsvpOf(me)];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: bg,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Palette.ink, width: 1.5)),
        child: InkWell(
          onTap: () => _open(e),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (e.kind == 'trip' && e.coverUrl != null)
              Image.network(
                e.coverUrl!,
                height: 140,
                fit: BoxFit.cover,
                semanticLabel: 'Cover photo',
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.title ?? '', style: HuddleTheme.display(22, color: fg)),
                    const SizedBox(height: 6),
                    Text(fmtRange(e), style: TextStyle(color: fg)),
                    const SizedBox(height: 4),
                    Text(
                      [
                        ?rsvp,
                        '$going going',
                        ?e.location,
                      ].join(' · '),
                      style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                    ),
                  ]),
                ),
                if (e.kind == 'trip') Icon(Icons.luggage_outlined, color: fg, semanticLabel: 'Trip'),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

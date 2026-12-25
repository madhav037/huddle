import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../events/event_detail_screen.dart';
import '../events/event_editor_screen.dart';
import '../events/ui.dart';
import '../media/media_strip.dart';
import 'calendar_math.dart';
import 'calendar_data.dart';
import 'calendar_items.dart';
import 'holidays.dart';
import 'free_finder.dart';

/// One day: a column per member so you can see who's free when.
class DayScreen extends StatefulWidget {
  final DateTime day;
  final List<EventView>? events; // the month's loaded events; null = not loaded, fetch here
  final int? onlyUserId; // calendar filter: null = everyone
  const DayScreen({super.key, required this.day, required this.events, this.onlyUserId});
  @override
  State<DayScreen> createState() => _DayScreenState();
}

class _DayScreenState extends State<DayScreen> {
  static const _hourH = 48.0;
  static const _gutter = 48.0;
  late List<EventView>? _events = widget.events?.where((e) => occursOn(e, widget.day)).toList();
  final _vScroll = ScrollController(initialScrollOffset: 8 * _hourH);
  Object? _error;

  @override
  void initState() {
    super.initState();
    eventsChanged.addListener(_refresh);
    if (_events == null) _refresh();
  }

  @override
  void dispose() {
    eventsChanged.removeListener(_refresh);
    _vScroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final events = await fetchEvents(dateOnly(widget.day), addDays(widget.day, 1));
      if (mounted) {
        setState(() {
          _events = events;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _open(EventView e) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e.id, occurrenceStart: e.startsAt, occurrenceEnd: e.endsAt)));

  @override
  Widget build(BuildContext context) {
    final all = crew();
    final visible = [for (final m in all) if (widget.onlyUserId == null || m.id == widget.onlyUserId) m];
    final ids = visible.map((m) => m.id).toSet();
    final events = _events ?? const <EventView>[];
    final allDay = [
      for (final e in events)
        if (e.allDay && busyIds(e).any(ids.contains)) e,
    ];
    final birthdays = birthdaysOn(visible, widget.day);
    final holiday = holidayOn(widget.day);
    return Scaffold(
      appBar: AppBar(
        title: Text(DateFormat('EEE d MMM').format(widget.day)),
        actions: [
          TextButton.icon(
            onPressed: _events == null ? null : () => _whosFree(all),
            icon: const Icon(Icons.search_rounded, color: Palette.ink),
            label: const Text("Who's free?", style: TextStyle(color: Palette.ink, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New event on this day',
        backgroundColor: Palette.ink,
        foregroundColor: Palette.paper,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => EventEditorScreen(initialDay: widget.day))),
        child: const Icon(Icons.add_rounded),
      ),
      body: Column(children: [
        if (_error != null)
          MaterialBanner(
            content: Text('Couldn’t refresh: $_error'),
            actions: [TextButton(onPressed: _refresh, child: const Text('Try again'))],
          ),
        if (allDay.isNotEmpty || birthdays.isNotEmpty || holiday != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              if (holiday != null)
                SizedBox(height: 36, child: IntrinsicWidth(child: ItemBar(HolidayItem(holiday), height: 36))),
              for (final b in birthdays) _birthdayTag(b),
              for (final e in allDay)
                // Owner's avatar sits outside the slab, so "Busy" stays the only text on it.
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Avatar(e.ownerId, size: 28),
                  const SizedBox(width: 6),
                  SizedBox(
                    height: 36,
                    child: IntrinsicWidth(child: Slab(e, showTime: false, onTap: () => _open(e))),
                  ),
                ]),
            ]),
          ),
        Expanded(
          child: _events == null
              ? (_error == null ? const Center(child: Loading()) : const SizedBox.shrink())
              : LayoutBuilder(builder: (context, box) => _timeline(visible, box.maxWidth)),
        ),
        SafeArea(top: false, child: MediaStrip(day: dayKey(widget.day))),
      ]),
    );
  }

  Widget _birthdayTag(User u) => Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: u.colorValue,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Palette.ink, width: 1.5),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.cake_rounded, size: 18, color: onColor(u.colorValue)),
          const SizedBox(width: 6),
          Text('${u.displayName}’s birthday',
              style: TextStyle(color: onColor(u.colorValue), fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _timeline(List<User> members, double width) {
    final colW = math.max(96.0, (width - _gutter) / math.max(1, members.length));
    final total = _gutter + colW * members.length;
    final timed = _events!.where((e) => !e.allDay).toList();
    final now = DateTime.now();
    final isToday = dateOnly(now) == dateOnly(widget.day);
    return RefreshIndicator(
      color: Palette.ink,
      onRefresh: _refresh,
      notificationPredicate: (n) => n.depth == 1, // the vertical scroller inside the horizontal one
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: total,
          child: Column(children: [
            // Column heads scroll sideways with the columns.
            Container(
              height: 60,
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Palette.ink, width: 1.5))),
              child: Row(children: [
                const SizedBox(width: _gutter),
                for (final m in members)
                  SizedBox(
                    width: colW,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Avatar(m.id, size: 30),
                      const SizedBox(height: 4),
                      Text(m.id == Session.instance.user?.id ? 'Me' : m.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    ]),
                  ),
              ]),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: _vScroll,
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: 24 * _hourH,
                  child: Stack(children: [
                    for (var h = 0; h < 24; h++) ...[
                      Positioned(
                        top: h * _hourH,
                        left: _gutter,
                        right: 0,
                        child: const Divider(height: 1),
                      ),
                      Positioned(
                        top: h * _hourH + 2,
                        left: 0,
                        width: _gutter - 8,
                        child: Text(h == 0 ? '' : h.toString().padLeft(2, '0'),
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 11, color: Palette.inkSoft)),
                      ),
                    ],
                    for (var i = 0; i < members.length; i++)
                      Positioned(
                        left: _gutter + i * colW,
                        top: 0,
                        bottom: 0,
                        width: colW,
                        child: _column(members[i], timed, colW),
                      ),
                    if (isToday)
                      Positioned(
                        top: now.difference(dateOnly(now)).inMinutes * _hourH / 60,
                        left: _gutter,
                        right: 0,
                        child: Container(height: 2, color: Palette.tomato),
                      ),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _column(User m, List<EventView> timed, double colW) {
    final mine = timed.where((e) => busyIds(e).contains(m.id)).toList();
    final slots = layoutColumn(mine, widget.day, _hourH);
    const pad = 3.0;
    return DecoratedBox(
      decoration: const BoxDecoration(border: Border(left: BorderSide(color: Palette.line))),
      child: Stack(children: [
        for (final s in slots)
          Positioned(
            top: s.top + 1,
            height: s.height - 2,
            left: pad + s.lane * (colW - 2 * pad) / s.lanes,
            width: (colW - 2 * pad) / s.lanes - 2,
            child: Slab(s.event, showTime: s.height > 40, onTap: () => _open(s.event)),
          ),
      ]),
    );
  }

  void _whosFree(List<User> members) {
    var range = const RangeValues(18, 23);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(builder: (context, setSheet) {
        DateTime at(double h) => DateTime(widget.day.year, widget.day.month, widget.day.day, 0, (h * 60).round());
        String label(double h) => DateFormat.Hm().format(at(h));
        final free = freeMembers(members, _events ?? const [], at(range.start), at(range.end));
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                child: Text("Who's free?", style: HuddleTheme.display(28)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('${DateFormat('EEE d MMM').format(widget.day)}, ${label(range.start)}–${label(range.end)}',
                    style: const TextStyle(color: Palette.inkSoft, fontSize: 15)),
              ),
              RangeSlider(
                values: range,
                min: 0,
                max: 24,
                divisions: 48,
                activeColor: Palette.ink,
                inactiveColor: Palette.line,
                labels: RangeLabels(label(range.start), label(range.end)),
                onChanged: (v) => setSheet(() => range = v.end > v.start ? v : range),
              ),
              Flexible(
                child: free.isEmpty
                    ? const EmptyNote('Nobody’s free then', body: 'Try a different time, or another day?')
                    : ListView(shrinkWrap: true, children: [
                        for (final m in free)
                          ListTile(
                            minTileHeight: 56,
                            leading: Avatar(m.id),
                            title: Text(m.id == Session.instance.user?.id ? '${m.displayName} (you)' : m.displayName,
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: m.liveStatus == null ? null : Text(m.liveStatus!),
                          ),
                      ]),
              ),
              const SizedBox(height: 12),
            ]),
          ),
        );
      }),
    );
  }
}

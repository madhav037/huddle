import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../events/ui.dart';
import '../media/media_strip.dart';
import 'calendar_items.dart';
import 'calendar_math.dart';
import 'free_finder.dart';

/// "7–10 pm", "11 am–2 pm", "7:30–10 pm".
String fmtGap(DateTime s, DateTime e) {
  String h(DateTime t) => t.minute == 0 ? DateFormat('h').format(t) : DateFormat('h:mm').format(t);
  String ap(DateTime t) => t.hour < 12 ? 'am' : 'pm';
  return ap(s) == ap(e) ? '${h(s)}–${h(e)} ${ap(e)}' : '${h(s)} ${ap(s)}–${h(e)} ${ap(e)}';
}

/// Day: a column per person so you can see who's free when, with a banner
/// for the best stretch the most people share.
class DayPersonPage extends StatefulWidget {
  final DateTime day;
  final List<EventView> events; // loaded events overlapping the day
  final List<Span> spans; // filtered items, for the all-day row
  final List<User> people; // one column each (the filter applies)
  final List<User> crew; // who the banner counts
  final ValueChanged<EventView> onOpen;
  final ValueChanged<DateTime> onNewAt; // tapped an empty slot
  final ValueChanged<DateTime> onPlan; // banner's "Plan it"
  final Future<void> Function() onRefresh;
  final Widget? status;

  const DayPersonPage({
    super.key,
    required this.day,
    required this.events,
    required this.spans,
    required this.people,
    required this.crew,
    required this.onOpen,
    required this.onNewAt,
    required this.onPlan,
    required this.onRefresh,
    this.status,
  });

  @override
  State<DayPersonPage> createState() => _DayPersonPageState();
}

class _DayPersonPageState extends State<DayPersonPage> {
  static const _hourH = 48.0, _gutter = 48.0;
  late final ScrollController _vScroll;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final hour = dateOnly(now) == widget.day ? (now.hour + now.minute / 60 - 1.5).clamp(0.0, 16.0) : 8.0;
    _vScroll = ScrollController(initialScrollOffset: hour * _hourH);
  }

  @override
  void dispose() {
    _vScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = [
      for (final s in widget.spans)
        if (s.$1 is! EventItem || (s.$1 as EventItem).event.allDay) s.$1,
    ];
    return Column(children: [
      _banner(),
      ?widget.status,
      if (top.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final item in top)
              Row(mainAxisSize: MainAxisSize.min, children: [
                // Owner's avatar sits outside the bar, so "Busy" stays the only text on it.
                if (item is EventItem) ...[Avatar(item.event.ownerId, size: 24), const SizedBox(width: 4)],
                SizedBox(
                  height: 30,
                  child: IntrinsicWidth(
                    child: GestureDetector(
                      onTap: item is EventItem && !item.event.busy ? () => widget.onOpen(item.event) : null,
                      child: ItemBar(item, height: 30),
                    ),
                  ),
                ),
              ]),
          ]),
        ),
      Expanded(child: LayoutBuilder(builder: (context, box) => _timeline(box.maxWidth))),
      MediaStrip(day: dayKey(widget.day)),
    ]);
  }

  Widget _banner() {
    final gap = bestGap(widget.crew, widget.events, widget.day);
    final text = gap == null ? 'No time works for two or more' : '${fmtGap(gap.start, gap.end)} works for ${gap.free.length}';
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 6),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: gap == null ? Palette.paperDeep : freeGreenText,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Palette.ink, width: 1.5),
      ),
      // Wraps instead of overflowing with big text sizes.
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(text,
              style: HuddleTheme.display(18, color: gap == null ? Palette.ink : Colors.white, weight: FontWeight.w700)),
          if (gap != null) FaceStack([for (final m in gap.free) m.id], size: 24, max: 7),
          TextButton(
            onPressed: () => showWhosFree(context, widget.day, widget.crew, widget.events),
            style: TextButton.styleFrom(foregroundColor: gap == null ? Palette.ink : Colors.white),
            child: const Text('Other times', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          if (gap != null)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Palette.paper,
                foregroundColor: Palette.ink,
                shape: const StadiumBorder(),
                minimumSize: const Size(48, 44),
              ),
              onPressed: () => widget.onPlan(widget.day),
              child: const Text('Plan it'),
            ),
        ],
      ),
    );
  }

  Widget _timeline(double width) {
    final people = widget.people;
    final colW = math.max(88.0, (width - _gutter) / math.max(1, people.length));
    final total = _gutter + colW * people.length;
    final timed = widget.events.where((e) => !e.allDay).toList();
    final now = DateTime.now();
    final isToday = dateOnly(now) == widget.day;
    return RefreshIndicator(
      color: Palette.ink,
      onRefresh: widget.onRefresh,
      notificationPredicate: (n) => n.depth == 1, // the vertical scroller inside the horizontal one
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: math.max(total, width),
          child: Column(children: [
            // Column heads scroll sideways with the columns.
            Container(
              height: 58,
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Palette.ink, width: 1.5))),
              child: Row(children: [
                const SizedBox(width: _gutter),
                for (final m in people)
                  SizedBox(
                    width: colW,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Avatar(m.id, size: 28),
                      const SizedBox(height: 3),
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
                      Positioned(top: h * _hourH, left: _gutter, right: 0, child: const Divider(height: 1)),
                      Positioned(
                        top: h * _hourH + 2,
                        left: 0,
                        width: _gutter - 8,
                        child: Text(h == 0 ? '' : h.toString().padLeft(2, '0'),
                            textAlign: TextAlign.right, style: const TextStyle(fontSize: 11, color: Palette.inkSoft)),
                      ),
                    ],
                    for (var i = 0; i < people.length; i++)
                      Positioned(
                        left: _gutter + i * colW,
                        top: 0,
                        bottom: 0,
                        width: colW,
                        child: _column(people[i], timed, colW),
                      ),
                    if (isToday)
                      Positioned(
                        top: (now.hour * 60 + now.minute) * _hourH / 60,
                        left: _gutter,
                        right: 0,
                        child: IgnorePointer(child: Container(height: 2, color: Palette.tomato)),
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
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              final minutes = (d.localPosition.dy / _hourH * 60) ~/ 30 * 30;
              widget.onNewAt(DateTime(widget.day.year, widget.day.month, widget.day.day, 0, minutes));
            },
          ),
        ),
        for (final s in slots)
          Positioned(
            top: s.top + 1,
            height: s.height - 2,
            left: pad + s.lane * (colW - 2 * pad) / s.lanes,
            width: (colW - 2 * pad) / s.lanes - 2,
            child: Slab(s.event, showTime: s.height > 40, onTap: () => widget.onOpen(s.event)),
          ),
      ]),
    );
  }
}

void showWhosFree(BuildContext context, DateTime day, List<User> members, List<EventView> events) {
  var range = const RangeValues(18, 23);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(builder: (context, setSheet) {
      DateTime at(double h) => DateTime(day.year, day.month, day.day, 0, (h * 60).round());
      String label(double h) => DateFormat.Hm().format(at(h));
      final free = freeMembers(members, events, at(range.start), at(range.end));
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
              child: Text('${DateFormat('EEE d MMM').format(day)}, ${label(range.start)}–${label(range.end)}',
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
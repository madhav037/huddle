import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../events/ui.dart';
import 'calendar_items.dart';
import 'calendar_math.dart';

/// Week / 3-day / Day: an hour grid with one column per day, an all-day row
/// (holidays, birthdays, all-day and multi-day events) on top, and a "now" line.
class TimeGridPage extends StatefulWidget {
  final DateTime start;
  final int days;
  final List<Span> spans; // for [start, start + days)
  final ValueChanged<EventView> onOpen;
  final ValueChanged<DateTime> onNewAt; // tapped an empty slot
  final ValueChanged<DateTime> onOpenDay; // tapped a day header
  final ValueChanged<DateTime>? onByPerson; // Day view only
  final Future<void> Function() onRefresh;
  final Widget? status;

  const TimeGridPage({
    super.key,
    required this.start,
    required this.days,
    required this.spans,
    required this.onOpen,
    required this.onNewAt,
    required this.onOpenDay,
    required this.onRefresh,
    this.onByPerson,
    this.status,
  });

  @override
  State<TimeGridPage> createState() => _TimeGridPageState();
}

class _TimeGridPageState extends State<TimeGridPage> {
  static const _hourH = 52.0, _gutter = 48.0, _barH = 22.0, _lanes = 3;
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final showsToday = !dateOnly(now).isBefore(widget.start) && dateOnly(now).isBefore(addDays(widget.start, widget.days));
    final hour = showsToday ? (now.hour + now.minute / 60 - 1.5).clamp(0.0, 16.0) : 8.0;
    _scroll = ScrollController(initialScrollOffset: hour * _hourH);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<DateTime> get _days => [for (var i = 0; i < widget.days; i++) addDays(widget.start, i)];

  @override
  Widget build(BuildContext context) {
    final today = dateOnly(DateTime.now());
    // A 22:00–01:00 party stays in the hour grid (clipped per day); only all-day
    // items and events of a day or longer go on top.
    bool onTop(EventView e) => e.allDay || e.endsAt.difference(e.startsAt) >= const Duration(hours: 24);
    final topRow = [
      for (final s in widget.spans)
        if (s.$1 is! EventItem || onTop((s.$1 as EventItem).event)) s,
    ];
    final timed = [
      for (final s in widget.spans)
        if (s.$1 case EventItem(:final event) when !onTop(event)) event,
    ];
    final bars = layoutBars(topRow, widget.start, widget.days, _lanes);
    final laneCount = bars.bars.fold<int>(0, (m, b) => b.lane + 1 > m ? b.lane + 1 : m);
    final hasHidden = bars.hidden.any((h) => h > 0);
    return LayoutBuilder(builder: (context, box) {
      final colW = (box.maxWidth - _gutter) / widget.days;
      return Column(children: [
        // Day headers.
        Row(children: [
          SizedBox(
            width: _gutter,
            child: widget.onByPerson == null
                ? null
                : IconButton(
                    tooltip: 'By person',
                    icon: const Icon(Icons.view_column_outlined),
                    onPressed: () => widget.onByPerson!(widget.start),
                  ),
          ),
          for (final d in _days)
            SizedBox(
              width: colW,
              child: Semantics(
                button: true,
                label: DateFormat('EEEE d MMMM').format(d),
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => widget.onOpenDay(d),
                  child: SizedBox(
                    height: 52,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(DateFormat('EEE').format(d),
                          style: const TextStyle(color: Palette.inkSoft, fontSize: 12, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: d == today ? Palette.ink : null, shape: BoxShape.circle),
                        child: Text('${d.day}',
                            style: HuddleTheme.display(16, color: d == today ? Palette.paper : Palette.ink)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
        // All-day row.
        if (laneCount > 0 || hasHidden)
          SizedBox(
            height: laneCount * (_barH + 3) + (hasHidden ? 16 : 0) + 4,
            child: Stack(children: [
              for (final b in bars.bars)
                Positioned(
                  left: _gutter + b.startCol * colW + 1,
                  width: (b.endCol - b.startCol + 1) * colW - 2,
                  top: b.lane * (_barH + 3),
                  height: _barH,
                  child: _tappable(b.item, ItemBar(b.item, height: _barH, clippedStart: b.clippedStart, clippedEnd: b.clippedEnd)),
                ),
              for (var c = 0; c < widget.days; c++)
                if (bars.hidden[c] > 0)
                  Positioned(
                    left: _gutter + c * colW,
                    width: colW,
                    top: laneCount * (_barH + 3),
                    child: GestureDetector(
                      onTap: () => widget.onOpenDay(_days[c]),
                      child: Text('+${bars.hidden[c]} more',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Palette.inkSoft)),
                    ),
                  ),
            ]),
          ),
        const Divider(height: 1.5, thickness: 1.5, color: Palette.ink),
        ?widget.status,
        Expanded(
          child: RefreshIndicator(
            color: Palette.ink,
            onRefresh: widget.onRefresh,
            child: SingleChildScrollView(
              controller: _scroll,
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
                  for (var c = 0; c < widget.days; c++)
                    Positioned(
                      left: _gutter + c * colW,
                      width: colW,
                      top: 0,
                      bottom: 0,
                      child: _column(_days[c], timed, colW),
                    ),
                  for (var c = 0; c < widget.days; c++)
                    if (_days[c] == today) _nowLine(c, colW),
                ]),
              ),
            ),
          ),
        ),
      ]);
    });
  }

  Widget _tappable(CalItem item, Widget child) => switch (item) {
        EventItem(:final event) when !event.busy =>
          Semantics(button: true, child: GestureDetector(onTap: () => widget.onOpen(event), child: child)),
        _ => child,
      };

  Widget _column(DateTime day, List<EventView> timed, double colW) {
    final slots = layoutColumn(timed.where((e) => occursOn(e, day)).toList(), day, _hourH);
    const pad = 2.0;
    final w = colW - 2 * pad;
    return DecoratedBox(
      decoration: const BoxDecoration(border: Border(left: BorderSide(color: Palette.line))),
      child: Stack(children: [
        // Empty space: tap to create at that half hour.
        Positioned.fill(
          child: Semantics(
            label: 'New event on ${DateFormat('EEEE d MMMM').format(day)}',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                final minutes = (d.localPosition.dy / _hourH * 60) ~/ 30 * 30;
                widget.onNewAt(DateTime(day.year, day.month, day.day, 0, minutes));
              },
            ),
          ),
        ),
        for (final s in slots)
          Positioned(
            top: s.top + 1,
            height: s.height - 2,
            left: pad + s.lane * w / s.lanes,
            width: w / s.lanes - 2,
            child: Stack(children: [
              Positioned.fill(
                child: Slab(s.event, showTime: s.height > 40, onTap: () => widget.onOpen(s.event)),
              ),
              if (s.event.repeat != null && !s.event.busy && s.height > 30 && w / s.lanes > 40)
                Positioned(
                  right: 4,
                  bottom: 3,
                  child: Icon(Icons.repeat_rounded,
                      size: 12, color: onColor(eventColor(s.event)), semanticLabel: 'Repeats'),
                ),
            ]),
          ),
      ]),
    );
  }

  Widget _nowLine(int col, double colW) {
    final now = DateTime.now();
    final top = (now.hour * 60 + now.minute) * _hourH / 60;
    return Positioned(
      top: top - 4,
      left: _gutter + col * colW - 4,
      width: colW + 4,
      height: 8,
      child: IgnorePointer(
        child: Row(children: [
          Container(width: 8, height: 8, decoration: const BoxDecoration(color: Palette.tomato, shape: BoxShape.circle)),
          Expanded(child: Container(height: 2, color: Palette.tomato)),
        ]),
      ),
    );
  }
}

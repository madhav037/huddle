import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../events/ui.dart';
import 'calendar_items.dart';
import 'calendar_math.dart';

/// One month: a 6-week grid with event chips (multi-day events as one bar
/// across the days they span), then the selected day's list.
class MonthPage extends StatelessWidget {
  final DateTime month;
  final List<Span> spans; // for the whole 6-week grid
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<EventView> onOpen;
  final ValueChanged<DateTime> onByPerson;
  final Future<void> Function() onRefresh;
  final Widget? status; // loading / error strip

  const MonthPage({
    super.key,
    required this.month,
    required this.spans,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    required this.onByPerson,
    required this.onRefresh,
    this.status,
  });

  static const _numberH = 26.0, _barH = 15.0, _gap = 2.0, _moreH = 12.0;

  @override
  Widget build(BuildContext context) {
    final start = gridStart(month);
    final items = itemsOn(spans, selected);
    return LayoutBuilder(builder: (context, box) {
      // Fit six rows and leave room for a status strip and the day list's heading.
      final rowH = ((box.maxHeight - 170) / 6).clamp(62.0, 96.0);
      final lanes = ((rowH - _numberH - _moreH) / (_barH + _gap)).floor().clamp(1, 3);
      return RefreshIndicator(
      color: Palette.ink,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(children: [
              for (final d in const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])
                Expanded(
                  child: Center(
                    child: Text(d,
                        style: const TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w600, fontSize: 12)),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: LayoutBuilder(builder: (context, box) {
              final cw = box.maxWidth / 7;
              return Column(children: [
                for (var w = 0; w < 6; w++) _week(addDays(start, 7 * w), cw, rowH, lanes),
              ]);
            }),
          ),
          ?status,
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 8, 4),
            child: Row(children: [
              Expanded(child: Text(dayHeading(selected), style: HuddleTheme.display(20))),
              TextButton.icon(
                onPressed: () => onByPerson(selected),
                icon: const Icon(Icons.view_column_outlined, color: Palette.ink),
                label: const Text('By person', style: TextStyle(color: Palette.ink, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
          if (items.isEmpty)
            const EmptyNote('Nothing on', body: 'A free day. Make a plan?')
          else
            for (final item in items)
              ItemTile(item, day: selected, onTap: item is EventItem ? () => onOpen(item.event) : null),
        ],
      ),
    );
    });
  }

  Widget _week(DateTime weekStart, double cw, double rowH, int lanes) {
    final layout = layoutBars(spans, weekStart, 7, lanes);
    final today = dateOnly(DateTime.now());
    return SizedBox(
      height: rowH,
      child: Stack(children: [
        Row(children: [
          for (var c = 0; c < 7; c++) _cell(addDays(weekStart, c), today, layout.hidden[c], cw),
        ]),
        for (final b in layout.bars)
          Positioned(
            left: b.startCol * cw + (b.clippedStart ? 0 : 2),
            width: (b.endCol - b.startCol + 1) * cw - (b.clippedStart ? 0 : 2) - (b.clippedEnd ? 0 : 2),
            top: _numberH + b.lane * (_barH + _gap),
            height: _barH,
            child: IgnorePointer(
              child: ItemBar(b.item, height: _barH, clippedStart: b.clippedStart, clippedEnd: b.clippedEnd),
            ),
          ),
      ]),
    );
  }

  Widget _cell(DateTime day, DateTime today, int hidden, double cw) {
    final inMonth = day.month == month.month;
    final isToday = day == today;
    final isSelected = day == selected;
    final count = itemsOn(spans, day).length;
    return SizedBox(
      width: cw,
      child: Semantics(
        button: true,
        selected: isSelected,
        label: '${DateFormat('EEEE d MMMM').format(day)}, ${count == 0 ? 'nothing on' : '$count items'}',
        excludeSemantics: true,
        child: InkWell(
          onTap: () => onSelect(day),
          child: Container(
            decoration: BoxDecoration(
              color: isSelected ? Palette.paperDeep : null,
              border: const Border(top: BorderSide(color: Palette.line)),
            ),
            child: Column(children: [
              const SizedBox(height: 3),
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: isToday ? Palette.ink : null, shape: BoxShape.circle),
                child: Text('${day.day}',
                    style: HuddleTheme.display(14,
                        weight: FontWeight.w700,
                        color: isToday ? Palette.paper : (inMonth ? Palette.ink : Palette.busy))),
              ),
              const Spacer(),
              if (hidden > 0)
                Text('+$hidden',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Palette.inkSoft)),
              const SizedBox(height: 1),
            ]),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../events/ui.dart';
import 'calendar_items.dart';
import 'holidays.dart';
import 'calendar_math.dart';
import 'free_finder.dart';

/// Month: each day tile gets darker the more of the crew are busy that
/// evening, with a dot per event (following the person filter); the selected day's card
/// sits under the grid.
class MonthPage extends StatelessWidget {
  final DateTime month;
  final List<EventView> events; // every loaded event of the 6-week grid
  final List<Span> spans; // filtered items for the grid, for the day card
  final List<User> crew; // who the shading counts
  final int? onlyUserId; // person filter: shade by their free/busy
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<EventView> onOpen;
  final ValueChanged<DateTime> onPlan;
  final Future<void> Function() onRefresh;
  final Widget? status;

  const MonthPage({
    super.key,
    required this.month,
    required this.events,
    required this.spans,
    required this.crew,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    required this.onPlan,
    required this.onRefresh,
    this.onlyUserId,
    this.status,
  });

  static const _tileH = 58.0, _gap = 4.0;

  List<User> get _counted => [for (final m in crew) if (onlyUserId == null || m.id == onlyUserId) m];

  @override
  Widget build(BuildContext context) {
    final start = gridStart(month);
    return RefreshIndicator(
      color: Palette.ink,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _legend(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(children: [
              for (var w = 0; w < 6; w++)
                Row(children: [
                  for (var c = 0; c < 7; c++) Expanded(child: _tile(addDays(start, 7 * w + c))),
                ]),
            ]),
          ),
          ?status,
          _dayCard(),
        ],
      ),
    );
  }

  Widget _legend() {
    const style = TextStyle(color: Palette.inkSoft, fontSize: 12, fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 4, children: [
        Text(onlyUserId == null ? 'Friends busy:  few' : 'Busy tonight:  no', style: style),
        const SizedBox(width: 6),
        for (final c in busyShades)
          Container(
            width: 14,
            height: 14,
            margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
          ),
        const SizedBox(width: 3),
        Text(onlyUserId == null ? 'most' : 'yes', style: style),
      ]),
    );
  }

  Widget _tile(DateTime day) {
    final counted = _counted;
    final free = freeTonight(counted, events, day).length;
    final level = busyLevel(free, counted.length);
    final inMonth = day.month == month.month;
    final isToday = day == dateOnly(DateTime.now());
    final isSelected = day == selected;
    // Dots follow the person filter: everyone's events, or only the chosen person's.
    final dots = [
      for (final item in itemsOn(spans, day))
        if (item is EventItem) item.event.busy ? Colors.white : eventColor(item.event),
    ];
    final fg = level == 3 ? Colors.white : Palette.ink;
    final holiday = holidayOn(day);
    final label = '${DateFormat('EEEE d MMMM').format(day)}, $free of ${counted.length} free tonight'
        '${holiday == null ? '' : ', $holiday'}${dots.isEmpty ? '' : ', ${dots.length} on'}';
    return Padding(
      padding: const EdgeInsets.all(_gap / 2),
      child: Semantics(
        button: true,
        selected: isSelected,
        label: label,
        excludeSemantics: true,
        child: Opacity(
          opacity: inMonth ? 1 : 0.4,
          child: Material(
            color: busyShades[level],
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: isSelected
                  ? const BorderSide(color: Palette.ink, width: 2)
                  : isToday
                      ? const BorderSide(color: Palette.tomato, width: 2)
                      : BorderSide.none,
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onSelect(day),
              child: SizedBox(
                height: _tileH,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(7, 5, 5, 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    // 19px bold counts as large text, so white on the darkest green passes.
                    Text('${day.day}', style: HuddleTheme.display(19, color: fg)),
                    const Spacer(),
                    Row(children: [
                      // Public holidays (days off) get a filled star, festivals an outline.
                      if (holiday != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 1),
                          child: Icon(isPublicHoliday(day) ? Icons.star_rounded : Icons.star_outline_rounded,
                              size: 9, color: level == 3 ? Colors.white : Palette.tomato),
                        ),
                      for (final c in dots.take(holiday == null ? 3 : 2))
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.only(right: 2),
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(color: Palette.ink, width: 1),
                          ),
                        ),
                    ]),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dayCard() {
    final counted = _counted;
    final free = freeTonight(counted, events, selected);
    final items = itemsOn(spans, selected);
    final String freeText;
    if (onlyUserId != null) {
      final name = Session.instance.nameOf(onlyUserId!);
      freeText = free.isEmpty ? '$name is busy tonight' : '$name is free tonight';
    } else {
      freeText = free.isEmpty ? 'Nobody’s free tonight' : '${free.length} of ${counted.length} free tonight';
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 14, 14, 0),
      padding: const EdgeInsets.fromLTRB(0, 18, 0, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Palette.ink, width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(DateFormat('EEE d MMM').format(selected), style: HuddleTheme.display(26)),
                const SizedBox(height: 6),
                Text(freeText,
                    style: TextStyle(
                        color: free.isEmpty ? Palette.inkSoft : freeGreenText, fontWeight: FontWeight.w800, fontSize: 15)),
              ]),
            ),
            FaceStack([for (final m in free) m.id], size: 30, max: 5),
          ]),
        ),
        const SizedBox(height: 10),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: Text('Nothing on yet.', style: TextStyle(color: Palette.inkSoft)),
          )
        else
          for (final item in items)
            ItemTile(item, day: selected, onTap: item is EventItem ? () => onOpen(item.event) : null),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(shape: const StadiumBorder(), minimumSize: const Size.fromHeight(52)),
            onPressed: () => onPlan(selected),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Plan something tonight'),
          ),
        ),
      ]),
    );
  }
}

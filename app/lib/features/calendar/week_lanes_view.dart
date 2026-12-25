import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../events/ui.dart';
import 'calendar_items.dart';
import 'calendar_math.dart';
import 'free_finder.dart';

/// Week: one lane per person across the 7 days, events as bars spanning the
/// days they cover (busy hatched). Each day header shows the evening free count.
class WeekLanesPage extends StatelessWidget {
  final DateTime start;
  final List<EventView> events; // loaded events overlapping the week
  final List<Span> spans; // filtered items (holidays/birthdays row comes from here)
  final List<User> people; // one lane each (the filter applies)
  final List<User> crew; // who the free count counts
  final ValueChanged<EventView> onOpen;
  final ValueChanged<DateTime> onNew; // tapped an empty day in a lane
  final ValueChanged<DateTime> onOpenDay; // tapped a day header
  final Future<void> Function() onRefresh;
  final Widget? status;

  const WeekLanesPage({
    super.key,
    required this.start,
    required this.events,
    required this.spans,
    required this.people,
    required this.crew,
    required this.onOpen,
    required this.onNew,
    required this.onOpenDay,
    required this.onRefresh,
    this.status,
  });

  static const _nameW = 62.0, _barH = 22.0, _lanes = 3;

  List<DateTime> get _days => [for (var i = 0; i < 7; i++) addDays(start, i)];

  @override
  Widget build(BuildContext context) {
    final extras = [for (final s in spans) if (s.$1 is! EventItem) s];
    return LayoutBuilder(builder: (context, box) {
      final colW = (box.maxWidth - _nameW) / 7;
      return Column(children: [
        _header(colW),
        const Divider(height: 1.5, thickness: 1.5, color: Palette.ink),
        ?status,
        Expanded(
          child: RefreshIndicator(
            color: Palette.ink,
            onRefresh: onRefresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                if (extras.isNotEmpty) _lane(null, extras, colW),
                for (final p in people)
                  _lane(p, [
                    for (final e in events)
                      if (busyIds(e).contains(p.id)) (EventItem(e), dateOnly(effectiveStart(e)), lastDayOf(e)),
                  ], colW),
                if (people.isEmpty) const EmptyNote('No one to show', body: 'Pull to refresh the crew.'),
              ],
            ),
          ),
        ),
      ]);
    });
  }

  Widget _header(double colW) {
    final today = dateOnly(DateTime.now());
    return Row(children: [
      const SizedBox(width: _nameW),
      for (final d in _days)
        SizedBox(
          width: colW,
          child: Builder(builder: (context) {
            final free = freeTonight(crew, events, d).length;
            final level = busyLevel(free, crew.length);
            return Semantics(
              button: true,
              label: '${DateFormat('EEEE d MMMM').format(d)}, $free free tonight',
              excludeSemantics: true,
              child: InkWell(
                onTap: () => onOpenDay(d),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(children: [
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
                    const SizedBox(height: 4),
                    // Ink on the light shades, white on the darkest.
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: busyShades[level], borderRadius: BorderRadius.circular(8)),
                      child: Text('$free free',
                          maxLines: 1,
                          style: TextStyle(
                              fontSize: 10.5, fontWeight: FontWeight.w800, color: level == 3 ? Colors.white : Palette.ink)),
                    ),
                  ]),
                ),
              ),
            );
          }),
        ),
    ]);
  }

  /// One person's lane ([person] null = holidays and birthdays).
  Widget _lane(User? person, List<Span> items, double colW) {
    final layout = layoutBars(items, start, 7, _lanes);
    final used = layout.bars.fold<int>(0, (m, b) => b.lane + 1 > m ? b.lane + 1 : m);
    final hasHidden = layout.hidden.any((h) => h > 0);
    final height = (used < 1 ? 1 : used) * (_barH + 3) + (hasHidden ? 14 : 0) + 12;
    final today = dateOnly(DateTime.now());
    return Container(
      height: height < 48 ? 48 : height,
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Palette.line))),
      child: Stack(children: [
        // Day cells: tap an empty one to add something that day.
        Row(children: [
          SizedBox(
            width: _nameW,
            child: person == null
                ? const Padding(
                    padding: EdgeInsets.only(left: 12),
                    child: Icon(Icons.celebration_outlined, size: 20, color: Palette.inkSoft, semanticLabel: 'Holidays and birthdays'),
                  )
                : Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Row(children: [
                      Avatar(person.id, size: 26),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(person.id == Session.instance.user?.id ? 'Me' : person.displayName.split(' ').first,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ),
          ),
          for (final d in _days)
            SizedBox(
              width: colW,
              child: Semantics(
                label: 'Add on ${DateFormat('EEEE d MMMM').format(d)}',
                child: InkWell(
                  onTap: () => onNew(d),
                  child: Container(
                    decoration: BoxDecoration(
                      color: d == today ? Palette.paperDeep.withValues(alpha: 0.6) : null,
                      border: const Border(left: BorderSide(color: Palette.line)),
                    ),
                  ),
                ),
              ),
            ),
        ]),
        for (final b in layout.bars)
          Positioned(
            left: _nameW + b.startCol * colW + 2,
            width: (b.endCol - b.startCol + 1) * colW - 4,
            top: 6 + b.lane * (_barH + 3),
            height: _barH,
            child: switch (b.item) {
              EventItem(:final event) when !event.busy => Semantics(
                  button: true,
                  child: GestureDetector(
                    onTap: () => onOpen(event),
                    child: ItemBar(b.item, height: _barH, clippedStart: b.clippedStart, clippedEnd: b.clippedEnd),
                  ),
                ),
              _ => IgnorePointer(
                  child: ItemBar(b.item, height: _barH, clippedStart: b.clippedStart, clippedEnd: b.clippedEnd)),
            },
          ),
        for (var c = 0; c < 7; c++)
          if (layout.hidden[c] > 0)
            Positioned(
              left: _nameW + c * colW,
              width: colW,
              top: 6 + used * (_barH + 3),
              child: IgnorePointer(
                child: Text('+${layout.hidden[c]}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Palette.inkSoft)),
              ),
            ),
      ]),
    );
  }
}

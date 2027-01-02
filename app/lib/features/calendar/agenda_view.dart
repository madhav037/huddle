import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../challenges/challenge_model.dart';
import '../../core/theme.dart';
import '../events/ui.dart';
import 'calendar_data.dart';
import 'calendar_items.dart';
import 'calendar_math.dart';
import 'free_finder.dart';

/// Upcoming days that have something on, grouped under day headings. Loads a
/// month at a time as you scroll.
class AgendaView extends StatefulWidget {
  final DateTime start;
  final CalendarData data;
  final List<User> visible;
  final List<User> crew; // who the free faces count
  final ValueChanged<DateTime> onNew; // tapped a day heading
  final bool everyone;
  final ValueChanged<EventView> onOpen;
  final VoidCallback? onReload; // pulled to refresh or retried: reload what [data] doesn't hold
  const AgendaView({super.key, required this.start, required this.data, required this.visible, required this.crew, required this.onNew, this.everyone = true, required this.onOpen, this.onReload});
  @override
  State<AgendaView> createState() => _AgendaViewState();
}

class _AgendaViewState extends State<AgendaView> {
  static const _autoMonths = 6; // past this, load more only on request
  int _months = 2;

  DateTime get _from => dateOnly(widget.start);
  DateTime get _to => DateTime(_from.year, _from.month + _months, _from.day);

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    data.ensure(_from, _to);
    final loading = data.loadingIn(_from, _to);
    final error = data.errorIn(_from, _to);
    final events = data.eventsIn(_from, _to);
    final spans = collectItems(events, widget.visible, _from, _to,
        everyone: widget.everyone,
        checkIns: widget.everyone || widget.visible.any((m) => m.id == Session.instance.user?.id)
            ? myChallengeDays.value
            : const []);

    // Flatten into heading + rows, only for days with something on.
    final rows = <Widget>[];
    for (var d = _from; d.isBefore(_to); d = addDays(d, 1)) {
      final items = itemsOn(spans, d);
      if (items.isEmpty) continue;
      final free = [for (final m in freeTonight(widget.crew, events, d)) m.id];
      final day = d;
      rows.add(Semantics(
        button: true,
        label: '${dayHeading(d)}, ${free.length} free tonight. Add something',
        excludeSemantics: true,
        child: InkWell(
          onTap: () => widget.onNew(day),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
            child: Row(children: [
              Expanded(child: Text(dayHeading(d), style: HuddleTheme.display(18))),
              FaceStack(free, size: 24, max: 5),
              const SizedBox(width: 6),
              Text('${free.length} free',
                  style: TextStyle(color: freeGreenText, fontWeight: FontWeight.w800, fontSize: 13)),
            ]),
          ),
        ),
      ));
      for (final item in items) {
        rows.add(ItemTile(item, day: d, onTap: item is EventItem ? () => widget.onOpen(item.event) : null));
      }
    }

    final Widget footer;
    if (error != null) {
      footer = ErrorRetry(error: error, onRetry: () {
        widget.onReload?.call();
        data.retry(_from, _to);
      });
    } else if (loading) {
      footer = const LoadingStrip();
    } else if (_months < _autoMonths) {
      // Reaching the end loads the next month.
      footer = Builder(builder: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _months++);
        });
        return const LoadingStrip();
      });
    } else {
      footer = Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: OutlinedButton(onPressed: () => setState(() => _months += 3), child: const Text('Show more')),
        ),
      );
    }

    return RefreshIndicator(
      color: Palette.ink,
      onRefresh: () {
        widget.onReload?.call();
        return data.refresh(_from, _to);
      },
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: rows.length + 2,
        itemBuilder: (context, i) {
          if (i < rows.length) return rows[i];
          if (i == rows.length) {
            return rows.isEmpty && !loading && error == null
                ? const EmptyNote('Nothing coming up', body: 'Quiet times. Start a plan and see who’s in.')
                : const SizedBox.shrink();
          }
          return footer;
        },
      ),
    );
  }
}

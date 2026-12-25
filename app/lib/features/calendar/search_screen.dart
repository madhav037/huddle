import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../events/event_detail_screen.dart';
import '../events/ui.dart';
import 'calendar_data.dart';
import 'calendar_items.dart';
import 'calendar_math.dart';

/// Events whose title, location or notes contain [query]. Busy blocks never match.
List<EventView> searchEvents(List<EventView> events, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return [];
  bool has(String? s) => s != null && s.toLowerCase().contains(q);
  return events.where((e) => !e.busy && (has(e.title) || has(e.location) || has(e.notes))).toList();
}

/// Search a year back to a year ahead of everything the viewer can see.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _maxResults = 200;
  final _query = TextEditingController();
  List<EventView>? _events;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final now = dateOnly(DateTime.now());
      final events = await fetchEvents(DateTime(now.year - 1, now.month, now.day), DateTime(now.year + 1, now.month, now.day));
      if (mounted) setState(() => _events = events);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _open(EventView e) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e.id, occurrenceStart: e.startsAt, occurrenceEnd: e.endsAt)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 18),
          decoration: InputDecoration(
            hintText: 'Search plans, places, notes',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(_query.clear),
                  ),
          ),
        ),
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_error != null) return Center(child: ErrorRetry(error: _error!, onRetry: _load));
    if (_events == null) return const Center(child: Loading());
    if (_query.text.trim().isEmpty) {
      return const EmptyNote('Find anything', body: 'Searches a year back and a year ahead.');
    }
    final today = dateOnly(DateTime.now());
    final hits = searchEvents(_events!, _query.text);
    if (hits.isEmpty) return const EmptyNote('No matches', body: 'Try another word?');
    final upcoming = hits.where((e) => !effectiveEnd(e).isBefore(today)).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final earlier = hits.where((e) => effectiveEnd(e).isBefore(today)).toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));

    final rows = <Widget>[];
    void section(String title, List<EventView> list) {
      if (list.isEmpty) return;
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
        child: Text(title, style: HuddleTheme.display(24)),
      ));
      DateTime? lastDay;
      for (final e in list.take(_maxResults)) {
        final d = dateOnly(e.startsAt);
        if (d != lastDay) {
          lastDay = d;
          rows.add(Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
            child: Text(dayHeading(d), style: const TextStyle(fontWeight: FontWeight.w700, color: Palette.inkSoft)),
          ));
        }
        rows.add(ItemTile(EventItem(e), day: d, onTap: () => _open(e)));
      }
    }

    section('Coming up', upcoming);
    section('Earlier', earlier);
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: rows);
  }
}

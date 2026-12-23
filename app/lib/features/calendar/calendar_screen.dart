import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../events/event_editor_screen.dart';
import '../events/ui.dart';
import '../profile/profile_screen.dart';
import '../widget/widget_service.dart';
import 'calendar_math.dart';
import 'day_screen.dart';

/// Everyone's events for [from, to), as the viewer may see them.
Future<List<EventView>> fetchEvents(DateTime from, DateTime to) async {
  String q(DateTime d) => Uri.encodeQueryComponent(d.toUtc().toIso8601String());
  final list = await Api.instance.get('/events?from=${q(from)}&to=${q(to)}') as List;
  return list.map((j) => EventView.fromJson(j as Map<String, dynamic>)).toList();
}

/// Me first, then the rest of the crew.
List<User> crew() {
  final s = Session.instance;
  return [if (s.user != null) s.user!, ...s.members.where((m) => m.id != s.user?.id)];
}

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static const _basePage = 1200; // months either side to swipe through
  static const _cellHeight = 64.0;
  final _base = DateTime(DateTime.now().year, DateTime.now().month);
  late final _pager = PageController(initialPage: _basePage);
  int _page = _basePage;
  DateTime _selected = dateOnly(DateTime.now());
  int? _only; // null = everyone, else one member's id

  final _events = <int, List<EventView>>{}; // by page
  final _errors = <int, Object>{};
  final _loading = <int>{};

  DateTime _monthOf(int page) => DateTime(_base.year, _base.month + page - _basePage);

  @override
  void initState() {
    super.initState();
    eventsChanged.addListener(_reloadAll);
    _load(_page);
  }

  @override
  void dispose() {
    eventsChanged.removeListener(_reloadAll);
    _pager.dispose();
    super.dispose();
  }

  void _reloadAll() {
    _events.clear();
    _load(_page);
  }

  Future<void> _load(int page) async {
    setState(() {
      _loading.add(page);
      _errors.remove(page);
    });
    final start = gridStart(_monthOf(page));
    // Session.restore leaves members empty if the server was asleep at start.
    if (Session.instance.members.isEmpty) Session.instance.refreshMembers().ignore();
    try {
      final events = await fetchEvents(start, addDays(start, 42));
      if (!mounted) return;
      setState(() => _events[page] = events);
      WidgetService.update(events);
    } catch (e) {
      if (mounted) setState(() => _errors[page] = e);
    } finally {
      if (mounted) setState(() => _loading.remove(page));
    }
  }

  List<User> _visible() => [for (final m in crew()) if (_only == null || m.id == _only) m];

  Future<void> _openDay(DateTime day) async {
    setState(() => _selected = day);
    await Navigator.push(context, MaterialPageRoute(
      builder: (_) => DayScreen(day: day, events: _events[_page], onlyUserId: _only),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final me = Session.instance.user;
    final month = _monthOf(_page);
    return ListenableBuilder(
      listenable: Session.instance,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          toolbarHeight: 64,
          title: Text.rich(TextSpan(children: [
            TextSpan(text: DateFormat('MMMM').format(month), style: HuddleTheme.display(34)),
            if (month.year != DateTime.now().year)
              TextSpan(text: '  ${month.year}', style: HuddleTheme.display(20, color: Palette.inkSoft)),
          ])),
          actions: [
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => _pager.previousPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
            ),
            IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => _pager.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
            ),
            if (me != null)
              IconButton(
                tooltip: 'Your profile',
                icon: Avatar(me.id, size: 34),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
              ),
            const SizedBox(width: 8),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: Palette.ink,
          foregroundColor: Palette.paper,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          onPressed: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => EventEditorScreen(initialDay: _selected))),
          icon: const Icon(Icons.add_rounded),
          label: Text('New on ${DateFormat('d MMM').format(_selected)}'),
        ),
        body: RefreshIndicator(
          color: Palette.ink,
          onRefresh: () {
            Session.instance.refreshMembers().ignore(); // fresh live statuses too
            return _load(_page);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              _filterChips(),
              const SizedBox(height: 8),
              _weekdayRow(),
              SizedBox(
                height: _cellHeight * 6,
                child: PageView.builder(
                  controller: _pager,
                  onPageChanged: (p) {
                    setState(() => _page = p);
                    if (!_events.containsKey(p)) _load(p);
                  },
                  itemBuilder: (_, p) => _monthGrid(p),
                ),
              ),
              if (_errors[_page] != null)
                ErrorRetry(error: _errors[_page]!, onRetry: () => _load(_page))
              else if (_loading.contains(_page) && !_events.containsKey(_page))
                const Center(child: Loading()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterChips() {
    final me = Session.instance.user;
    Widget chip(String label, int? id, {Color? dot}) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text(label),
            avatar: dot == null ? null : CircleAvatar(backgroundColor: dot, radius: 6),
            showCheckmark: false,
            selected: _only == id,
            selectedColor: Palette.ink,
            labelStyle: TextStyle(
                color: _only == id ? Palette.paper : Palette.ink, fontWeight: FontWeight.w700),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (_) => setState(() => _only = id),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(children: [
        chip('Everyone', null),
        if (me != null) chip('Me', me.id, dot: me.colorValue),
        for (final m in crew().skip(me == null ? 0 : 1)) chip(m.displayName, m.id, dot: m.colorValue),
      ]),
    );
  }

  Widget _weekdayRow() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          for (final d in const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])
            Expanded(
              child: Center(
                child: Text(d, style: const TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w600, fontSize: 12)),
              ),
            ),
        ]),
      );

  Widget _monthGrid(int page) {
    final month = _monthOf(page);
    final start = gridStart(month);
    final events = _events[page] ?? const <EventView>[];
    final visible = _visible();
    final today = dateOnly(DateTime.now());
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(children: [
        for (var w = 0; w < 6; w++)
          Expanded(
            child: Row(children: [
              for (var d = 0; d < 7; d++)
                Expanded(child: _dayCell(addDays(start, w * 7 + d), month, today, events, visible)),
            ]),
          ),
      ]),
    );
  }

  Widget _dayCell(DateTime day, DateTime month, DateTime today, List<EventView> events, List<User> visible) {
    final busy = <int>{for (final e in events) if (occursOn(e, day)) ...busyIds(e)};
    final dots = [for (final m in visible) if (busy.contains(m.id)) m];
    final inMonth = day.month == month.month;
    final isToday = day == today;
    final isSelected = day == _selected && !isToday;
    final names = dots.map((m) => m.displayName).join(', ');
    return Semantics(
      button: true,
      label: '${DateFormat('EEEE d MMMM').format(day)}${dots.isEmpty ? '' : ', busy: $names'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openDay(day),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isToday ? Palette.ink : null,
                shape: BoxShape.circle,
                border: isSelected ? Border.all(color: Palette.ink, width: 1.5) : null,
              ),
              child: Text('${day.day}',
                  style: HuddleTheme.display(17,
                      weight: FontWeight.w700,
                      color: isToday ? Palette.paper : (inMonth ? Palette.ink : Palette.busy))),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 2,
              runSpacing: 2,
              alignment: WrapAlignment.center,
              children: [
                for (final m in dots.take(8))
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: m.colorValue, shape: BoxShape.circle),
                  ),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

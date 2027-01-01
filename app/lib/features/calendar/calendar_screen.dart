import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../events/event_detail_screen.dart';
import '../events/event_editor_screen.dart';
import '../events/ui.dart';
import '../profile/profile_screen.dart';
import 'agenda_view.dart';
import 'calendar_data.dart';
import 'calendar_items.dart';
import '../challenges/challenge_model.dart';
import '../challenges/challenges_screen.dart';
import 'holidays.dart';
import 'calendar_math.dart';
import 'day_view.dart';
import 'month_view.dart';
import 'search_screen.dart';
import 'time_grid_view.dart';
import 'week_lanes_view.dart';

export 'calendar_data.dart' show fetchEvents, crew;

const _viewNames = {
  CalView.month: 'Month',
  CalView.week: 'Week',
  CalView.threeDay: '3 days',
  CalView.day: 'Day',
  CalView.agenda: 'Agenda',
};
const _viewIcons = {
  CalView.month: Icons.calendar_view_month_rounded,
  CalView.week: Icons.calendar_view_week_rounded,
  CalView.threeDay: Icons.view_week_outlined,
  CalView.day: Icons.calendar_view_day_rounded,
  CalView.agenda: Icons.view_agenda_outlined,
};

/// The day selected in the calendar; read by the app shell's + button.
final calendarSelectedDay = ValueNotifier<DateTime>(dateOnly(DateTime.now()));

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static const _prefKey = 'calendar_view';
  static const _basePage = 10000; // swipe this far either way
  final _data = CalendarData();
  CalView _view = CalView.month;
  DateTime _base = dateOnly(DateTime.now()); // the date page _basePage shows
  int _page = _basePage;
  PageController _pager = PageController(initialPage: _basePage);
  // Lives in calendarSelectedDay so the app shell's + button adds to the selected day.
  DateTime get _selected => calendarSelectedDay.value;
  set _selected(DateTime d) => calendarSelectedDay.value = d;
  int? _only; // null = everyone, else one member's id
  late final AppLifecycleListener _resume;
  int _jumps = 0; // part of the PageView key: a jump always rebuilds it at _basePage

  DateTime get _anchor => shiftPeriod(_view, _base, _page - _basePage);

  @override
  void initState() {
    super.initState();
    _data.addListener(_rebuild);
    holidaysChanged.addListener(_rebuild);
    eventsChanged.addListener(_data.clear);
    myChallengeDays.addListener(_rebuild);
    challengesChanged.addListener(_loadChallengeDays);
    _loadChallengeDays();
    _resume = AppLifecycleListener(onResume: _loadChallengeDays);
    // Session.restore leaves members empty if the server was asleep at start.
    if (Session.instance.members.isEmpty) Session.instance.refreshMembers().ignore();
    _restoreView();
  }

  @override
  void dispose() {
    _data.removeListener(_rebuild);
    holidaysChanged.removeListener(_rebuild);
    eventsChanged.removeListener(_data.clear);
    myChallengeDays.removeListener(_rebuild);
    challengesChanged.removeListener(_loadChallengeDays);
    _resume.dispose();
    _pager.dispose();
    super.dispose();
  }

  /// Quiet: challenges are extra, so a failure keeps what was there. Tried again on pull to
  /// refresh, on Retry, and when the app comes back to the front.
  Future<void> _loadChallengeDays() async {
    final today = dateOnly(DateTime.now());
    try {
      myChallengeDays.value = await loadChallengeDays(addDays(today, -400), addDays(today, 90));
    } catch (_) {}
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _restoreView() async {
    try {
      final name = (await SharedPreferences.getInstance()).getString(_prefKey);
      final v = CalView.values.where((v) => v.name == name).firstOrNull;
      if (v != null && mounted) _setView(v, save: false);
    } catch (_) {
      // No prefs (tests, odd platforms): keep Month.
    }
  }

  /// Show [day] in the current view, starting a fresh pager there.
  void _jump(DateTime day, {CalView? view}) {
    final old = _pager;
    setState(() {
      _view = view ?? _view;
      _base = dateOnly(day);
      _selected = dateOnly(day);
      _page = _basePage;
      _jumps++;
      _pager = PageController(initialPage: _basePage);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _setView(CalView v, {bool save = true}) {
    _jump(v == CalView.agenda ? DateTime.now() : _selected, view: v); // agenda starts today
    if (save) SharedPreferences.getInstance().then((p) => p.setString(_prefKey, v.name)).ignore();
  }

  void _onPage(int p) {
    setState(() {
      _page = p;
      final (from, to) = _view == CalView.month
          ? (_anchor, DateTime(_anchor.year, _anchor.month + 1))
          : periodRange(_view, _anchor);
      final today = dateOnly(DateTime.now());
      _selected = !today.isBefore(from) && today.isBefore(to) ? today : from;
    });
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _selected,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null) _jump(d);
  }

  List<User> _visible() => [for (final m in crew()) if (_only == null || m.id == _only) m];

  void _open(EventView e) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e.id, occurrenceStart: e.startsAt, occurrenceEnd: e.endsAt)));

  void _newAt(DateTime at) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => EventEditorScreen(initialDay: at)));

  /// A plan that evening: a plain day makes the editor default to 19:00–21:00.
  void _plan(DateTime day) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => EventEditorScreen(kind: 'plan', initialDay: dateOnly(day))));

  Future<void> _refresh(DateTime from, DateTime to) {
    Session.instance.refreshMembers().ignore(); // fresh live statuses too
    _loadChallengeDays();
    return _data.refresh(from, to);
  }

  Widget? _status(DateTime from, DateTime to) {
    final err = _data.errorIn(from, to);
    if (err != null) {
      return ErrorStrip(
        error: err,
        onRetry: () {
          _loadChallengeDays();
          _data.retry(from, to);
        },
      );
    }
    if (_data.loadingIn(from, to) && !_data.loadedIn(from, to)) return const LoadingStrip();
    return null;
  }

  String _title() {
    final a = _anchor;
    final now = DateTime.now();
    switch (_view) {
      case CalView.month:
        return DateFormat(a.year == now.year ? 'MMMM' : 'MMM yyyy').format(a);
      case CalView.day:
        return DateFormat(a.year == now.year ? 'EEE d MMM' : 'd MMM yyyy').format(a);
      case CalView.agenda:
        return 'Coming up';
      case CalView.week || CalView.threeDay:
        final end = addDays(a, daysShown(_view) - 1);
        final left = DateFormat(a.month == end.month ? 'd' : 'd MMM').format(a);
        return '$left – ${DateFormat('d MMM').format(end)}';
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Session.instance,
      builder: (context, _) {
        final me = Session.instance.user;
        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 64,
            titleSpacing: 8,
            title: Semantics(
              button: true,
              label: 'Jump to a date',
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _pickDate,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(_title(), style: HuddleTheme.display(30)),
                      ),
                    ),
                    Icon(Icons.expand_more_rounded, color: Palette.inkSoft),
                  ]),
                ),
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Today',
                icon: const Icon(Icons.today_rounded),
                onPressed: () => _jump(DateTime.now()),
              ),
              IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search_rounded),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen())),
              ),
              PopupMenuButton<CalView>(
                tooltip: 'Change view',
                icon: Icon(_viewIcons[_view]),
                color: Palette.paper,
                initialValue: _view,
                onSelected: _setView,
                itemBuilder: (_) => [
                  for (final v in CalView.values)
                    PopupMenuItem(
                      value: v,
                      child: Row(children: [
                        Icon(_viewIcons[v], color: Palette.ink),
                        const SizedBox(width: 12),
                        Text(_viewNames[v]!, style: TextStyle(fontWeight: v == _view ? FontWeight.w800 : FontWeight.w500)),
                      ]),
                    ),
                ],
              ),
              if (me != null)
                IconButton(
                  tooltip: 'Your profile',
                  icon: Avatar(me.id, size: 32),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
                ),
              const SizedBox(width: 4),
            ],
          ),
          // No FAB: the shell owns the + button; new things start from the day card and empty slots.
          body: Column(children: [
            _filterChips(),
            const SizedBox(height: 6),
            Expanded(
              child: _view == CalView.agenda
                  ? AgendaView(
                      key: ValueKey((_base, _jumps)),
                      start: _base,
                      data: _data,
                      visible: _visible(),
                      crew: crew(),
                      everyone: _only == null,
                      onOpen: _open,
                      onNew: _plan,
                      onReload: _loadChallengeDays)
                  : PageView.builder(
                      key: ValueKey((_view, _base, _jumps)),
                      controller: _pager,
                      onPageChanged: _onPage,
                      itemBuilder: (_, p) => _pageFor(p),
                    ),
            ),
          ]),
        );
      },
    );
  }

  Widget _pageFor(int page) {
    final anchor = shiftPeriod(_view, _base, page - _basePage);
    final (from, to) = periodRange(_view, anchor);
    _data.ensure(from, to);
    final events = _data.eventsIn(from, to);
    final spans = collectItems(events, _visible(), from, to,
        everyone: _only == null,
        checkIns: _only == null || _only == Session.instance.user?.id ? myChallengeDays.value : const []);
    final status = _status(from, to);
    Future<void> refresh() => _refresh(from, to);
    return switch (_view) {
      CalView.month => MonthPage(
          month: anchor,
          events: events,
          spans: spans,
          crew: crew(),
          onlyUserId: _only,
          selected: _selected,
          onSelect: (d) => setState(() => _selected = d),
          onOpen: _open,
          onPlan: _plan,
          onRefresh: refresh,
          status: status,
        ),
      CalView.week => WeekLanesPage(
          start: from,
          events: events,
          spans: spans,
          people: _visible(),
          crew: crew(),
          onOpen: _open,
          onNew: _plan,
          onOpenDay: (d) => _jump(d, view: CalView.day),
          onRefresh: refresh,
          status: status,
        ),
      CalView.day => DayPersonPage(
          day: from,
          events: events,
          spans: spans,
          people: _visible(),
          crew: crew(),
          onOpen: _open,
          onNewAt: _newAt,
          onPlan: _plan,
          onRefresh: refresh,
          status: status,
        ),
      _ => TimeGridPage(
          start: from,
          days: daysShown(_view),
          spans: spans,
          onOpen: _open,
          onNewAt: _newAt,
          onOpenDay: (d) => _jump(d, view: CalView.day),
          onRefresh: refresh,
          status: status,
        ),
    };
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
            labelStyle: TextStyle(color: _only == id ? Palette.paper : Palette.ink, fontWeight: FontWeight.w700),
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
}

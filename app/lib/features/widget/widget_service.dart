import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../calendar/calendar_data.dart' show crew;
import '../calendar/calendar_math.dart';
import '../calendar/free_finder.dart';
import '../calendar/holidays.dart';
import '../events/ui.dart' show eventColor;
import '../memories/memories_screen.dart' show agoLabel;
import '../reminders/reminder_service.dart';
import 'widget_tiles.dart';

/// Keeps the Android home-screen widgets up to date: the "upcoming" list, and
/// four pictures drawn in Flutter (widget_tiles.dart). They only ever show what
/// the API already returned to this viewer: busy blocks stay "Busy".
class WidgetService {
  static const _androidProvider = 'com.huddle.huddle.HuddleWidgetProvider';
  static bool _hooked = false;

  /// Called by the calendar after it loads events the viewer can see.
  /// [thisMonthLoaded]: the events cover all of the current month.
  static Future<void> update(List<EventView> visibleEvents, {bool thisMonthLoaded = false}) async {
    ReminderService.reschedule(); // same moments: app start, each calendar load, after edits
    // Android only: an iOS widget extension would cost a free Apple ID one of its 3 AltStore app slots.
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _hook();
    if (thisMonthLoaded && Session.instance.user != null) {
      final now = DateTime.now();
      _month = (DateTime(now.year, now.month), visibleEvents);
      _schedule();
    }
    // Only my own events and plans I'm invited to: friends' busy blocks would crowd it out.
    final me = Session.instance.user?.id;
    final mine = visibleEvents.where((e) => e.ownerId == me || (me != null && e.isAttendee(me))).toList();
    await _save(widgetItems(mine, DateTime.now(), Session.instance.colorOf));
  }

  static Future<void> _save(List<Map<String, Object?>> items) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await HomeWidget.saveWidgetData<String>('items', jsonEncode(items));
      await HomeWidget.updateWidget(qualifiedAndroidName: _androidProvider);
    } catch (e) {
      debugPrint('Widget update skipped: $e');
    }
  }

  // ---- Picture widgets ----

  static const _pictures = {
    'widget_free': 'FreeTonightWidgetProvider',
    'widget_next': 'NextPlanWidgetProvider',
    'widget_month': 'MiniMonthWidgetProvider',
    'widget_memory': 'MemoryWidgetProvider',
  };

  static (DateTime, List<EventView>)? _month; // the month it was loaded for, and events covering it
  static List<EventView>? _plans;
  static List<Media>? _media;
  static Timer? _timer;
  static bool _running = false;
  static int _generation = 0; // bumped on logout: drops a render already under way

  /// Called by the Plans tab with everything from today on (six months ahead).
  static void updatePlans(List<EventView> events) {
    _plans = events;
    _schedule();
  }

  /// Called by the Memories tab with the media of its first page.
  static void updateMemories(List<Media> media) {
    _media = media;
    _schedule();
  }

  static void _hook() {
    if (_hooked) return;
    _hooked = true;
    Session.instance.beforeLogout.add(() async {
      await _save(const []);
      await _clearPictures();
    });
    Session.instance.addListener(_schedule); // names, colours, a crew that loaded late
    holidaysChanged.addListener(_schedule);
    // Back in the app: a widget may have just been added, or the day has changed.
    AppLifecycleListener(onResume: _schedule);
  }

  /// Renders shortly after the last change, so the loads at app start make one render.
  static void _schedule() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _hook();
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), _renderAll);
  }

  static Future<void> _renderAll() async {
    if (_running) return _schedule();
    _running = true;
    final generation = _generation;
    try {
      final me = Session.instance.user?.id;
      if (me == null) return;
      final onScreen = [for (final w in await HomeWidget.getInstalledWidgets()) w.androidClassName ?? ''];
      final wanted = [
        for (final p in _pictures.entries)
          if (onScreen.any((c) => c.endsWith('.${p.value}'))) p.key,
      ];
      if (wanted.isEmpty) return;
      final fontsReady = await _loadFonts();
      for (final key in wanted) {
        if (generation != _generation) break;
        try {
          await _render(key, me, fontsReady);
        } catch (e) {
          debugPrint('$key skipped: $e'); // keep the old picture, try again next time
        }
      }
      if (generation != _generation) {
        await _wipe(); // logged out meanwhile
        _schedule(); // and maybe in again
      }
    } catch (e) {
      debugPrint('Widget pictures skipped: $e');
    } finally {
      _running = false;
    }
  }

  /// Draws one widget, unless its data is missing or nothing on it changed.
  static Future<void> _render(String key, int me, bool fontsReady) async {
    final now = DateTime.now(), today = dateOnly(now);
    final people = crew();
    // Without the whole month and the crew, everyone would look free.
    final loaded = _month;
    final month = loaded != null && loaded.$1 == DateTime(now.year, now.month) && Session.instance.members.isNotEmpty
        ? loaded.$2
        : null;
    final faces = [for (final m in people) (m.id, m.displayName, m.color)];
    var until = addDays(today, 1); // when the picture goes out of date
    final List<Object?> content; // everything the picture depends on
    final Size size;
    final String label; // read out by screen readers
    final Future<Widget> Function() draw;

    switch (key) {
      case 'widget_free':
        if (month == null) return;
        final free = [for (final m in freeTonight(people, month, today)) m.id];
        content = [free, for (final f in faces) ...[f.$1, f.$2, f.$3]];
        size = FreeTonightTile.size;
        label = '${free.length} of ${people.length} free tonight${free.isEmpty ? '' : ': ${free.map(Session.instance.nameOf).join(', ')}'}';
        draw = () async => FreeTonightTile(freeIds: free, total: people.length, day: today);
      case 'widget_month':
        if (month == null) return;
        final cells = monthCells(people, month, now);
        content = [for (final c in cells) ...[c.level, c.publicHoliday]];
        size = MiniMonthTile.size;
        label = '${DateFormat('MMMM').format(today)}: how busy the crew is each evening';
        draw = () async => MiniMonthTile(month: today, cells: cells);
      case 'widget_next':
        final plans = _plans;
        if (plans == null) return;
        final p = nextPlan(plans, me, now);
        final color = p == null ? Palette.tomato : eventColor(p);
        if (p != null && effectiveEnd(p).isBefore(until)) until = effectiveEnd(p);
        content = p == null
            ? const []
            : [p.title, p.startsAt, p.endsAt, countdown(p, now), color.toARGB32(), busyIds(p).toList(), for (final f in faces) ...[f.$1, f.$2, f.$3]];
        size = NextPlanTile.size;
        label = p == null ? 'Nothing planned yet' : '${p.title ?? 'Your plan'}, ${countdown(p, now)}';
        draw = () async => NextPlanTile(plan: p, now: now, color: color);
      default:
        final media = _media;
        if (media == null) return;
        final m = memoryPhoto(media, now);
        content = [m?.id, m?.url, m?.caption];
        size = MemoryTile.size;
        if (m == null) {
          label = 'No photos yet';
          draw = () async => const MemoryTile.empty();
        } else {
          final date = DateFormat('d MMM y').format(DateTime.parse(m.day));
          final caption = m.caption?.trim() ?? '';
          final title = isOnThisDay(m.day, now) ? agoLabel(m.day, now) : 'Latest photo';
          final sub = caption.isEmpty ? date : '$date · $caption';
          label = '$title, $sub';
          draw = () async => MemoryTile(photo: await _download(m.thumbUrl ?? m.url), title: title, sub: sub);
        }
    }

    final signature = [me, dayKey(today), ...content].join('|');
    if (signature == await HomeWidget.getWidgetData<String>('${key}_sig')) return;
    final ratio = ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 2;
    await HomeWidget.renderFlutterWidget(await draw(),
        key: key, logicalSize: size, pixelRatio: ratio.clamp(1.0, 2.5)); // sharp enough, easy on memory
    await HomeWidget.saveWidgetData<String>('${key}_label', label);
    await HomeWidget.saveWidgetData<String>('${key}_until', '${until.millisecondsSinceEpoch}');
    // Drawn in the fallback font (offline)? Leave it unsigned so the next load redraws it.
    await HomeWidget.saveWidgetData<String>('${key}_sig', fontsReady ? signature : '');
    await _redraw(key);
  }

  static Future<void> _redraw(String key) =>
      HomeWidget.updateWidget(qualifiedAndroidName: 'com.huddle.huddle.${_pictures[key]}');

  /// The render is a single frame, so the fonts must be in memory before it.
  static Future<bool> _loadFonts() async {
    try {
      HuddleTheme.display(20);
      GoogleFonts.figtree(fontWeight: FontWeight.w700);
      await GoogleFonts.pendingFonts().timeout(const Duration(seconds: 20));
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<ui.Image> _download(String url) async {
    final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw Exception('photo ${res.statusCode}');
    final codec = await ui.instantiateImageCodec(res.bodyBytes, targetWidth: 600);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  /// Logged out: no faces, plans or photos may stay on the home screen.
  static Future<void> _clearPictures() {
    _generation++;
    _timer?.cancel();
    _month = null;
    _plans = null;
    _media = null;
    return _wipe();
  }

  static Future<void> _wipe() async {
    for (final key in _pictures.keys) {
      try {
        await HomeWidget.saveWidgetData<String>(key, null); // deletes the PNG too
        await HomeWidget.saveWidgetData<String>('${key}_label', null);
        await HomeWidget.saveWidgetData<String>('${key}_sig', null);
        await _redraw(key);
      } catch (e) {
        debugPrint('$key not cleared: $e');
      }
    }
  }
}

/// Upcoming (not yet ended) items, soonest first. The native widget re-filters
/// by end time when it redraws, so a few spares are kept for when items pass.
List<Map<String, Object?>> widgetItems(List<EventView> events, DateTime now, Color Function(int ownerId) colorOf,
    {int limit = 8}) {
  final upcoming = events.where((e) => e.endsAt.isAfter(now)).toList()
    ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  return [
    for (final e in upcoming.take(limit))
      {
        'title': e.busy ? 'Busy' : (e.title ?? 'Busy'),
        'time': e.allDay ? 'All day' : DateFormat.Hm().format(e.startsAt),
        'start': e.startsAt.millisecondsSinceEpoch,
        'end': e.endsAt.millisecondsSinceEpoch,
        'color': (e.busy ? Palette.busy : (e.color != null ? parseHex(e.color) : colorOf(e.ownerId))).toARGB32(),
      },
  ];
}

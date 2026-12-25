import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../reminders/reminder_service.dart';

/// Pushes upcoming items to the home-screen widget. The widget only ever shows
/// what GET /events already returned to this viewer: busy blocks stay "Busy".
class WidgetService {
  static const _androidProvider = 'com.huddle.huddle.HuddleWidgetProvider';
  static bool _hooked = false;

  /// Called by the calendar after it loads events the viewer can see.
  static Future<void> update(List<EventView> visibleEvents) async {
    ReminderService.reschedule(); // same moments: app start, each calendar load, after edits
    // Android only: an iOS widget extension would cost a free Apple ID one of its 3 AltStore app slots.
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (!_hooked) {
      _hooked = true;
      Session.instance.beforeLogout.add(() => _save(const []));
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

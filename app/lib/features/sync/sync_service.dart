import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api.dart';
import '../events/ui.dart' show bumpEvents;

/// Imports the phone's calendars (Google / Samsung / Apple via the OS calendar
/// store) into POST /events/sync. Settings live in shared_preferences.
class SyncService {
  static const _enabledKey = 'sync_enabled';
  static const _calendarsKey = 'sync_calendar_ids';
  static const _lastKey = 'sync_last';

  static final _cal = DeviceCalendar.instance;

  static Future<bool> isEnabled() async => (await SharedPreferences.getInstance()).getBool(_enabledKey) ?? false;
  static Future<void> setEnabled(bool v) async => (await SharedPreferences.getInstance()).setBool(_enabledKey, v);

  static Future<List<String>> calendarIds() async =>
      (await SharedPreferences.getInstance()).getStringList(_calendarsKey) ?? const [];
  static Future<void> setCalendarIds(List<String> ids) async =>
      (await SharedPreferences.getInstance()).setStringList(_calendarsKey, ids);

  static Future<DateTime?> lastSync() async {
    final s = (await SharedPreferences.getInstance()).getString(_lastKey);
    return s == null ? null : DateTime.tryParse(s)?.toLocal();
  }

  /// Asks for calendar access if needed. Returns false when the user said no.
  static Future<bool> requestAccess() async =>
      await _cal.requestPermissions() == CalendarPermissionStatus.granted;

  static Future<List<Calendar>> phoneCalendars() async {
    if (!await requestAccess()) throw const SyncDenied();
    return (await _cal.listCalendars()).where((c) => !c.hidden).toList();
  }

  /// Called on app start; does nothing unless the user turned import on.
  /// Never prompts and never throws.
  static Future<void> syncIfEnabled() async {
    try {
      if (!await isEnabled()) return;
      if (await _cal.hasPermissions() != CalendarPermissionStatus.granted) return;
      await syncNow();
    } catch (e) {
      debugPrint('Calendar import skipped: $e');
    }
  }

  /// Reads the chosen calendars from 7 days ago to 60 days ahead and replaces
  /// this user's imported events in that window. Throws [SyncDenied] or [ApiException].
  static Future<DateTime> syncNow() async {
    if (!await requestAccess()) throw const SyncDenied();
    final ids = await calendarIds();
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day - 7);
    final to = DateTime(now.year, now.month, now.day + 60);
    // Empty selection still syncs, so the server removes what was imported before.
    final events = ids.isEmpty ? <Event>[] : await _cal.listEvents(from, to, calendarIds: ids);
    await Api.instance.post('/events/sync', {
      'from': from.toUtc().toIso8601String(),
      'to': to.toUtc().toIso8601String(),
      'events': syncPayload(events),
    });
    await (await SharedPreferences.getInstance()).setString(_lastKey, now.toUtc().toIso8601String());
    bumpEvents(); // Calendar and Plans reload
    return now;
  }
}

class SyncDenied implements Exception {
  const SyncDenied();
  @override
  String toString() => 'Huddle needs calendar access. Allow it in Settings and try again.';
}

/// Maps device events to the /events/sync payload. Cancelled events are
/// dropped; each recurring occurrence gets its own stable external_id.
List<Map<String, dynamic>> syncPayload(List<Event> events) {
  final seen = <String>{};
  final out = <Map<String, dynamic>>[];
  for (final e in events) {
    if (e.status == EventStatus.canceled) continue;
    final p = eventPayload(e);
    if (seen.add(p['external_id'] as String)) out.add(p);
  }
  return out;
}

Map<String, dynamic> eventPayload(Event e) {
  DateTime start = e.startDate;
  DateTime end = e.endDate;
  if (e.isAllDay) {
    // All-day dates float: keep the calendar day, stored as local midnight like the app's own all-day events.
    start = DateTime(start.year, start.month, start.day);
    end = DateTime(end.year, end.month, end.day);
    if (!end.isAfter(start)) end = DateTime(start.year, start.month, start.day + 1);
  } else if (!end.isAfter(start)) {
    end = start.add(const Duration(hours: 1));
  }
  final location = e.location?.trim();
  final title = e.title.trim();
  return {
    'external_id': e.isRecurring ? '${e.eventId}@${e.startDate.toUtc().millisecondsSinceEpoch}' : e.eventId,
    'title': title.isEmpty ? 'Busy' : title,
    'starts_at': start.toUtc().toIso8601String(),
    'ends_at': end.toUtc().toIso8601String(),
    'all_day': e.isAllDay,
    'location': (location == null || location.isEmpty) ? null : location,
  };
}

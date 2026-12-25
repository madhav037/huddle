import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/models.dart';
import '../../core/session.dart';
import '../calendar/calendar_screen.dart' show fetchEvents;

/// Local "starting soon" notifications for your own events and plans you're
/// going to. Works on Android and on AltStore iOS builds (no push needed).
class ReminderService {
  static const _leadKey = 'reminder_lead_minutes';
  static const defaultLead = 30;

  /// Off, 10 min, 30 min, 1 hour, 1 day (minutes; 0 = off).
  static const choices = <int>[0, 10, 30, 60, 1440];
  static const horizon = Duration(days: 14);
  static const maxPending = 64; // iOS keeps only 64 pending local notifications

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static Future<void>? _running;
  static bool _again = false;
  static bool _hooked = false;

  static Future<int> lead() async => (await SharedPreferences.getInstance()).getInt(_leadKey) ?? defaultLead;

  static Future<void> setLead(int minutes) async {
    await (await SharedPreferences.getInstance()).setInt(_leadKey, minutes);
    await reschedule();
  }

  /// Refetches the next 14 days and replaces the pending reminders. Safe to
  /// call often: overlapping calls collapse into one extra run. Never throws.
  static Future<void> reschedule() {
    if (kIsWeb) return Future.value();
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = () async {
      try {
        do {
          _again = false;
          await _rescheduleOnce();
        } while (_again);
      } catch (e) {
        debugPrint('Reminders skipped: $e');
      } finally {
        _running = null;
      }
    }();
  }

  static Future<void> _rescheduleOnce() async {
    if (!_hooked) {
      _hooked = true;
      Session.instance.beforeLogout.add(() async {
        if (_initialized) {
          for (final p in await _plugin.pendingNotificationRequests()) {
            await _plugin.cancel(id: p.id);
          }
        }
      });
    }
    final me = Session.instance.user?.id;
    final minutes = await lead();
    final wanted = <ReminderTarget>[];
    if (me != null && minutes > 0) {
      final now = DateTime.now();
      wanted.addAll(reminderTargets(await fetchEvents(now, now.add(horizon)), me, now, Duration(minutes: minutes)));
    }
    await _init(); // no prompt here, so turning reminders off can still cancel old ones
    if (wanted.isNotEmpty) await _askPermission();

    final keep = {for (final t in wanted) t.id};
    for (final p in await _plugin.pendingNotificationRequests()) {
      if (!keep.contains(p.id)) await _plugin.cancel(id: p.id);
    }
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final exact = await android?.canScheduleExactNotifications() ?? false;
    for (final t in wanted) {
      await _plugin.zonedSchedule(
        id: t.id,
        title: t.title,
        body: t.body,
        // An absolute instant in UTC fires at the right moment whatever the phone's zone.
        scheduledDate: tz.TZDateTime.from(t.at.toUtc(), tz.UTC),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('reminders', 'Reminders',
              channelDescription: 'Before your events and plans start',
              importance: Importance.high,
              priority: Priority.high),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  static Future<void> _init() async {
    if (_initialized) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_huddle'),
        iOS: DarwinInitializationSettings(
            requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
    );
    _initialized = true;
  }

  static bool _asked = false;
  static Future<void> _askPermission() async {
    if (_asked) return;
    _asked = true;
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, sound: true, badge: false);
  }
}

class ReminderTarget {
  final int id;
  final DateTime at;
  final String title;
  final String body;
  const ReminderTarget(this.id, this.at, this.title, this.body);
}

/// What to schedule: events I own or plans I'm going to, starting within
/// [ReminderService.horizon], whose reminder time is still ahead. One per
/// occurrence (repeats share an id, so the key is id+start), soonest first,
/// capped at [ReminderService.maxPending].
List<ReminderTarget> reminderTargets(List<EventView> events, int me, DateTime now, Duration lead) {
  final seen = <int>{};
  final out = <ReminderTarget>[];
  for (final e in events) {
    if (e.busy || e.source == 'device') continue; // the phone's own calendar already reminds
    if (e.ownerId != me && e.rsvpOf(me) != 'going') continue;
    if (!e.startsAt.isAfter(now) || e.startsAt.isAfter(now.add(ReminderService.horizon))) continue;
    // All-day: 9:00 on the day (or the day before for the 1-day option), not at midnight.
    final at = e.allDay
        ? DateTime(e.startsAt.year, e.startsAt.month, e.startsAt.day - (lead.inHours >= 24 ? 1 : 0), 9)
        : e.startsAt.subtract(lead);
    if (!at.isAfter(now)) continue;
    // Stable across launches (Object.hash isn't), so unchanged reminders keep their ids.
    final id = (e.id * 2654435761 + e.startsAt.millisecondsSinceEpoch ~/ 60000) & 0x7fffffff;
    if (!seen.add(id)) continue;
    final when = e.allDay
        ? (lead.inHours >= 24 ? 'Tomorrow' : 'Today')
        : '${lead.inHours >= 24 ? 'Tomorrow' : 'Starts'} at ${DateFormat.Hm().format(e.startsAt)}';
    final where = (e.location == null || e.location!.trim().isEmpty) ? '' : ' · ${e.location!.trim()}';
    out.add(ReminderTarget(id, at, e.title ?? 'Your plan', '$when$where'));
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out.take(ReminderService.maxPending).toList();
}

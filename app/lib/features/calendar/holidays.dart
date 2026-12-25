import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models.dart';

// Google's public "Holidays in India" calendar: public holidays plus festivals and
// observances, kept up to date by Google. Fetched once a week and cached on the phone.
const _feed = 'https://calendar.google.com/calendar/ical/en.indian%23holiday%40group.v.calendar.google.com/public/basic.ics';
const _cacheKey = 'holidays_v1';

/// Bumped when the holiday list changes, so the calendar redraws.
final holidaysChanged = ValueNotifier(0);
Map<String, (String, bool)> _feedDays = {}; // day key -> (name, is a public holiday)

/// The built-in table below until the feed has loaded once.

// Fallback until the feed loads. shortcut: static table, extend yearly (2026–2027 only). Eid dates follow the
// expected moon sighting in India and can move by a day. 2026 checked against the
// central-government list; 2027 lunar dates are published estimates.
const _holidays = <String, String>{
  '2026-01-26': 'Republic Day',
  '2026-02-15': 'Maha Shivaratri',
  '2026-03-04': 'Holi',
  '2026-03-21': 'Eid al-Fitr',
  '2026-04-03': 'Good Friday',
  '2026-05-01': 'Buddha Purnima',
  '2026-05-27': 'Eid al-Adha',
  '2026-08-15': 'Independence Day',
  '2026-08-28': 'Raksha Bandhan',
  '2026-09-04': 'Janmashtami',
  '2026-09-14': 'Ganesh Chaturthi',
  '2026-10-02': 'Gandhi Jayanti',
  '2026-10-20': 'Dussehra',
  '2026-11-08': 'Diwali',
  '2026-11-24': 'Guru Nanak Jayanti',
  '2026-12-25': 'Christmas',
  '2027-01-26': 'Republic Day',
  '2027-03-10': 'Eid al-Fitr',
  '2027-03-23': 'Holi',
  '2027-03-26': 'Good Friday',
  '2027-05-17': 'Eid al-Adha',
  '2027-05-20': 'Buddha Purnima',
  '2027-08-15': 'Independence Day',
  '2027-08-17': 'Raksha Bandhan',
  '2027-08-25': 'Janmashtami',
  '2027-09-04': 'Ganesh Chaturthi',
  '2027-10-02': 'Gandhi Jayanti',
  '2027-10-09': 'Dussehra',
  '2027-10-29': 'Diwali',
  '2027-11-14': 'Guru Nanak Jayanti',
  '2027-12-25': 'Christmas',
};

/// The holiday or festival on [day], if any.
String? holidayOn(DateTime day) => _feedDays.isEmpty ? _holidays[dayKey(day)] : _feedDays[dayKey(day)]?.$1;

/// Whether [day] is a public holiday (a day off), not just a festival or observance.
bool isPublicHoliday(DateTime day) => _feedDays.isEmpty ? _holidays.containsKey(dayKey(day)) : _feedDays[dayKey(day)]?.$2 ?? false;

/// Loads the cached list, then refreshes it from the feed if it is a week old.
Future<void> loadHolidays() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    var fetchedAt = DateTime(2000);
    if (raw != null) {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      fetchedAt = DateTime.parse(j['at'] as String);
      _apply({for (final e in (j['days'] as Map<String, dynamic>).entries) e.key: ((e.value as List)[0] as String, (e.value as List)[1] as bool)});
    }
    if (DateTime.now().difference(fetchedAt).inDays < 7) return;
    final res = await http.get(Uri.parse(_feed)).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) return;
    final days = parseHolidayIcs(utf8.decode(res.bodyBytes), fromYear: DateTime.now().year - 1);
    if (days.isEmpty) return;
    _apply(days);
    await prefs.setString(_cacheKey, jsonEncode({
      'at': DateTime.now().toIso8601String(),
      'days': {for (final e in days.entries) e.key: [e.value.$1, e.value.$2]},
    }));
  } catch (_) {
    // Offline or the feed changed shape: keep whatever list we already have.
  }
}

void _apply(Map<String, (String, bool)> days) {
  _feedDays = days;
  holidaysChanged.value++;
}

/// All-day entries of an iCalendar file, by day key. Two on one day are joined.
Map<String, (String, bool)> parseHolidayIcs(String ics, {int fromYear = 0}) {
  final lines = ics.replaceAll('\r\n', '\n').replaceAll(RegExp(r'\n[ \t]'), '').split('\n');
  final out = <String, (String, bool)>{};
  String? date, name;
  var public = false;
  for (final l in lines) {
    if (l == 'BEGIN:VEVENT') {
      date = name = null;
      public = false;
    } else if (l.startsWith('DTSTART;VALUE=DATE:') && l.length >= 27) {
      final d = l.substring(19, 27);
      date = '${d.substring(0, 4)}-${d.substring(4, 6)}-${d.substring(6, 8)}';
    } else if (l.startsWith('SUMMARY:')) {
      name = l.substring(8).replaceAll(r'\,', ',').replaceAll(r'\;', ';').trim();
    } else if (l.startsWith('DESCRIPTION:Public holiday')) {
      public = true;
    } else if (l == 'END:VEVENT' && date != null && name != null && int.parse(date.substring(0, 4)) >= fromYear) {
      final had = out[date];
      out[date] = had == null ? (name, public) : ('${had.$1} · $name', had.$2 || public);
    }
  }
  return out;
}

import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/features/calendar/holidays.dart';

void main() {
  test('parses all-day holidays, folded lines, public flag and same-day joins', () {
    const ics = 'BEGIN:VCALENDAR\r\n'
        'BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20270114\r\nDESCRIPTION:Observance\\nTo hide observances\\, go to Google Calendar Setting\r\n s > Holidays in India\r\nSUMMARY:Makar Sankranti\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20270114\r\nDESCRIPTION:Public holiday\r\nSUMMARY:Pongal\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20270126\r\nDESCRIPTION:Public holiday\r\nSUMMARY:Republic Day\\, India\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20200126\r\nDESCRIPTION:Public holiday\r\nSUMMARY:Old\r\nEND:VEVENT\r\n'
        'END:VCALENDAR\r\n';
    final d = parseHolidayIcs(ics, fromYear: 2025);
    expect(d['2027-01-14'], ('Makar Sankranti · Pongal', true));
    expect(d['2027-01-26'], ('Republic Day, India', true));
    expect(d.containsKey('2020-01-26'), false);
  });

  test('falls back to the built-in table before the feed loads', () {
    expect(holidayOn(DateTime(2026, 12, 25)), 'Christmas');
    expect(isPublicHoliday(DateTime(2026, 12, 25)), true);
    expect(holidayOn(DateTime(2026, 12, 24)), isNull);
  });
}

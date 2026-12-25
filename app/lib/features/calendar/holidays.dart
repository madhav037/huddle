import '../../core/models.dart';

// shortcut: static table, extend yearly (2026–2027 only). Eid dates follow the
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

/// The holiday on [day], if any.
String? holidayOn(DateTime day) => _holidays[dayKey(day)];

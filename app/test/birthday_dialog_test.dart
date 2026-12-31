import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/features/profile/birthday_dialog.dart';

void main() {
  final f = DateSlashFormatter();
  String type(String chars, [String start = '']) {
    var v = TextEditingValue(text: start);
    for (final c in chars.split('')) {
      v = f.formatEditUpdate(v, TextEditingValue(text: v.text + c));
    }
    return v.text;
  }

  String backspace(String text) =>
      f.formatEditUpdate(TextEditingValue(text: text), TextEditingValue(text: text.substring(0, text.length - 1))).text;

  test('slashes appear after the day and the month', () {
    expect(type('0'), '0');
    expect(type('09'), '09/');
    expect(type('0907'), '09/07/');
    expect(type('09072001'), '09/07/2001');
    expect(type('090720019'), '09/07/2001'); // stops at 8 digits
    expect(type('09/07/2001'), '09/07/2001'); // typed slashes are fine too
  });

  test('a separator after a single digit pads it with a zero', () {
    expect(type('9/'), '09/');
    expect(type('9/7/2005'), '09/07/2005');
    expect(type('9-7-2005'), '09/07/2005');
    expect(type('09/7.2005'), '09/07/2005');
  });

  test('backspace never gets stuck on a slash', () {
    expect(backspace('09/'), '0');
    expect(backspace('09/07/'), '09/0');
    expect(backspace('09/07/2'), '09/07');
  });

  test('parses real DD/MM/YYYY dates only', () {
    expect(parseDmy('09/07/2001'), DateTime(2001, 7, 9));
    expect(parseDmy('31/02/2001'), isNull);
    expect(parseDmy('00/05/2001'), isNull);
    expect(parseDmy('9/7/2001'), isNull);
    expect(parseDmy('09/07/'), isNull);
  });
}

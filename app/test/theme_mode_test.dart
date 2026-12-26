import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/theme.dart';
import 'package:huddle/features/profile/profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('parse and isDarkFor', () {
    expect(ThemeSetting.parse(null), ThemeMode.system);
    expect(ThemeSetting.parse('dark'), ThemeMode.dark);
    expect(ThemeSetting.parse('junk'), ThemeMode.system);
    expect(ThemeSetting.isDarkFor(ThemeMode.system, Brightness.dark), isTrue);
    expect(ThemeSetting.isDarkFor(ThemeMode.light, Brightness.dark), isFalse);
    expect(ThemeSetting.isDarkFor(ThemeMode.dark, Brightness.light), isTrue);
  });

  test('palette follows the dark flag and themes build', () {
    Palette.dark = false;
    final lightPaper = Palette.paper;
    final dark = HuddleTheme.dark();
    expect(dark.brightness, Brightness.dark);
    expect(Palette.dark, isFalse); // building a theme does not leak state
    Palette.dark = true;
    expect(Palette.paper, isNot(lightPaper));
    Palette.dark = false;
  });

  testWidgets('selector persists the choice', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ThemeModeTile())));
    await tester.tap(find.text('Dark'));
    await tester.pump();
    expect(ThemeSetting.instance.mode, ThemeMode.dark);
    expect((await SharedPreferences.getInstance()).getString('theme_mode'), 'dark');
    await ThemeSetting.instance.set(ThemeMode.system);
  });
}

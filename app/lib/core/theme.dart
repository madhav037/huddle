import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Huddle look: warm paper, ink-black type, each friend's colour as accent.
/// Chunky display type for dates/headings; solid colour slabs for events;
/// hidden ("busy") slots are hatched grey. No gradients, no glass.
class Palette {
  /// Set by the app when the dark theme is active (see ThemeSetting).
  static bool dark = false;
  static Color _p(int light, int dk) => Color(dark ? dk : light);

  static Color get paper => _p(0xFFF6F1E7, 0xFF1C1A17);
  static Color get paperDeep => _p(0xFFEDE5D6, 0xFF26231F);
  static Color get ink => _p(0xFF161412, 0xFFF1EBDD);
  static Color get inkSoft => _p(0xFF5B554D, 0xFFB3AB9D);
  static Color get line => _p(0xFFD9CFBE, 0xFF3D382F);
  static Color get busy => _p(0xFFB9B1A4, 0xFF5C564C);
  static const tomato = Color(0xFFE8553D); // app accent / primary actions
  static const danger = Color(0xFFC0392B);

  /// Friend colours offered when the admin creates someone.
  static const friendColors = <Color>[
    Color(0xFFE8553D), Color(0xFFF2A541), Color(0xFF3E8E5E), Color(0xFF2F6FDE),
    Color(0xFF8E5BD8), Color(0xFFE0609E), Color(0xFF1C9C9C), Color(0xFF7A8F2B),
    Color(0xFFB5642E), Color(0xFF4B5563), Color(0xFFD4B21E), Color(0xFF0E7490),
  ];
}

class HuddleTheme {
  static TextStyle display(double size, {Color? color, FontWeight weight = FontWeight.w800}) =>
      GoogleFonts.bricolageGrotesque(fontSize: size, fontWeight: weight, color: color ?? Palette.ink, height: 1.0, letterSpacing: -0.5);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final isDark = b == Brightness.dark;
    final prev = Palette.dark;
    Palette.dark = isDark; // theme colours read the palette
    try {
      return _themeFor(b, isDark);
    } finally {
      Palette.dark = prev;
    }
  }

  static ThemeData _themeFor(Brightness b, bool isDark) {
    final base = ThemeData(useMaterial3: true, brightness: b);
    final body = GoogleFonts.figtreeTextTheme(base.textTheme).apply(bodyColor: Palette.ink, displayColor: Palette.ink);
    return base.copyWith(
      scaffoldBackgroundColor: Palette.paper,
      colorScheme: ColorScheme(
        brightness: b,
        primary: Palette.ink,
        onPrimary: Palette.paper,
        secondary: Palette.tomato,
        onSecondary: Colors.white,
        onError: Colors.white,
        surface: Palette.paper,
        onSurface: Palette.ink,
        error: Palette.danger,
        outline: Palette.line,
      ),
      textTheme: body.copyWith(
        headlineLarge: display(34),
        headlineMedium: display(26),
        headlineSmall: display(21),
        titleLarge: display(19, weight: FontWeight.w700),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Palette.paper,
        foregroundColor: Palette.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: display(24),
      ),
      dividerTheme: DividerThemeData(color: Palette.line, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.6),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Palette.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Palette.line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Palette.ink, width: 2)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: Palette.ink,
          foregroundColor: Palette.paper,
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: Palette.ink,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: Palette.ink, width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: Palette.paper,
        side: BorderSide(color: Palette.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Palette.paperDeep,
        indicatorColor: Palette.ink,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? Palette.paper : Palette.ink),
        ),
        labelTextStyle: WidgetStatePropertyAll(GoogleFonts.figtree(fontWeight: FontWeight.w700, fontSize: 12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: Palette.paper,
        showDragHandle: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
    );
  }
}

/// The user's Light / Dark / System choice, kept on this device only.
class ThemeSetting extends ChangeNotifier {
  ThemeSetting._();
  static final instance = ThemeSetting._();
  static const _key = 'theme_mode';

  ThemeMode mode = ThemeMode.system;

  static ThemeMode parse(String? v) => ThemeMode.values.firstWhere((m) => m.name == v, orElse: () => ThemeMode.system);

  /// Whether dark colours apply for [mode] given the phone's [platform] brightness.
  static bool isDarkFor(ThemeMode mode, Brightness platform) =>
      mode == ThemeMode.dark || (mode == ThemeMode.system && platform == Brightness.dark);

  Future<void> load() async {
    try {
      mode = parse((await SharedPreferences.getInstance()).getString(_key));
    } catch (_) {}
  }

  Future<void> set(ThemeMode m) async {
    if (m == mode) return;
    mode = m;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setString(_key, m.name);
    } catch (_) {}
  }
}

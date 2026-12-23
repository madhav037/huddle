import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Huddle look: warm paper, ink-black type, each friend's colour as accent.
/// Chunky display type for dates/headings; solid colour slabs for events;
/// hidden ("busy") slots are hatched grey. No gradients, no glass.
class Palette {
  static const paper = Color(0xFFF6F1E7);
  static const paperDeep = Color(0xFFEDE5D6);
  static const ink = Color(0xFF161412);
  static const inkSoft = Color(0xFF5B554D);
  static const line = Color(0xFFD9CFBE);
  static const busy = Color(0xFFB9B1A4);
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
  static TextStyle display(double size, {Color color = Palette.ink, FontWeight weight = FontWeight.w800}) =>
      GoogleFonts.bricolageGrotesque(fontSize: size, fontWeight: weight, color: color, height: 1.0, letterSpacing: -0.5);

  static ThemeData light() {
    final base = ThemeData(useMaterial3: true, brightness: Brightness.light);
    final body = GoogleFonts.figtreeTextTheme(base.textTheme).apply(bodyColor: Palette.ink, displayColor: Palette.ink);
    return base.copyWith(
      scaffoldBackgroundColor: Palette.paper,
      colorScheme: const ColorScheme.light(
        primary: Palette.ink,
        onPrimary: Palette.paper,
        secondary: Palette.tomato,
        onSecondary: Colors.white,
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
      dividerTheme: const DividerThemeData(color: Palette.line, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.6),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Palette.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Palette.line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Palette.ink, width: 2)),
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
          side: const BorderSide(color: Palette.ink, width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: Palette.paper,
        side: const BorderSide(color: Palette.line),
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
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Palette.paper,
        showDragHandle: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
    );
  }
}

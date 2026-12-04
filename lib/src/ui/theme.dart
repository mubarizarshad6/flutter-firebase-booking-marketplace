import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';

/// Colors beyond the Material scheme.
@immutable
class HandyColors extends ThemeExtension<HandyColors> {
  const HandyColors({
    required this.background,
    required this.muted,
    required this.border,
    required this.primarySoft,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
  });

  final Color background;
  final Color muted;
  final Color border;
  final Color primarySoft;
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;

  @override
  HandyColors copyWith() => this;

  @override
  HandyColors lerp(HandyColors? other, double t) => t < 0.5 ? this : (other ?? this);
}

const _light = HandyColors(
  background: Color(0xFFF2F4F1),
  muted: Color(0xFF5F6B66),
  border: Color(0xFFDCE2DE),
  primarySoft: Color(0xFFDDEBE6),
  success: Color(0xFF2F855A),
  successSoft: Color(0xFFDDF1E5),
  warning: Color(0xFF9A6408),
  warningSoft: Color(0xFFFBEFD5),
  danger: Color(0xFFB4362A),
  dangerSoft: Color(0xFFF9E1DE),
);

const _dark = HandyColors(
  background: Color(0xFF0F1513),
  muted: Color(0xFF9AA8A2),
  border: Color(0xFF2A3531),
  primarySoft: Color(0xFF1D3A33),
  success: Color(0xFF63C48F),
  successSoft: Color(0xFF173226),
  warning: Color(0xFFE3B456),
  warningSoft: Color(0xFF3A2F14),
  danger: Color(0xFFF08A7C),
  dangerSoft: Color(0xFF3D1C18),
);

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final c = dark ? _dark : _light;
  final ink = dark ? const Color(0xFFE6ECE9) : const Color(0xFF1B2420);
  final primary = dark ? const Color(0xFF6FC2AC) : const Color(0xFF1E5B4F);
  final surface = dark ? const Color(0xFF18201D) : Colors.white;

  final scheme = ColorScheme(
    brightness: brightness,
    primary: primary,
    onPrimary: dark ? const Color(0xFF0F1513) : Colors.white,
    secondary: primary,
    onSecondary: dark ? const Color(0xFF0F1513) : Colors.white,
    error: c.danger,
    onError: Colors.white,
    surface: surface,
    onSurface: ink,
    surfaceContainerHighest: c.primarySoft,
    outline: c.border,
    outlineVariant: c.border,
  );

  // Figtree, bundled. Modular scale on a 16px body.
  TextStyle t(double size, FontWeight weight, {double height = 1.35, double spacing = 0}) =>
      TextStyle(fontFamily: 'Figtree', fontSize: size, fontWeight: weight, height: height, letterSpacing: spacing, color: ink);

  final text = TextTheme(
    displaySmall: t(32, FontWeight.w700, height: 1.15, spacing: -0.6),
    headlineSmall: t(24, FontWeight.w700, height: 1.2, spacing: -0.3),
    titleLarge: t(20, FontWeight.w600, height: 1.25),
    titleMedium: t(17, FontWeight.w600),
    titleSmall: t(15, FontWeight.w600),
    bodyLarge: t(16, FontWeight.w400, height: 1.45),
    bodyMedium: t(15, FontWeight.w400, height: 1.45),
    bodySmall: t(13, FontWeight.w400).copyWith(color: c.muted),
    labelLarge: t(15, FontWeight.w600),
    labelMedium: t(13, FontWeight.w600),
    labelSmall: t(12, FontWeight.w600, spacing: 0.1),
  );

  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Figtree',
    textTheme: text,
    scaffoldBackgroundColor: c.background,
    extensions: [c],
    appBarTheme: AppBarTheme(
      backgroundColor: c.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleMedium,
      foregroundColor: ink,
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        shape: rounded,
        textStyle: text.labelLarge?.copyWith(fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        shape: rounded,
        side: BorderSide(color: c.border, width: 1.5),
        foregroundColor: ink,
        textStyle: text.labelLarge?.copyWith(fontSize: 16),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(textStyle: text.labelLarge, foregroundColor: primary),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: primary, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      indicatorColor: c.primarySoft,
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStatePropertyAll(text.labelSmall),
      height: 68,
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide(color: c.border),
      labelStyle: text.labelMedium,
      backgroundColor: surface,
      selectedColor: primary,
      secondaryLabelStyle: text.labelMedium?.copyWith(color: scheme.onPrimary),
      checkmarkColor: scheme.onPrimary,
    ),
    dividerTheme: DividerThemeData(color: c.border, space: 1, thickness: 1),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: rounded),
  );
}

extension ThemeX on BuildContext {
  HandyColors get colors => Theme.of(this).extension<HandyColors>()!;
  TextTheme get text => Theme.of(this).textTheme;
  ColorScheme get scheme => Theme.of(this).colorScheme;
}

/// Category tints for avatars and chips.
({Color bg, Color fg, IconData icon}) categoryStyle(BuildContext context, Category category) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (category) {
    Category.cleaning => (
      bg: dark ? const Color(0xFF1D3A33) : const Color(0xFFD7EDE6),
      fg: dark ? const Color(0xFF8FD3BF) : const Color(0xFF1E5B4F),
      icon: Icons.cleaning_services_outlined,
    ),
    Category.handyman => (
      bg: dark ? const Color(0xFF232A47) : const Color(0xFFE3E6F3),
      fg: dark ? const Color(0xFFAEB8EE) : const Color(0xFF34407A),
      icon: Icons.handyman_outlined,
    ),
    Category.dogWalking => (
      bg: dark ? const Color(0xFF3A3018) : const Color(0xFFF6EBD3),
      fg: dark ? const Color(0xFFE8C97A) : const Color(0xFF7A5A12),
      icon: Icons.pets_outlined,
    ),
  };
}

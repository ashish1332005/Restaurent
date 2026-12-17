import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

abstract final class HospitalityColors {
  static const saffron = Color(0xFFD92D20);
  static const saffronDark = Color(0xFFB42318);
  static const turmeric = Color(0xFFD97706);
  static const leaf = Color(0xFF15803D);
  static const ink = Color(0xFF111827);
  static const mutedInk = Color(0xFF6B7280);
  static const canvas = Color(0xFFF6F7F9);
  static const surface = Colors.white;
  static const softSaffron = Color(0xFFFEF2F2);
  static const softLeaf = Color(0xFFECFDF5);
  static const outline = Color(0xFFE5E7EB);
  static const danger = Color(0xFFDC2626);
}

abstract final class HospitalitySpace {
  static const xxs = 4.0, xs = 8.0, sm = 12.0, md = 16.0;
  static const lg = 24.0, xl = 32.0, xxl = 48.0;
}

abstract final class HospitalityRadius {
  static const small = 8.0, medium = 12.0, large = 16.0, pill = 999.0;
}

abstract final class HospitalityTheme {
  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: HospitalityColors.saffron,
      primary: HospitalityColors.saffron,
      secondary: HospitalityColors.leaf,
      surface: HospitalityColors.surface,
      error: HospitalityColors.danger,
      outline: HospitalityColors.outline,
    );
    final base = GoogleFonts.interTextTheme();
    final text = base.copyWith(
      displaySmall: GoogleFonts.inter(
        fontSize: 28,
        height: 1.15,
        letterSpacing: -0.5,
        fontWeight: FontWeight.w800,
        color: HospitalityColors.ink,
      ),
      headlineMedium: GoogleFonts.inter(
        fontSize: 24,
        height: 1.2,
        letterSpacing: -0.4,
        fontWeight: FontWeight.w800,
        color: HospitalityColors.ink,
      ),
      headlineSmall: GoogleFonts.inter(
        fontSize: 20,
        letterSpacing: -0.3,
        fontWeight: FontWeight.w800,
        color: HospitalityColors.ink,
      ),
      titleLarge: GoogleFonts.inter(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: HospitalityColors.ink,
      ),
      titleMedium: GoogleFonts.inter(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: HospitalityColors.ink,
      ),
      bodyLarge: GoogleFonts.inter(
        fontSize: 15,
        height: 1.45,
        color: HospitalityColors.ink,
      ),
      bodyMedium: GoogleFonts.inter(
        fontSize: 13.5,
        height: 1.45,
        color: HospitalityColors.ink,
      ),
      bodySmall: GoogleFonts.inter(
        fontSize: 12,
        height: 1.4,
        color: HospitalityColors.mutedInk,
      ),
      labelLarge: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700),
    );
    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(HospitalityRadius.small),
    );
    OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(HospitalityRadius.small),
          borderSide: BorderSide(color: color, width: width),
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: HospitalityColors.canvas,
      textTheme: text,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        backgroundColor: HospitalityColors.surface,
        foregroundColor: HospitalityColors.ink,
        titleTextStyle: text.titleLarge,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: HospitalityColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HospitalityRadius.medium),
          side: const BorderSide(color: HospitalityColors.outline),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF9FAFB),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        labelStyle: const TextStyle(
          color: HospitalityColors.mutedInk,
          fontSize: 13,
        ),
        hintStyle: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 13),
        prefixIconColor: HospitalityColors.mutedInk,
        suffixIconColor: HospitalityColors.mutedInk,
        border: inputBorder(const Color(0xFFD1D5DB)),
        enabledBorder: inputBorder(const Color(0xFFD1D5DB)),
        focusedBorder: inputBorder(HospitalityColors.saffron, 1.5),
        errorBorder: inputBorder(HospitalityColors.danger),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(44, 42),
          elevation: 0,
          foregroundColor: Colors.white,
          backgroundColor: HospitalityColors.saffron,
          disabledBackgroundColor: HospitalityColors.outline,
          shape: rounded,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          textStyle: text.labelLarge,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 42),
          backgroundColor: HospitalityColors.saffron,
          foregroundColor: Colors.white,
          shape: rounded,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 42),
          foregroundColor: HospitalityColors.ink,
          side: const BorderSide(color: Color(0xFFD1D5DB)),
          shape: rounded,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: HospitalityColors.saffron,
          minimumSize: const Size(40, 38),
          shape: rounded,
          textStyle: text.labelLarge,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: HospitalityColors.surface,
        selectedColor: HospitalityColors.softSaffron,
        side: const BorderSide(color: HospitalityColors.outline),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HospitalityRadius.small),
        ),
        labelStyle: text.bodySmall?.copyWith(fontWeight: FontWeight.w600),
      ),
      dialogTheme: DialogThemeData(
        elevation: 6,
        backgroundColor: HospitalityColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HospitalityRadius.medium),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: HospitalityColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: HospitalityColors.softSaffron,
        surfaceTintColor: Colors.transparent,
        iconTheme: WidgetStatePropertyAll(
          IconThemeData(color: HospitalityColors.ink),
        ),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(color: HospitalityColors.ink, fontWeight: FontWeight.w600),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: HospitalityColors.ink,
        contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
        shape: rounded,
      ),
      dividerTheme: const DividerThemeData(
        color: HospitalityColors.outline,
        thickness: 1,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: HospitalityColors.saffron,
      ),
    );
  }
}

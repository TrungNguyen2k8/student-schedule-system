import 'package:flutter/material.dart';

class AppTheme {
  AppTheme._();

  static const Color primarySeed = Color(0xFF2563EB);
  static const Color upcomingHighlightLight = Color(0xFFF59E0B);
  static const Color upcomingHighlightDark = Color(0xFFFBBF24);
  static const String examColorHex = '#D32F2F';
  static const Color examColor = Color(0xFFD32F2F);

  // Strictly non-red colors so red (#D32F2F) is reserved exclusively for exams.
  static const List<Color> coursePalette = [
    Color(0xFF3B82F6), // Blue
    Color(0xFF10B981), // Emerald
    Color(0xFFF59E0B), // Amber
    Color(0xFF8B5CF6), // Violet
    Color(0xFF06B6D4), // Cyan
    Color(0xFF6366F1), // Indigo
    Color(0xFF14B8A6), // Teal
    Color(0xFF84CC16), // Lime
    Color(0xFF0EA5E9), // Sky
    Color(0xFF22C55E), // Green
    Color(0xFFA855F7), // Purple
    Color(0xFFEAB308), // Yellow
    Color(0xFF1D4ED8), // Deep Blue
    Color(0xFF059669), // Deep Emerald
    Color(0xFF0891B2), // Deep Cyan
    Color(0xFF4F46E5), // Deep Indigo
    Color(0xFF65A30D), // Deep Lime
    Color(0xFF7C3AED), // Deep Violet
    Color(0xFFCA8A04), // Deep Amber
    Color(0xFF475569), // Slate
  ];

  static ThemeData get lightTheme {
    final scheme = ColorScheme.fromSeed(
      seedColor: primarySeed,
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF8FAFC),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
    );
  }

  static ThemeData get darkTheme {
    final scheme = ColorScheme.fromSeed(
      seedColor: primarySeed,
      brightness: Brightness.dark,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF0F172A),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
    );
  }

  static final RegExp _hex6Regex = RegExp(r'^[0-9A-F]{6}$');

  static String normalizeHex(String hex) {
    var cleaned = hex.replaceAll('#', '').trim().toUpperCase();
    if (cleaned.length == 8) {
      cleaned = cleaned.substring(2);
    }
    if (cleaned.length == 6 && _hex6Regex.hasMatch(cleaned)) {
      return '#$cleaned';
    }
    return '#2563EB';
  }

  static Color parseHexColor(String hex) {
    final cleaned = hex.replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    } else if (cleaned.length == 8) {
      final value = int.tryParse(cleaned, radix: 16);
      if (value != null) return Color(value);
    }
    return primarySeed;
  }

  static String colorToHex(Color color) {
    final rgb = color.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }
}

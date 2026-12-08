import 'package:ai_interview/session/session_state.dart';
import 'package:flutter/material.dart';

/// Mode-specific visual accent palette: Teal/Emerald for Coach mode and
/// Indigo/Violet for Model Answers mode.
class ModePalette {
  const ModePalette({
    required this.primary,
    required this.onPrimary,
    required this.container,
    required this.onContainer,
    required this.border,
    required this.gradient,
    required this.tagline,
  });

  factory ModePalette.of(BuildContext context, PracticeMode mode) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return switch ((mode, isDark)) {
      (PracticeMode.coach, false) => const ModePalette(
        primary: Color(0xFF0F766E),
        onPrimary: Colors.white,
        container: Color(0xFFCCFBF1),
        onContainer: Color(0xFF115E59),
        border: Color(0xFF5EEAD4),
        gradient: [Color(0xFF0F766E), Color(0xFF14B8A6)],
        tagline: 'Voice & 1–10 Score',
      ),
      (PracticeMode.coach, true) => const ModePalette(
        primary: Color(0xFF2DD4BF),
        onPrimary: Color(0xFF042F2E),
        container: Color(0xFF134E4A),
        onContainer: Color(0xFFCCFBF1),
        border: Color(0xFF0D9488),
        gradient: [Color(0xFF115E59), Color(0xFF0D9488)],
        tagline: 'Voice & 1–10 Score',
      ),
      (PracticeMode.model, false) => const ModePalette(
        primary: Color(0xFF4F46E5),
        onPrimary: Colors.white,
        container: Color(0xFFE0E7FF),
        onContainer: Color(0xFF312E81),
        border: Color(0xFFA5B4FC),
        gradient: [Color(0xFF4338CA), Color(0xFF6366F1)],
        tagline: 'Live Teleprompter · CV',
      ),
      (PracticeMode.model, true) => const ModePalette(
        primary: Color(0xFF818CF8),
        onPrimary: Color(0xFF1E1B4B),
        container: Color(0xFF312E81),
        onContainer: Color(0xFFE0E7FF),
        border: Color(0xFF6366F1),
        gradient: [Color(0xFF3730A3), Color(0xFF4F46E5)],
        tagline: 'Live Teleprompter · CV',
      ),
    };
  }

  final Color primary;
  final Color onPrimary;
  final Color container;
  final Color onContainer;
  final Color border;
  final List<Color> gradient;
  final String tagline;
}

/// Semantic colors for scores and status feedback (Emerald / Amber / Rose).
class SemanticColors {
  const SemanticColors({
    required this.background,
    required this.foreground,
    required this.accent,
  });

  factory SemanticColors.forScore(BuildContext context, double score) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (score >= 7) {
      return isDark
          ? const SemanticColors(
              background: Color(0xFF064E3B),
              foreground: Color(0xFFA7F3D0),
              accent: Color(0xFF34D399),
            )
          : const SemanticColors(
              background: Color(0xFFD1FAE5),
              foreground: Color(0xFF065F46),
              accent: Color(0xFF10B981),
            );
    }
    if (score >= 5) {
      return isDark
          ? const SemanticColors(
              background: Color(0xFF78350F),
              foreground: Color(0xFFFDE68A),
              accent: Color(0xFFFBBF24),
            )
          : const SemanticColors(
              background: Color(0xFFFEF3C7),
              foreground: Color(0xFF92400E),
              accent: Color(0xFFF59E0B),
            );
    }
    return isDark
        ? const SemanticColors(
            background: Color(0xFF881337),
            foreground: Color(0xFFFECDD3),
            accent: Color(0xFFFB7185),
          )
        : const SemanticColors(
            background: Color(0xFFFFE4E6),
            foreground: Color(0xFF9F1239),
            accent: Color(0xFFF43F5E),
          );
  }

  final Color background;
  final Color foreground;
  final Color accent;
}

/// The app theme. [highContrast] uses the strongest contrast the seed
/// scheme offers, pure black or white surfaces and visible outlines.
ThemeData buildTheme(Brightness brightness, {bool highContrast = false}) {
  final isDark = brightness == Brightness.dark;
  final baseScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0F766E),
    brightness: brightness,
    contrastLevel: highContrast ? 1 : 0,
  );
  final scheme = highContrast
      ? baseScheme.copyWith(
          surface: isDark ? Colors.black : Colors.white,
          onSurface: isDark ? Colors.white : Colors.black,
          onSurfaceVariant: isDark ? Colors.white : Colors.black,
          outlineVariant: baseScheme.outline,
        )
      : isDark
      ? baseScheme.copyWith(
          surface: const Color(0xFF0B1120),
          surfaceContainerLow: const Color(0xFF1E293B),
          surfaceContainer: const Color(0xFF1E293B),
          surfaceContainerHigh: const Color(0xFF283548),
          surfaceContainerHighest: const Color(0xFF334155),
          outlineVariant: const Color(0xFF334155),
        )
      : baseScheme.copyWith(
          surface: const Color(0xFFF8FAFC),
          surfaceContainerLow: Colors.white,
          surfaceContainer: const Color(0xFFF1F5F9),
          surfaceContainerHigh: const Color(0xFFE2E8F0),
          surfaceContainerHighest: const Color(0xFFE2E8F0),
          outlineVariant: const Color(0xFFE2E8F0),
        );

  final radius = BorderRadius.circular(18);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: isDark ? const Color(0xFF111827) : Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
        );
      }),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        side: BorderSide(color: scheme.outlineVariant),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isDark
          ? const Color(0xFF0F172A).withValues(alpha: 0.6)
          : const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.8)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

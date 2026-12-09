import 'package:ai_interview/session/session_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
        primary: Color(0xFF0E7C72),
        onPrimary: Colors.white,
        container: Color(0xFFD3F5EE),
        onContainer: Color(0xFF115E59),
        border: Color(0xFF5EEAD4),
        gradient: [Color(0xFF0B5F58), Color(0xFF0E8F82), Color(0xFF22B59F)],
        tagline: 'Voice & 1–10 Score',
      ),
      (PracticeMode.coach, true) => const ModePalette(
        primary: Color(0xFF2DD4BF),
        onPrimary: Color(0xFF042F2E),
        container: Color(0xFF134E4A),
        onContainer: Color(0xFFCCFBF1),
        border: Color(0xFF0D9488),
        gradient: [Color(0xFF0A3F3B), Color(0xFF0E6E65), Color(0xFF13897C)],
        tagline: 'Voice & 1–10 Score',
      ),
      (PracticeMode.model, false) => const ModePalette(
        primary: Color(0xFF4F46E5),
        onPrimary: Colors.white,
        container: Color(0xFFE0E7FF),
        onContainer: Color(0xFF312E81),
        border: Color(0xFFA5B4FC),
        gradient: [Color(0xFF3730A3), Color(0xFF4F46E5), Color(0xFF7C6CF2)],
        tagline: 'Live Teleprompter · CV',
      ),
      (PracticeMode.model, true) => const ModePalette(
        primary: Color(0xFF818CF8),
        onPrimary: Color(0xFF1E1B4B),
        container: Color(0xFF312E81),
        onContainer: Color(0xFFE0E7FF),
        border: Color(0xFF6366F1),
        gradient: [Color(0xFF29236E), Color(0xFF3B33A8), Color(0xFF5548D6)],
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

/// Body and UI text.
const appFont = 'Inter';

/// Headlines and big numbers: Inter's display cut, tighter at large sizes.
const displayFont = 'InterDisplay';

TextTheme _textTheme(TextTheme base, ColorScheme scheme) {
  TextStyle? display(TextStyle? s, {double spacing = -0.6}) => s?.copyWith(
    fontFamily: displayFont,
    fontWeight: FontWeight.w700,
    letterSpacing: spacing,
    color: scheme.onSurface,
  );
  return base.copyWith(
    displayLarge: display(base.displayLarge, spacing: -1.2),
    displayMedium: display(base.displayMedium, spacing: -1),
    displaySmall: display(base.displaySmall, spacing: -0.8),
    headlineLarge: display(base.headlineLarge),
    headlineMedium: display(base.headlineMedium),
    headlineSmall: display(base.headlineSmall, spacing: -0.4),
    titleLarge: display(base.titleLarge, spacing: -0.3),
    titleMedium: base.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
    ),
    titleSmall: base.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    bodyLarge: base.bodyLarge?.copyWith(height: 1.5, letterSpacing: 0),
    bodyMedium: base.bodyMedium?.copyWith(height: 1.45, letterSpacing: 0),
    bodySmall: base.bodySmall?.copyWith(
      height: 1.4,
      letterSpacing: 0,
      color: scheme.onSurfaceVariant,
    ),
    labelLarge: base.labelLarge?.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
    ),
    labelMedium: base.labelMedium?.copyWith(fontWeight: FontWeight.w600),
    labelSmall: base.labelSmall?.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
    ),
  );
}

/// The app theme. [highContrast] uses the strongest contrast the seed
/// scheme offers, pure black or white surfaces and visible outlines.
ThemeData buildTheme(Brightness brightness, {bool highContrast = false}) {
  final isDark = brightness == Brightness.dark;
  final baseScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0E7C72),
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
          primary: const Color(0xFF4FD1C0),
          onPrimary: const Color(0xFF00312C),
          surface: const Color(0xFF0A0F1C),
          onSurfaceVariant: const Color(0xFFA9B4C7),
          surfaceContainerLowest: const Color(0xFF070B15),
          surfaceContainerLow: const Color(0xFF131B2C),
          surfaceContainer: const Color(0xFF172036),
          surfaceContainerHigh: const Color(0xFF1E2940),
          surfaceContainerHighest: const Color(0xFF27334D),
          outlineVariant: const Color(0xFF26324A),
        )
      : baseScheme.copyWith(
          primary: const Color(0xFF0E7C72),
          onPrimary: Colors.white,
          primaryContainer: const Color(0xFFD3F5EE),
          onPrimaryContainer: const Color(0xFF0B4F49),
          secondaryContainer: const Color(0xFFDDF1EC),
          onSecondaryContainer: const Color(0xFF0B4F49),
          surface: const Color(0xFFF3F6F8),
          onSurface: const Color(0xFF0F172A),
          onSurfaceVariant: const Color(0xFF475569),
          surfaceContainerLowest: Colors.white,
          surfaceContainerLow: Colors.white,
          surfaceContainer: const Color(0xFFEDF1F5),
          surfaceContainerHigh: const Color(0xFFE5EAF0),
          surfaceContainerHighest: const Color(0xFFDCE3EA),
          outlineVariant: const Color(0xFFE1E7EE),
        );

  // Light cards float on a soft shadow; dark and high-contrast ones keep an
  // outline, which reads better there.
  final shadowed = !isDark && !highContrast;
  final cardColor = highContrast
      ? scheme.surface
      : isDark
      ? const Color(0xFF131B2C)
      : Colors.white;
  final radius = BorderRadius.circular(20);
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: appFont,
  );
  final text = _textTheme(base.textTheme, scheme);
  final buttonText = text.labelLarge?.copyWith(
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      systemOverlayStyle: isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      titleTextStyle: text.titleLarge?.copyWith(fontSize: 22),
    ),
    cardTheme: CardThemeData(
      elevation: shadowed ? 2 : 0,
      shadowColor: const Color(0x260F172A),
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.only(bottom: 14),
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: shadowed
            ? const BorderSide(color: Color(0x0A0F172A))
            : BorderSide(color: scheme.outlineVariant),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: isDark ? const Color(0xFF0E1525) : Colors.white,
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x330F172A),
      elevation: shadowed ? 8 : 0,
      height: 70,
      indicatorColor: scheme.primaryContainer,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return text.labelMedium?.copyWith(
          fontSize: 12,
          letterSpacing: -0.1,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
        );
      }),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide(
          color: highContrast ? scheme.outline : scheme.outlineVariant,
          width: 1.2,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(textStyle: buttonText),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        selectedBackgroundColor: scheme.primaryContainer,
        selectedForegroundColor: scheme.onPrimaryContainer,
        textStyle: text.labelLarge,
        side: BorderSide(
          color: highContrast ? scheme.outline : scheme.outlineVariant,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isDark
          ? const Color(0xFF0E1525)
          : highContrast
          ? Colors.white
          : const Color(0xFFF7F9FB),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: highContrast ? scheme.outline : scheme.outlineVariant,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      titleTextStyle: text.bodyLarge?.copyWith(
        fontWeight: FontWeight.w500,
        color: scheme.onSurface,
      ),
      subtitleTextStyle: text.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      labelStyle: text.labelLarge,
      side: BorderSide(
        color: highContrast
            ? scheme.outline
            : scheme.outlineVariant.withValues(alpha: 0.9),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 1,
      space: 24,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: cardColor,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: text.headlineSmall,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: cardColor,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      contentTextStyle: text.bodyMedium?.copyWith(
        color: scheme.onInverseSurface,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(8),
    ),
  );
}

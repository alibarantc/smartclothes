import 'package:flutter/material.dart';

/// SmartClothes palette: light cream surfaces, charcoal text and a single
/// olive accent, so garment photos carry the colour.
///
/// Contrast (WCAG 2.1, checked in `test/core/theme_test.dart`):
/// - charcoal text on cream ≥ 13:1, secondary text ≥ 6:1, muted ≥ 4.5:1
/// - olive accent with white text ≥ 5.9:1, on cream ≥ 5.4:1
/// - dark theme: light text ≥ 14:1, light olive accent ≥ 9:1
class AppColors {
  AppColors._();

  // --- Light theme ---
  static const Color backgroundLight = Color(0xFFF7F4EC); // cream
  static const Color cardSurfaceLight = Color(0xFFFFFDF8); // warm white
  static const Color secondarySurfaceLight = Color(0xFFEDE7D9); // sand
  static const Color textPrimaryLight = Color(0xFF23251F); // charcoal
  static const Color textSecondaryLight = Color(0xFF5A5D52);
  static const Color textMutedLight = Color(0xFF6E7166);
  static const Color borderLight = Color(0xFFDDD6C6);
  static const Color dividerLight = Color(0xFFE7E1D3);

  /// The only accent colour (olive).
  static const Color primaryAccent = Color(0xFF556B2F);
  static const Color primaryAccentContainer = Color(0xFFE4E9D2);
  static const Color onPrimaryAccentContainer = Color(0xFF26310F);

  // --- Dark theme ---
  static const Color backgroundDark = Color(0xFF151713);
  static const Color cardSurfaceDark = Color(0xFF1E211B);
  static const Color secondarySurfaceDark = Color(0xFF2A2E25);
  static const Color textPrimaryDark = Color(0xFFECEAE2);
  static const Color textSecondaryDark = Color(0xFFA9AC9F);
  static const Color textMutedDark = Color(0xFF8E9185);
  static const Color borderDark = Color(0xFF3A3F33);
  static const Color dividerDark = Color(0xFF2D3128);

  static const Color primaryAccentDarkTheme = Color(0xFFB9C78A);
  static const Color onPrimaryAccentDarkTheme = Color(0xFF1F2610);
  static const Color primaryAccentContainerDark = Color(0xFF3A4426);
  static const Color onPrimaryAccentContainerDark = Color(0xFFDCE5BE);

  // --- Feedback (light / dark) ---
  static const Color error = Color(0xFFB3261E);
  static const Color errorContainer = Color(0xFFF9DEDC);
  static const Color onErrorContainer = Color(0xFF5F1410);
  static const Color errorDark = Color(0xFFFFB4AB);
  static const Color errorContainerDark = Color(0xFF5C1A14);
  static const Color onErrorContainerDark = Color(0xFFFFDAD6);

  // Laundry status. Always shown with an icon and a word as well.
  static const Color dirty = Color(0xFF8A4B0F);
  static const Color dirtyContainer = Color(0xFFFBE8D0);
  static const Color dirtyDark = Color(0xFFF2C48D);
  static const Color dirtyContainerDark = Color(0xFF3A2A17);
  static const Color clean = Color(0xFF3E5A2A);
  static const Color cleanContainer = Color(0xFFE3EBD3);
  static const Color cleanDark = Color(0xFFC9D7AE);
  static const Color cleanContainerDark = Color(0xFF2A3220);

  // Kept for existing references.
  static const Color primaryAccentDark = Color(0xFF41521F);
  static const Color primaryAccentLight = Color(0xFF8C9B63);
  static const Color success = clean;
  static const Color successContainer = cleanContainer;
  static const Color warning = dirty;
  static const Color warningContainer = dirtyContainer;

  static const Color transparent = Colors.transparent;
  static const Color white = Colors.white;
  static const Color black = Colors.black;
}

/// Theme-aware status colours (laundry state).
@immutable
class StatusColors extends ThemeExtension<StatusColors> {
  const StatusColors({
    required this.dirty,
    required this.dirtyContainer,
    required this.clean,
    required this.cleanContainer,
  });

  static const light = StatusColors(
    dirty: AppColors.dirty,
    dirtyContainer: AppColors.dirtyContainer,
    clean: AppColors.clean,
    cleanContainer: AppColors.cleanContainer,
  );

  static const dark = StatusColors(
    dirty: AppColors.dirtyDark,
    dirtyContainer: AppColors.dirtyContainerDark,
    clean: AppColors.cleanDark,
    cleanContainer: AppColors.cleanContainerDark,
  );

  final Color dirty;
  final Color dirtyContainer;
  final Color clean;
  final Color cleanContainer;

  static StatusColors of(BuildContext context) =>
      Theme.of(context).extension<StatusColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  StatusColors copyWith({
    Color? dirty,
    Color? dirtyContainer,
    Color? clean,
    Color? cleanContainer,
  }) =>
      StatusColors(
        dirty: dirty ?? this.dirty,
        dirtyContainer: dirtyContainer ?? this.dirtyContainer,
        clean: clean ?? this.clean,
        cleanContainer: cleanContainer ?? this.cleanContainer,
      );

  @override
  StatusColors lerp(ThemeExtension<StatusColors>? other, double t) {
    if (other is! StatusColors) return this;
    return StatusColors(
      dirty: Color.lerp(dirty, other.dirty, t)!,
      dirtyContainer: Color.lerp(dirtyContainer, other.dirtyContainer, t)!,
      clean: Color.lerp(clean, other.clean, t)!,
      cleanContainer: Color.lerp(cleanContainer, other.cleanContainer, t)!,
    );
  }
}

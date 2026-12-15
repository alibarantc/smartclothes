import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/core/theme/app_colors.dart';
import 'package:smartclothes/core/theme/app_typography.dart';

/// Central theme configuration for SmartClothes. Light and dark themes are
/// built by the same function, so every component behaves the same way.
class AppTheme {
  AppTheme._();

  static const ColorScheme lightColorScheme = ColorScheme(
    brightness: Brightness.light,
    primary: AppColors.primaryAccent,
    onPrimary: AppColors.white,
    primaryContainer: AppColors.primaryAccentContainer,
    onPrimaryContainer: AppColors.onPrimaryAccentContainer,
    secondary: AppColors.textSecondaryLight,
    onSecondary: AppColors.white,
    secondaryContainer: AppColors.secondarySurfaceLight,
    onSecondaryContainer: AppColors.textPrimaryLight,
    tertiary: AppColors.dirty,
    onTertiary: AppColors.white,
    surface: AppColors.cardSurfaceLight,
    onSurface: AppColors.textPrimaryLight,
    surfaceContainerLowest: AppColors.cardSurfaceLight,
    surfaceContainerLow: AppColors.backgroundLight,
    surfaceContainer: AppColors.backgroundLight,
    surfaceContainerHigh: AppColors.secondarySurfaceLight,
    surfaceContainerHighest: AppColors.secondarySurfaceLight,
    onSurfaceVariant: AppColors.textSecondaryLight,
    outline: AppColors.borderLight,
    outlineVariant: AppColors.dividerLight,
    error: AppColors.error,
    onError: AppColors.white,
    errorContainer: AppColors.errorContainer,
    onErrorContainer: AppColors.onErrorContainer,
    inverseSurface: AppColors.textPrimaryLight,
    onInverseSurface: AppColors.backgroundLight,
    inversePrimary: AppColors.primaryAccentDarkTheme,
    shadow: Color(0x14000000),
    surfaceTint: Colors.transparent,
  );

  static const ColorScheme darkColorScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: AppColors.primaryAccentDarkTheme,
    onPrimary: AppColors.onPrimaryAccentDarkTheme,
    primaryContainer: AppColors.primaryAccentContainerDark,
    onPrimaryContainer: AppColors.onPrimaryAccentContainerDark,
    secondary: AppColors.textSecondaryDark,
    onSecondary: AppColors.backgroundDark,
    secondaryContainer: AppColors.secondarySurfaceDark,
    onSecondaryContainer: AppColors.textPrimaryDark,
    tertiary: AppColors.dirtyDark,
    onTertiary: AppColors.backgroundDark,
    surface: AppColors.cardSurfaceDark,
    onSurface: AppColors.textPrimaryDark,
    surfaceContainerLowest: AppColors.backgroundDark,
    surfaceContainerLow: AppColors.cardSurfaceDark,
    surfaceContainer: AppColors.cardSurfaceDark,
    surfaceContainerHigh: AppColors.secondarySurfaceDark,
    surfaceContainerHighest: AppColors.secondarySurfaceDark,
    onSurfaceVariant: AppColors.textSecondaryDark,
    outline: AppColors.borderDark,
    outlineVariant: AppColors.dividerDark,
    error: AppColors.errorDark,
    onError: AppColors.backgroundDark,
    errorContainer: AppColors.errorContainerDark,
    onErrorContainer: AppColors.onErrorContainerDark,
    inverseSurface: AppColors.textPrimaryDark,
    onInverseSurface: AppColors.backgroundDark,
    inversePrimary: AppColors.primaryAccent,
    shadow: Color(0x33000000),
    surfaceTint: Colors.transparent,
  );

  static ThemeData get light => _build(lightColorScheme,
      background: AppColors.backgroundLight, status: StatusColors.light);

  static ThemeData get dark => _build(darkColorScheme,
      background: AppColors.backgroundDark, status: StatusColors.dark);

  static ThemeData _build(
    ColorScheme c, {
    required Color background,
    required StatusColors status,
  }) {
    final isDark = c.brightness == Brightness.dark;
    final text = AppTypography.textTheme(c.brightness);
    const shape = RoundedRectangleBorder(borderRadius: AppRadius.roundedMd);
    const buttonPadding =
        EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 14);
    // 48 dp touch targets everywhere.
    const minButton = Size(64, 48);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: AppRadius.roundedMd,
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: c.brightness,
      colorScheme: c,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      textTheme: text,
      fontFamily: AppTypography.fontFamily,
      splashFactory: InkRipple.splashFactory,
      dividerColor: c.outlineVariant,
      extensions: [status],
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        elevation: 0,
        centerTitle: false,
        scrolledUnderElevation: 0,
        backgroundColor: background,
        foregroundColor: c.onSurface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        ),
      ),
      cardTheme: CardTheme(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.roundedLg,
          side: BorderSide(color: c.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: c.primary,
          foregroundColor: c.onPrimary,
          disabledBackgroundColor: c.onSurface.withOpacity(0.12),
          disabledForegroundColor: c.onSurface.withOpacity(0.38),
          minimumSize: minButton,
          shape: shape,
          padding: buttonPadding,
          textStyle: text.labelLarge,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: c.onPrimary,
          minimumSize: minButton,
          shape: shape,
          padding: buttonPadding,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.onSurface,
          side: BorderSide(color: c.outline, width: 1.2),
          minimumSize: minButton,
          shape: shape,
          padding: buttonPadding,
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.primary,
          minimumSize: const Size(48, 48),
          shape: shape,
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          textStyle: text.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.onSurface,
          minimumSize: const Size(48, 48),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        elevation: 2,
        focusElevation: 2,
        hoverElevation: 3,
        highlightElevation: 3,
        extendedTextStyle: text.labelLarge,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.roundedLg),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface,
        selectedColor: c.primaryContainer,
        disabledColor: c.onSurface.withOpacity(0.08),
        checkmarkColor: c.onPrimaryContainer,
        labelStyle: text.labelLarge?.copyWith(color: c.onSurface),
        secondaryLabelStyle:
            text.labelLarge?.copyWith(color: c.onPrimaryContainer),
        side: BorderSide(color: c.outline),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        showCheckmark: true,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: c.primaryContainer,
          selectedForegroundColor: c.onPrimaryContainer,
          side: BorderSide(color: c.outline),
          minimumSize: const Size(48, 48),
        ),
      ),
      tabBarTheme: TabBarTheme(
        labelColor: c.onSurface,
        unselectedLabelColor: c.onSurfaceVariant,
        labelStyle: text.titleSmall,
        unselectedLabelStyle: text.titleSmall?.copyWith(
          fontWeight: FontWeight.w500,
        ),
        indicatorColor: c.primary,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: c.outlineVariant,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: c.onSurfaceVariant,
        textColor: c.onSurface,
        minVerticalPadding: AppSpacing.sm,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.roundedMd),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? c.onPrimary : c.outline),
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? c.primary : c.surface),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? c.primary : c.outline),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.primary,
        linearTrackColor: c.secondaryContainer,
        circularTrackColor: Colors.transparent,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: c.onInverseSurface),
        actionTextColor: c.inversePrimary,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.roundedMd),
      ),
      dialogTheme: DialogTheme(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.roundedXl),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        textStyle: text.bodyMedium,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.roundedMd),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: c.primary,
        textColor: c.onPrimary,
      ),
      dividerTheme: DividerThemeData(color: c.outlineVariant, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.mdSm,
        ),
        border: border(c.outline),
        enabledBorder: border(c.outline),
        focusedBorder: border(c.primary, 2),
        errorBorder: border(c.error),
        focusedErrorBorder: border(c.error, 2),
        disabledBorder: border(c.outline.withOpacity(0.5)),
        labelStyle: TextStyle(color: c.onSurfaceVariant),
        hintStyle: TextStyle(
            color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight),
        errorStyle: TextStyle(color: c.error),
        errorMaxLines: 3,
        helperMaxLines: 3,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        indicatorColor: c.primaryContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return text.labelMedium?.copyWith(
            color: selected ? c.onSurface : c.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? c.onPrimaryContainer
                  : c.onSurfaceVariant,
            )),
      ),
    );
  }
}

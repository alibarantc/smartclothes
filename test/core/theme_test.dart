import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/core/theme/app_colors.dart';
import 'package:smartclothes/core/theme/app_theme.dart';

void main() {
  group('AppTheme & ColorScheme Tests', () {
    test('Light theme satisfies design requirements', () {
      final lightTheme = AppTheme.light;

      expect(lightTheme.useMaterial3, isTrue);
      expect(lightTheme.brightness, equals(Brightness.light));
      expect(lightTheme.scaffoldBackgroundColor,
          equals(AppColors.backgroundLight));
      expect(lightTheme.colorScheme.primary, equals(AppColors.primaryAccent));
      expect(
          lightTheme.colorScheme.surface, equals(AppColors.cardSurfaceLight));
      expect(
          lightTheme.colorScheme.onSurface, equals(AppColors.textPrimaryLight));
      expect(lightTheme.colorScheme.primaryContainer,
          equals(AppColors.primaryAccentContainer));
      expect(lightTheme.colorScheme.surfaceContainerHighest,
          equals(AppColors.secondarySurfaceLight));
    });

    test('Dark theme satisfies design requirements', () {
      final darkTheme = AppTheme.dark;

      expect(darkTheme.useMaterial3, isTrue);
      expect(darkTheme.brightness, equals(Brightness.dark));
      expect(
          darkTheme.scaffoldBackgroundColor, equals(AppColors.backgroundDark));
      expect(darkTheme.colorScheme.primary,
          equals(AppColors.primaryAccentDarkTheme));
      expect(darkTheme.colorScheme.surface, equals(AppColors.cardSurfaceDark));
      expect(
          darkTheme.colorScheme.onSurface, equals(AppColors.textPrimaryDark));
      expect(darkTheme.colorScheme.primaryContainer,
          equals(AppColors.primaryAccentContainerDark));
      expect(darkTheme.colorScheme.surfaceContainerHighest,
          equals(AppColors.secondarySurfaceDark));
    });
  });

  group('Contrast (WCAG 2.1 AA)', () {
    double ratio(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = la > lb ? la : lb;
      final lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    void check(ThemeData theme, String name) {
      final c = theme.colorScheme;
      final bg = theme.scaffoldBackgroundColor;
      final pairs = <String, (Color, Color, double)>{
        'text on background': (c.onSurface, bg, 4.5),
        'text on cards': (c.onSurface, c.surface, 4.5),
        'secondary text on cards': (c.onSurfaceVariant, c.surface, 4.5),
        'secondary text on background': (c.onSurfaceVariant, bg, 4.5),
        'button label on accent': (c.onPrimary, c.primary, 4.5),
        'accent text on cards': (c.primary, c.surface, 4.5),
        'accent text on background': (c.primary, bg, 4.5),
        'selected chip text': (c.onPrimaryContainer, c.primaryContainer, 4.5),
        'tag text': (c.onSecondaryContainer, c.secondaryContainer, 4.5),
        'error text': (c.onErrorContainer, c.errorContainer, 4.5),
        'error on cards': (c.error, c.surface, 4.5),
        'borders of inputs': (c.outline, c.surface, 1.2),
      };
      final status = theme.extension<StatusColors>()!;
      pairs['dirty badge'] = (status.dirty, status.dirtyContainer, 4.5);
      pairs['clean badge'] = (status.clean, status.cleanContainer, 4.5);
      for (final entry in pairs.entries) {
        final (fg, bgColor, min) = entry.value;
        expect(ratio(fg, bgColor), greaterThanOrEqualTo(min),
            reason: '$name: ${entry.key}');
      }
    }

    test('light theme', () => check(AppTheme.light, 'light'));
    test('dark theme', () => check(AppTheme.dark, 'dark'));
  });
}

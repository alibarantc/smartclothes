import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/style_profile/services/style_profile_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Profile signals used ONLY to rerank safe, existing wardrobe combinations.
/// An onboarding skip or insufficient reference looks leaves a neutral result.
class OutfitPersonalization {
  const OutfitPersonalization({
    this.explicitStyles = const <ClothingStyle>{},
    this.profileStyles = const <ClothingStyle, double>{},
    this.preferredColors = const <String, double>{},
  });

  final Set<ClothingStyle> explicitStyles;
  final Map<ClothingStyle, double> profileStyles;
  final Map<String, double> preferredColors;

  bool get hasSignals =>
      explicitStyles.isNotEmpty ||
      profileStyles.isNotEmpty ||
      preferredColors.isNotEmpty;

  factory OutfitPersonalization.fromPreferences(UserPreferences? preferences) {
    if (preferences == null) return const OutfitPersonalization();
    final profile =
        const StyleProfileService().analyze(preferences.favoriteOutfitIds);
    final useAnalysis = profile.hasEnoughData;
    return OutfitPersonalization(
      explicitStyles:
          Set<ClothingStyle>.unmodifiable(preferences.styles),
      profileStyles: Map<ClothingStyle, double>.unmodifiable({
        if (useAnalysis)
          for (final affinity in profile.styles)
            affinity.style: affinity.share,
      }),
      // Only measured favorites are used, not inferred garment colors.
      preferredColors: Map<String, double>.unmodifiable({
        if (useAnalysis)
          for (final color in profile.colors.take(6))
            color.label.toLowerCase().trim(): color.share,
      }),
    );
  }

  /// A style tag is informative, not mandatory; unknown styles get no boost.
  /// Each garment contributes at most one best-matching style bonus.
  int styleBonus(Iterable<ClothingItem> items) {
    var total = 0;
    for (final item in items) {
      var best = 0;
      for (final style in item.styles) {
        final selectedBonus = explicitStyles.contains(style) ? 6 : 0;
        final observedBonus = (8 * (profileStyles[style] ?? 0)).round();
        final score = selectedBonus + observedBonus;
        if (score > best) best = score;
      }
      total += best;
    }
    return total;
  }

  /// Case-insensitive exact matches avoid unsupported guesses about color
  /// similarity, while favoring repeatedly liked reference-look colors.
  int colorBonus(Iterable<ClothingItem> items) {
    var total = 0;
    for (final item in items) {
      final color = item.color.toLowerCase().trim();
      final share = preferredColors[color] ?? 0;
      if (share > 0) total += (4 * share).ceil();
    }
    // Keep style and color preferences from overwhelming structural rules.
    return total > 12 ? 12 : total;
  }
}

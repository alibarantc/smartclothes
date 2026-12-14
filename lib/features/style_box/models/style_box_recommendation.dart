import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/style_box/models/outfit_potential.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Display band of a 0–100 score. Below [alternative] is not shown.
enum StyleBoxPriority { high, useful, alternative, hidden }

extension StyleBoxPriorityDetails on StyleBoxPriority {
  String get label => switch (this) {
        StyleBoxPriority.high => 'Yüksek öncelik',
        StyleBoxPriority.useful => 'Faydalı olabilir',
        StyleBoxPriority.alternative => 'Alternatif öneri',
        StyleBoxPriority.hidden => 'Düşük öncelik',
      };

  static StyleBoxPriority of(int score) => score >= 80
      ? StyleBoxPriority.high
      : score >= 60
          ? StyleBoxPriority.useful
          : score >= 40
              ? StyleBoxPriority.alternative
              : StyleBoxPriority.hidden;
}

/// How much evidence is behind a score.
enum StyleBoxConfidence { high, medium, low }

/// An owned garment that resembles a template.
class SimilarityMatch {
  const SimilarityMatch({
    required this.item,
    required this.score,
    required this.lowConfidence,
  });

  final ClothingItem item;

  /// 0..1 over the known fields only.
  final double score;

  /// Too few known fields to be sure.
  final bool lowConfidence;
}

/// One explained Stil Kutusu suggestion.
class StyleBoxRecommendation {
  const StyleBoxRecommendation({
    required this.template,
    required this.score,
    required this.components,
    required this.confidence,
    required this.reasons,
    required this.potential,
    required this.gapIds,
    required this.similar,
    required this.compatibleItems,
  });

  final ClothingTemplate template;

  /// 0..100 priority. Not an obligation to buy.
  final int score;

  /// Scoring component → 0..1 value (missing signals are absent).
  final Map<String, double> components;
  final StyleBoxConfidence confidence;

  /// Turkish explanations, each backed by the analysis.
  final List<String> reasons;
  final OutfitPotential potential;
  final Set<String> gapIds;

  /// Owned garments that resemble it (best first).
  final List<SimilarityMatch> similar;

  /// Owned garments it combines with (best first, capped).
  final List<ClothingItem> compatibleItems;

  StyleBoxPriority get priority => StyleBoxPriorityDetails.of(score);

  /// Short line about outfits ("8 yeni kombin…").
  String get potentialLabel {
    if (potential.newOutfits > 0) {
      return '${potential.newOutfits} yeni kombin oluşturabilirsin.';
    }
    if (potential.completableOutfits > 0) {
      return '${potential.completableOutfits} mevcut kombinini '
          'tamamlayabilir.';
    }
    return 'Kombin potansiyeli için daha fazla parça gerekiyor.';
  }
}

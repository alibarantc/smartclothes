import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/style_box/models/style_box_recommendation.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Central similarity weights and thresholds (see docs/style-box.md).
abstract final class SimilarityWeights {
  static const int kind = 40; // category + garment kind
  static const int color = 25; // exact color or color family
  static const int style = 15;
  static const int season = 10;
  static const int occasion = 10;

  /// ≥ this: very similar, normally not suggested.
  static const double verySimilar = 0.85;

  /// ≥ this: a similar piece is owned, priority is lowered.
  static const double similar = 0.65;

  /// Less known weight than this (out of 100) → low confidence.
  static const int minKnownWeight = 65;

  /// Same category but a different known kind (T-shirt vs sweater) can
  /// never reach [similar].
  static const double differentKindCap = 0.5;
}

/// Does the user already own something like a template? Only fields known
/// on the garment are compared; missing metadata is never counted as a
/// match or a mismatch, it lowers confidence instead.
class WardrobeSimilarityService {
  const WardrobeSimilarityService();

  /// `null` for another category (never similar).
  SimilarityMatch? compare(ClothingTemplate template, ClothingItem item) {
    if (item.category != template.category) return null;
    var earned = 0.0;
    var known = 0;

    // Kind: the strongest signal. Unknown kind → half credit for the shared
    // category, and low confidence.
    final kind = kindOf(item);
    known += SimilarityWeights.kind;
    if (kind == null) {
      earned += SimilarityWeights.kind / 2;
    } else if (kind == template.kind) {
      earned += SimilarityWeights.kind;
    }

    final color = normalizeTurkish(item.color);
    final family = colorFamilyOf(item.color);
    if (color.isNotEmpty && (family != null || color == template.color)) {
      known += SimilarityWeights.color;
      if (color == normalizeTurkish(template.color)) {
        earned += SimilarityWeights.color;
      } else if (family == template.colorFamily) {
        earned += SimilarityWeights.color * 0.6;
      }
    }

    if (item.styles.isNotEmpty && template.styles.isNotEmpty) {
      known += SimilarityWeights.style;
      earned +=
          SimilarityWeights.style * _jaccard(item.styles, template.styles);
    }
    if (item.seasons.isNotEmpty && template.seasons.isNotEmpty) {
      known += SimilarityWeights.season;
      earned +=
          SimilarityWeights.season * _coverage(template.seasons, item.seasons);
    }
    if (item.occasions.isNotEmpty && template.occasions.isNotEmpty) {
      known += SimilarityWeights.occasion;
      earned += SimilarityWeights.occasion *
          _coverage(template.occasions, item.occasions);
    }

    var score = earned / known;
    if (kind != null && kind != template.kind) {
      score = score > SimilarityWeights.differentKindCap
          ? SimilarityWeights.differentKindCap
          : score;
    }
    return SimilarityMatch(
      item: item,
      score: score,
      lowConfidence: kind == null || known < SimilarityWeights.minKnownWeight,
    );
  }

  /// Owned garments at or above [SimilarityWeights.similar], best first
  /// (ties by ID).
  List<SimilarityMatch> similarItems(
    ClothingTemplate template,
    Iterable<ClothingItem> wardrobe,
  ) {
    final matches = <SimilarityMatch>[
      for (final item in wardrobe)
        if (compare(template, item) case final match?
            when match.score >= SimilarityWeights.similar)
          match,
    ]..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        return byScore != 0 ? byScore : a.item.id.compareTo(b.item.id);
      });
    return matches;
  }

  /// A confident ≥85 % match: the user effectively owns this already.
  static bool isVerySimilar(SimilarityMatch match) =>
      match.score >= SimilarityWeights.verySimilar && !match.lowConfidence;

  static double _jaccard<T>(Set<T> a, Set<T> b) {
    final union = a.union(b).length;
    return union == 0 ? 0 : a.intersection(b).length / union;
  }

  /// Share of the template's values the garment also covers.
  static double _coverage<T>(Set<T> template, Set<T> item) => template.isEmpty
      ? 0
      : template.intersection(item).length / template.length;
}

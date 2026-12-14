import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/style_box/models/outfit_potential.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/models/style_box_recommendation.dart';
import 'package:smartclothes/features/style_box/models/wardrobe_analysis.dart';
import 'package:smartclothes/features/style_box/models/wardrobe_gap.dart';
import 'package:smartclothes/features/style_box/services/outfit_potential_service.dart';
import 'package:smartclothes/features/style_box/services/wardrobe_gap_analysis_service.dart';
import 'package:smartclothes/features/style_box/services/wardrobe_similarity_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

/// Central Stil Kutusu weights (sum 100) and limits. See docs/style-box.md.
abstract final class StyleBoxWeights {
  static const int potential = 30;
  static const int style = 20;
  static const int gap = 15;
  static const int color = 10;
  static const int seasonWeather = 10;
  static const int usage = 10;
  static const int saved = 5;

  /// New base outfits that count as "full" potential.
  static const int potentialTarget = 8;

  /// Completable outfits that count as "full" for outerwear/accessories.
  static const int completableTarget = 10;

  /// Saved outfits a candidate must fit for the full saved-outfit signal.
  static const int savedTarget = 4;

  /// A similar (65–84 %, or uncertain ≥85 %) owned piece multiplies the
  /// score by this.
  static const double similarPenalty = 0.6;

  /// Low-confidence results never reach "Faydalı olabilir" or higher.
  static const int lowConfidenceCap = 59;

  /// Below this a suggestion is not shown.
  static const int minimumShown = 40;
  static const int maxShown = 10;
  static const int maxPerCategory = 3;

  static const Map<String, int> all = {
    'potential': potential,
    'style': style,
    'gap': gap,
    'color': color,
    'seasonWeather': seasonWeather,
    'usage': usage,
    'saved': saved,
  };
}

/// Inputs for one analysis run (all already on the device).
class StyleBoxInput {
  const StyleBoxInput({
    required this.ownerId,
    required this.wardrobe,
    required this.preferences,
    required this.now,
    this.weather,
    this.savedOutfits = const <SavedOutfit>[],
  });

  final String ownerId;
  final List<ClothingItem> wardrobe;
  final StyleBoxPreferences preferences;
  final DateTime now;
  final WeatherContext? weather;
  final List<SavedOutfit> savedOutfits;
}

/// Result of one run: the analysis, every shown suggestion (ranked) and the
/// diverse top list.
class StyleBoxResult {
  const StyleBoxResult({
    required this.analysis,
    required this.ranked,
    required this.top,
  });

  final WardrobeAnalysis analysis;

  /// Every suggestion scoring ≥ [StyleBoxWeights.minimumShown], best first.
  final List<StyleBoxRecommendation> ranked;

  /// Up to [StyleBoxWeights.maxShown] diverse suggestions.
  final List<StyleBoxRecommendation> top;

  StyleBoxRecommendation? byTemplate(String id) =>
      ranked.where((r) => r.template.id == id).firstOrNull;
}

/// Turns the analysis into explained, 0–100 priority scores.
///
/// Each component is a 0..1 value; components without data (no style
/// profile, no wear history, no saved outfits…) are left out and the
/// remaining weights are re-normalized, so missing data never counts as a
/// negative signal.
class StyleBoxScoringService {
  const StyleBoxScoringService();

  static const _gaps = WardrobeGapAnalysisService();
  static const _potential = OutfitPotentialService();
  static const _similarity = WardrobeSimilarityService();

  /// Full pipeline: index → analysis → scores. Pure and deterministic, so
  /// it can run in a background isolate.
  StyleBoxResult run(StyleBoxInput input) {
    final index = WardrobeIndex.build(input.ownerId, input.wardrobe);
    final analysis = _gaps.analyze(
      index: index,
      preferences: input.preferences,
      now: input.now,
      weather: input.weather,
    );
    if (analysis.isEmpty) {
      return StyleBoxResult(
          analysis: analysis, ranked: const [], top: const []);
    }
    final allowed = WardrobeGapAnalysisService.allowedTemplates(
        input.preferences, index.items);
    final prefs = input.preferences;
    final scored = <StyleBoxRecommendation>[];
    for (final template in allowed) {
      if (prefs.hiddenTemplateIds.contains(template.id) ||
          prefs.ownedTemplateIds.contains(template.id)) {
        continue;
      }
      final recommendation = score(template, index, analysis, input);
      if (recommendation != null) scored.add(recommendation);
    }
    scored.sort(compareRecommendations);
    final ranked = scored
        .where((r) => r.score >= StyleBoxWeights.minimumShown)
        .toList(growable: false);
    return StyleBoxResult(
      analysis: analysis,
      ranked: List.unmodifiable(ranked),
      top: List.unmodifiable(diversify(ranked)),
    );
  }

  /// Score desc, then new outfits desc, then template ID.
  static int compareRecommendations(
      StyleBoxRecommendation a, StyleBoxRecommendation b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    final byPotential =
        b.potential.newOutfits.compareTo(a.potential.newOutfits);
    if (byPotential != 0) return byPotential;
    return a.template.id.compareTo(b.template.id);
  }

  /// At most [StyleBoxWeights.maxPerCategory] per category and one per
  /// kind + color family, up to [StyleBoxWeights.maxShown].
  static List<StyleBoxRecommendation> diversify(
      List<StyleBoxRecommendation> ranked) {
    final perCategory = <ClothingCategory, int>{};
    final seen = <String>{};
    final picked = <StyleBoxRecommendation>[];
    for (final r in ranked) {
      if (picked.length >= StyleBoxWeights.maxShown) break;
      final category = r.template.category;
      if ((perCategory[category] ?? 0) >= StyleBoxWeights.maxPerCategory) {
        continue;
      }
      if (!seen.add('${r.template.kind.name}-${r.template.colorFamily.name}')) {
        continue;
      }
      perCategory[category] = (perCategory[category] ?? 0) + 1;
      picked.add(r);
    }
    return picked;
  }

  /// `null` when a confident, very similar garment is already owned.
  StyleBoxRecommendation? score(
    ClothingTemplate template,
    WardrobeIndex index,
    WardrobeAnalysis analysis,
    StyleBoxInput input,
  ) {
    final sameCategory = index.of(template.category);
    final similar = _similarity.similarItems(template, sameCategory);
    if (similar.any(WardrobeSimilarityService.isVerySimilar)) return null;

    final prefs = input.preferences;
    final potential = _potential.potentialOf(template, index,
        personalization: prefs.personalization);
    final candidate = template.asVirtualItem(input.ownerId);
    final counterparts = _counterparts(template, index);
    final components = <String, double>{};
    final reasons = <String>[];

    // 1. Outfit potential (always known once the wardrobe has garments).
    final isLayer = template.category == ClothingCategory.outerwear ||
        template.category == ClothingCategory.accessories;
    components['potential'] = isLayer
        ? _ratio(
            potential.completableOutfits, StyleBoxWeights.completableTarget)
        : _ratio(potential.newOutfits, StyleBoxWeights.potentialTarget);
    if (potential.newOutfits > 0 || potential.completableOutfits > 0) {
      reasons.add(_potentialReason(template, potential));
    }

    // 2. Style profile (only with style signals).
    final styles = prefs.preferredStyles;
    if (styles.isNotEmpty) {
      final explicit =
          template.styles.intersection(prefs.personalization.explicitStyles);
      final observed = template.styles
          .intersection(prefs.personalization.profileStyles.keys.toSet());
      components['style'] = explicit.isNotEmpty
          ? 1
          : observed.isNotEmpty
              ? 0.7
              : 0;
      final match = explicit.isNotEmpty ? explicit : observed;
      if (match.isNotEmpty) {
        final style = (match.toList()..sort((a, b) => a.index - b.index)).first;
        reasons.add('${style.label} stil tercihlerinle eşleşiyor.');
      }
    }

    // 3. Real gaps.
    final gaps = analysis.gaps
        .where((gap) => gap.templateIds.contains(template.id))
        .toList();
    components['gap'] = gaps.isEmpty
        ? 0
        : gaps
            .map((gap) => switch (gap.severity) {
                  GapSeverity.critical => 1.0,
                  GapSeverity.important => 0.7,
                  GapSeverity.minor => 0.4,
                })
            .reduce((a, b) => a > b ? a : b);
    if (gaps.isNotEmpty) {
      final top = [...gaps]
        ..sort((a, b) => a.severity.index - b.severity.index);
      reasons.add('${top.first.title}: ${top.first.evidence}');
    }

    // 4. Color harmony with the garments it would be worn with.
    final colored = counterparts
        .where((item) => colorFamilyOf(item.color) != null)
        .toList();
    if (colored.isNotEmpty) {
      final fitting = colored
          .where((item) =>
              OutfitPotentialService.harmonious([candidate, item]) ||
              colorFamilyOf(item.color) == template.colorFamily)
          .length;
      var value = fitting / colored.length;
      final liked = prefs.personalization.preferredColors
          .containsKey(normalizeTurkish(template.color));
      if (liked) value = (value + 1) / 2 + 0.25;
      components['color'] = value.clamp(0, 1).toDouble();
      if (value >= 0.6) {
        reasons.add(liked
            ? 'Beğendiğin renklerden ve dolabınla uyumlu.'
            : 'Dolabındaki renklerle uyumlu.');
      }
    }

    // 5. Season and (optional) weather.
    final season = seasonOf(input.now.toLocal());
    var seasonValue = template.seasons.contains(season) ? 0.7 : 0.2;
    final weather = input.weather;
    if (weather != null) {
      if (weather.isRainy && template.isWaterproof == true) {
        seasonValue += 0.3;
        reasons.add('Yağmurlu günlerde kullanabileceğin bir alternatif.');
      }
      if (weather.temperature < 10 && (template.warmthLevel ?? 0) >= 4) {
        seasonValue += 0.3;
      }
      if (weather.temperature >= 25 &&
          (template.isBreathable == true || (template.warmthLevel ?? 9) <= 1)) {
        seasonValue += 0.3;
      }
      if (weather.temperature >= 25 && (template.warmthLevel ?? 0) >= 4 ||
          weather.temperature < 10 && (template.warmthLevel ?? 9) <= 1) {
        seasonValue -= 0.4;
      }
    } else {
      // Without weather, the season alone is the signal.
      seasonValue = template.seasons.contains(season) ? 1 : 0.3;
    }
    components['seasonWeather'] = seasonValue.clamp(0, 1).toDouble();
    if (template.category == ClothingCategory.outerwear &&
        template.seasons.contains(ClothingSeason.winter) &&
        (template.warmthLevel ?? 0) >= 4 &&
        gaps.any((gap) =>
            gap.id == 'weather-cold' ||
            gap.id == 'season-winter-outerwear' ||
            gap.id == 'category-outerwear')) {
      reasons.add('Kışlık dış giyim ihtiyacını karşılayabilir.');
    }

    // 6. Usage habits (only with wear history).
    final worn = index.items.where((item) => item.wearCount > 0).toList();
    if (worn.isNotEmpty) {
      final counts = worn.map((item) => item.wearCount).toList()..sort();
      final median = counts[counts.length ~/ 2];
      final frequent = counterparts
          .where((item) => item.wearCount >= median && item.wearCount > 0)
          .toList();
      if (frequent.isNotEmpty) {
        final fitting = frequent
            .where(
                (item) => OutfitPotentialService.harmonious([candidate, item]))
            .length;
        components['usage'] = fitting / frequent.length;
        if (fitting / frequent.length >= 0.6) {
          reasons.add('Sık kullandığın parçalarla uyumlu.');
        }
      }
    }

    // 7. Saved and favorite outfits.
    final saved = input.savedOutfits;
    if (saved.isNotEmpty) {
      final byId = {for (final item in index.items) item.id: item};
      var fits = 0;
      var favorites = 0;
      for (final outfit in saved) {
        final garments = [
          for (final id in outfit.clothingItemIds)
            if (byId[id] case final item?) item,
        ];
        if (garments.length != outfit.clothingItemIds.length) continue;
        final hasCategory =
            garments.any((item) => item.category == template.category);
        if (hasCategory && !isLayer) continue;
        if (!OutfitPotentialService.harmonious([...garments, candidate])) {
          continue;
        }
        fits++;
        if (outfit.isFavorite) favorites++;
      }
      components['saved'] =
          _ratio(fits + favorites, StyleBoxWeights.savedTarget);
      if (favorites > 0 && isLayer) {
        reasons.add('Favori kombinlerinden $favorites tanesini '
            'tamamlayabilir.');
      } else if (fits > 0 && isLayer) {
        reasons.add('Kayıtlı kombinlerinden $fits tanesini tamamlayabilir.');
      }
    }

    // Weighted mean over the available components.
    var earned = 0.0;
    var available = 0;
    for (final entry in components.entries) {
      final weight = StyleBoxWeights.all[entry.key]!;
      earned += weight * entry.value;
      available += weight;
    }
    var total = available == 0 ? 0 : (100 * earned / available).round();

    final similarOwned = similar.isNotEmpty;
    if (similarOwned) {
      total = (total * StyleBoxWeights.similarPenalty).round();
      reasons.add('Dolabında benzer bir parça var: '
          '${similar.first.item.name}.');
    } else if (sameCategory.isNotEmpty) {
      reasons.add('Gardırobunda benzer bir parça bulunmuyor.');
    }

    final positive = components.values.where((v) => v > 0).length;
    final confidence =
        analysis.dataLevel != WardrobeDataLevel.sufficient || positive <= 1
            ? StyleBoxConfidence.low
            : available >= 80 && positive >= 3
                ? StyleBoxConfidence.high
                : StyleBoxConfidence.medium;
    if (confidence == StyleBoxConfidence.low) {
      // Critical needs stay visible but never look like confident advice.
      final critical = gaps.any((gap) => gap.severity == GapSeverity.critical);
      total = total.clamp(0, StyleBoxWeights.lowConfidenceCap);
      if (critical && total < StyleBoxWeights.minimumShown) {
        total = StyleBoxWeights.minimumShown;
      }
      reasons.add('Öneri sınırlı veriye dayanıyor; dolabına parça '
          'ekledikçe netleşir.');
    }

    return StyleBoxRecommendation(
      template: template,
      score: total.clamp(0, 100),
      components: Map.unmodifiable(components),
      confidence: confidence,
      reasons: List.unmodifiable(reasons),
      potential: potential,
      gapIds: {for (final gap in gaps) gap.id},
      similar: List.unmodifiable(similar.take(3)),
      compatibleItems: List.unmodifiable(_compatible(candidate, counterparts)),
    );
  }

  static double _ratio(int value, int target) =>
      value <= 0 ? 0 : (value >= target ? 1 : value / target);

  /// The garments a template is worn with.
  static List<ClothingItem> _counterparts(
      ClothingTemplate template, WardrobeIndex index) {
    List<ClothingItem> of(List<ClothingCategory> categories) =>
        [for (final c in categories) ...index.of(c)];
    return switch (template.category) {
      ClothingCategory.tops =>
        of([ClothingCategory.bottoms, ClothingCategory.shoes]),
      ClothingCategory.bottoms =>
        of([ClothingCategory.tops, ClothingCategory.shoes]),
      ClothingCategory.shoes => of([
          ClothingCategory.tops,
          ClothingCategory.bottoms,
          ClothingCategory.dresses,
        ]),
      ClothingCategory.dresses => of([ClothingCategory.shoes]),
      _ => of([
          ClothingCategory.tops,
          ClothingCategory.bottoms,
          ClothingCategory.dresses,
          ClothingCategory.shoes,
        ]),
    };
  }

  static const _engine = OutfitRecommendationService();

  /// Up to 8 harmonious counterparts, best paired score first.
  static List<ClothingItem> _compatible(
      ClothingItem candidate, List<ClothingItem> counterparts) {
    final scored = [
      for (final item in counterparts)
        if (OutfitPotentialService.harmonious([candidate, item]))
          (item, _engine.scoreOutfit([candidate, item])),
    ]..sort((a, b) {
        final byScore = b.$2.compareTo(a.$2);
        return byScore != 0 ? byScore : a.$1.id.compareTo(b.$1.id);
      });
    return [for (final entry in scored.take(8)) entry.$1];
  }

  static String _potentialReason(
      ClothingTemplate template, OutfitPotential potential) {
    if (potential.newOutfits > 0) {
      final today = potential.newOutfitsToday;
      final suffix = today > 0 && today < potential.newOutfits
          ? ' (şu an temiz olan parçalarla $today)'
          : '';
      return '${template.name} ile ${potential.newOutfits} yeni kombin '
          'oluşturabilirsin$suffix.';
    }
    return '${potential.completableOutfits} mevcut kombinini '
        'tamamlayabilir.';
  }
}

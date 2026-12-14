import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/style_box/models/outfit_potential.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// The owner's garments grouped once by category (all owned, and clean
/// only) and reused for every candidate.
class WardrobeIndex {
  WardrobeIndex._(this.ownerId, this.items);

  /// Only [ownerId]'s real garments; duplicate IDs keep the first, virtual
  /// Stil Kutusu candidates are ignored.
  factory WardrobeIndex.build(String ownerId, Iterable<ClothingItem> wardrobe) {
    final unique = <String, ClothingItem>{};
    for (final item in wardrobe) {
      if (item.ownerId != ownerId) continue;
      if (ClothingTemplate.isVirtualId(item.id)) continue;
      unique.putIfAbsent(item.id, () => item);
    }
    final items = unique.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return WardrobeIndex._(ownerId, List.unmodifiable(items));
  }

  final String ownerId;
  final List<ClothingItem> items;

  late final Map<ClothingCategory, List<ClothingItem>> _all = _group(items);
  late final Map<ClothingCategory, List<ClothingItem>> _clean =
      _group(items.where((item) => item.laundryStatus == LaundryStatus.clean));

  static Map<ClothingCategory, List<ClothingItem>> _group(
      Iterable<ClothingItem> items) {
    final groups = {
      for (final category in ClothingCategory.values)
        category: <ClothingItem>[],
    };
    for (final item in items) {
      groups[item.category]!.add(item);
    }
    return groups;
  }

  List<ClothingItem> of(ClothingCategory category, {bool cleanOnly = false}) =>
      (cleanOnly ? _clean : _all)[category]!;

  int count(ClothingCategory category, {bool cleanOnly = false}) =>
      of(category, cleanOnly: cleanOnly).length;

  /// Unique base outfits: tops × bottoms × shoes + dresses × shoes.
  int baseOutfits({bool cleanOnly = false}) {
    int n(ClothingCategory c) => count(c, cleanOnly: cleanOnly);
    return n(ClothingCategory.tops) *
            n(ClothingCategory.bottoms) *
            n(ClothingCategory.shoes) +
        n(ClothingCategory.dresses) * n(ClothingCategory.shoes);
  }

  int get cleanCount => _clean.values.fold(0, (sum, list) => sum + list.length);
}

/// What one more garment adds. Counts are exact and computed directly from
/// category sizes (no enumeration), so they stay fast for large wardrobes;
/// only a handful of example outfits are built.
///
/// Rules match [OutfitRecommendationService.buildAll]: a base outfit is
/// top + bottom + shoes or dress + shoes; its 5-result limit is NOT applied
/// here. Outerwear and accessories never create a base outfit; they are
/// counted as "can complete" for existing outfits that are season-compatible
/// and keep at most one accent color (the engine's harmony rule).
class OutfitPotentialService {
  const OutfitPotentialService();

  static const _engine = OutfitRecommendationService();

  /// Counterparts examined per category when choosing example outfits.
  static const int previewPool = 6;
  static const int previewCount = 3;

  OutfitPotential potentialOf(
    ClothingTemplate template,
    WardrobeIndex index, {
    OutfitPersonalization personalization = const OutfitPersonalization(),
    bool withPreviews = true,
  }) {
    final candidate = template.asVirtualItem(index.ownerId);
    return potentialOfItem(candidate, index,
        personalization: personalization,
        withPreviews: withPreviews,
        templateId: template.id);
  }

  /// Same for any garment (used for "once washed" of a dirty garment, in
  /// which case [index] must not already count it).
  OutfitPotential potentialOfItem(
    ClothingItem candidate,
    WardrobeIndex index, {
    OutfitPersonalization personalization = const OutfitPersonalization(),
    bool withPreviews = true,
    String templateId = '',
  }) {
    int n(ClothingCategory c, bool clean) =>
        index.of(c, cleanOnly: clean).where((i) => i.id != candidate.id).length;
    int newFor(bool clean) => switch (candidate.category) {
          ClothingCategory.tops => n(ClothingCategory.bottoms, clean) *
              n(ClothingCategory.shoes, clean),
          ClothingCategory.bottoms =>
            n(ClothingCategory.tops, clean) * n(ClothingCategory.shoes, clean),
          ClothingCategory.shoes => n(ClothingCategory.tops, clean) *
                  n(ClothingCategory.bottoms, clean) +
              n(ClothingCategory.dresses, clean),
          ClothingCategory.dresses => n(ClothingCategory.shoes, clean),
          _ => 0,
        };
    final isLayer = candidate.category == ClothingCategory.outerwear ||
        candidate.category == ClothingCategory.accessories;
    final completable = isLayer ? completableOutfits(candidate, index) : 0;
    return OutfitPotential(
      templateId: templateId,
      newOutfits: newFor(false),
      newOutfitsToday: newFor(true),
      completableOutfits: completable,
      previews: withPreviews
          ? _previews(candidate, index, personalization)
          : const <OutfitPreview>[],
    );
  }

  /// Whether a garment fits the [layer]'s seasons (unknown fits all).
  static bool seasonCompatible(ClothingItem layer, ClothingItem item) =>
      layer.seasons.isEmpty ||
      item.seasons.isEmpty ||
      layer.seasons.intersection(item.seasons).isNotEmpty;

  /// Engine harmony: at most one distinct accent color (empty = neutral).
  static bool harmonious(Iterable<ClothingItem> items) {
    final accents = <String>{};
    for (final item in items) {
      final color = normalizeTurkish(item.color);
      if (color.isEmpty || OutfitRecommendationService.isNeutralColor(color)) {
        continue;
      }
      accents.add(color);
    }
    return accents.length <= 1;
  }

  static String _colorClass(ClothingItem item) {
    final color = normalizeTurkish(item.color);
    return color.isEmpty || OutfitRecommendationService.isNeutralColor(color)
        ? ''
        : color;
  }

  /// Existing base outfits (all owned garments) that [layer] can complete:
  /// every garment season-compatible and the whole outfit harmonious.
  /// Counted from color classes in O(wardrobe), without enumeration.
  int completableOutfits(ClothingItem layer, WardrobeIndex index) {
    Map<String, int> classes(ClothingCategory category) {
      final counts = <String, int>{};
      for (final item in index.of(category)) {
        if (item.id == layer.id || !seasonCompatible(layer, item)) continue;
        final key = _colorClass(item);
        counts[key] = (counts[key] ?? 0) + 1;
      }
      return counts;
    }

    final tops = classes(ClothingCategory.tops);
    final bottoms = classes(ClothingCategory.bottoms);
    final shoes = classes(ClothingCategory.shoes);
    final dresses = classes(ClothingCategory.dresses);
    final layerClass = _colorClass(layer);

    int n(Map<String, int> m, String key) => m[key] ?? 0;
    // Outfits whose accent colors are all within {accent} (or none).
    int within(String accent) {
      int both(Map<String, int> m) =>
          n(m, '') + (accent.isEmpty ? 0 : n(m, accent));
      return both(tops) * both(bottoms) * both(shoes) +
          both(dresses) * both(shoes);
    }

    if (layerClass.isNotEmpty) return within(layerClass);
    // Neutral layer: outfits with at most one accent color.
    final neutralOnly = within('');
    final accents = {
      ...tops.keys,
      ...bottoms.keys,
      ...shoes.keys,
      ...dresses.keys,
    }..remove('');
    var total = neutralOnly;
    for (final accent in accents) {
      total += within(accent) - neutralOnly;
    }
    return total;
  }

  List<OutfitPreview> _previews(ClothingItem candidate, WardrobeIndex index,
      OutfitPersonalization personalization) {
    int score(List<ClothingItem> garments) =>
        _engine.scoreOutfit(garments, personalization: personalization);

    /// Best [previewPool] garments of a category paired with [anchor].
    List<ClothingItem> best(
        ClothingCategory category, List<ClothingItem> anchor,
        {bool Function(ClothingItem)? where}) {
      final pool = index
          .of(category)
          .where((item) => item.id != candidate.id)
          .where(where ?? (_) => true)
          .map((item) => (item, score([...anchor, item])))
          .toList()
        ..sort((a, b) {
          final byScore = b.$2.compareTo(a.$2);
          return byScore != 0 ? byScore : a.$1.id.compareTo(b.$1.id);
        });
      return [for (final entry in pool.take(previewPool)) entry.$1];
    }

    final outfits = <List<ClothingItem>>[];
    final c = [candidate];
    switch (candidate.category) {
      case ClothingCategory.tops:
        for (final b in best(ClothingCategory.bottoms, c)) {
          for (final s in best(ClothingCategory.shoes, c)) {
            outfits.add([candidate, b, s]);
          }
        }
      case ClothingCategory.bottoms:
        for (final t in best(ClothingCategory.tops, c)) {
          for (final s in best(ClothingCategory.shoes, c)) {
            outfits.add([t, candidate, s]);
          }
        }
      case ClothingCategory.shoes:
        for (final t in best(ClothingCategory.tops, c)) {
          for (final b in best(ClothingCategory.bottoms, c)) {
            outfits.add([t, b, candidate]);
          }
        }
        for (final d in best(ClothingCategory.dresses, c)) {
          outfits.add([d, candidate]);
        }
      case ClothingCategory.dresses:
        for (final s in best(ClothingCategory.shoes, c)) {
          outfits.add([candidate, s]);
        }
      case ClothingCategory.outerwear:
      case ClothingCategory.accessories:
        bool fits(ClothingItem item) => seasonCompatible(candidate, item);
        for (final t in best(ClothingCategory.tops, c, where: fits)) {
          for (final b in best(ClothingCategory.bottoms, c, where: fits)) {
            for (final s in best(ClothingCategory.shoes, c, where: fits)) {
              outfits.add([t, b, s, candidate]);
            }
          }
        }
        for (final d in best(ClothingCategory.dresses, c, where: fits)) {
          for (final s in best(ClothingCategory.shoes, c, where: fits)) {
            outfits.add([d, s, candidate]);
          }
        }
        outfits.retainWhere(harmonious);
      case ClothingCategory.other:
        break;
    }
    final ranked = [
      for (final garments in outfits)
        OutfitPreview(
          id: outfitIdOf(garments),
          garments: List.unmodifiable(garments),
          score: score(garments),
        ),
    ]..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        return byScore != 0 ? byScore : a.id.compareTo(b.id);
      });
    return List.unmodifiable(ranked.take(previewCount));
  }

  /// Deterministic outfit ID: sorted garment IDs joined with `|`.
  static String outfitIdOf(Iterable<ClothingItem> garments) =>
      (garments.map((item) => item.id).toList()..sort()).join('|');
}

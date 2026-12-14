import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/models/wardrobe_analysis.dart';
import 'package:smartclothes/features/style_box/models/wardrobe_gap.dart';
import 'package:smartclothes/features/style_box/services/outfit_potential_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

/// Season of a local date (Northern Hemisphere, meteorological).
ClothingSeason seasonOf(DateTime local) => switch (local.month) {
      12 || 1 || 2 => ClothingSeason.winter,
      3 || 4 || 5 => ClothingSeason.spring,
      6 || 7 || 8 => ClothingSeason.summer,
      _ => ClothingSeason.autumn,
    };

const Map<ClothingCategory, String> _categoryNames = {
  ClothingCategory.tops: 'üst giyim',
  ClothingCategory.bottoms: 'alt giyim',
  ClothingCategory.outerwear: 'dış giyim',
  ClothingCategory.dresses: 'elbise',
  ClothingCategory.shoes: 'ayakkabı',
  ClothingCategory.accessories: 'aksesuar',
  ClothingCategory.other: 'diğer',
};

const Map<ClothingOccasion, String> _occasionNames = {
  ClothingOccasion.everyday: 'günlük',
  ClothingOccasion.work: 'iş / ofis',
  ClothingOccasion.formal: 'resmi / özel gün',
  ClothingOccasion.sport: 'spor',
  ClothingOccasion.travel: 'seyahat',
};

/// Finds lasting needs in the user's real wardrobe. Dirty garments are
/// owned and count everywhere here; laundry-only shortages are reported
/// separately as [LaundryGap]s and never as something to buy.
///
/// A gap is only reported with evidence from known garment data: garments
/// without seasons/occasions are treated as fitting all of them (as the
/// outfit engine does), and a category the user does not wear (e.g.
/// dresses) is never a gap by itself.
class WardrobeGapAnalysisService {
  const WardrobeGapAnalysisService();

  static const _potential = OutfitPotentialService();

  WardrobeAnalysis analyze({
    required WardrobeIndex index,
    required StyleBoxPreferences preferences,
    required DateTime now,
    WeatherContext? weather,
  }) {
    final items = index.items;
    final counts = {
      for (final category in ClothingCategory.values)
        category: index.count(category),
    };
    final dataLevel = items.isEmpty
        ? WardrobeDataLevel.empty
        : items.length < WardrobeAnalysis.sufficientItems ||
                index.baseOutfits() == 0
            ? WardrobeDataLevel.limited
            : WardrobeDataLevel.sufficient;
    if (items.isEmpty) {
      return WardrobeAnalysis(
        totalItems: 0,
        cleanItems: 0,
        categoryCounts: counts,
        baseOutfits: 0,
        baseOutfitsToday: 0,
        gaps: const [],
        laundryGaps: const [],
        underusedItems: const [],
        dataLevel: dataLevel,
      );
    }
    final allowed = allowedTemplates(preferences, items);
    final season = seasonOf(now.toLocal());
    final gaps = <WardrobeGap>[
      ..._categoryGaps(index, allowed, season, weather),
      ..._colorGaps(index, allowed, preferences),
      ..._seasonGaps(index, allowed, season),
      ..._occasionGaps(index, allowed, preferences),
      ..._weatherGaps(index, allowed, season, weather),
      ..._styleGaps(index, allowed, preferences),
    ]..removeWhere((gap) => gap.templateIds.isEmpty);
    // Duplicate IDs (e.g. two rules about the same need): keep the first.
    final seen = <String>{};
    gaps.retainWhere((gap) => seen.add(gap.id));

    return WardrobeAnalysis(
      totalItems: items.length,
      cleanItems: index.cleanCount,
      categoryCounts: counts,
      baseOutfits: index.baseOutfits(),
      baseOutfitsToday: index.baseOutfits(cleanOnly: true),
      gaps: List.unmodifiable(gaps),
      laundryGaps: List.unmodifiable(_laundryGaps(index)),
      underusedItems: List.unmodifiable(_underused(index, now)),
      dataLevel: dataLevel,
    );
  }

  /// Templates the user may see: dresses and skirts only for users who own
  /// one or switched them on.
  static List<ClothingTemplate> allowedTemplates(
      StyleBoxPreferences preferences, List<ClothingItem> items) {
    final wearsDresses = preferences.includeDressesAndSkirts ||
        items.any((item) =>
            item.category == ClothingCategory.dresses || isSkirt(item));
    return [
      for (final template in clothingTemplateCatalog)
        if (wearsDresses || !template.isDressOrSkirt) template,
    ];
  }

  static Set<String> _ids(Iterable<ClothingTemplate> templates) =>
      {for (final template in templates) template.id};

  // A. Category gaps ---------------------------------------------------------

  List<WardrobeGap> _categoryGaps(
      WardrobeIndex index,
      List<ClothingTemplate> allowed,
      ClothingSeason season,
      WeatherContext? weather) {
    final gaps = <WardrobeGap>[];
    final hasDressOutfits = index.count(ClothingCategory.dresses) > 0;
    final noOutfit = index.baseOutfits() == 0;
    for (final category in [
      ClothingCategory.tops,
      ClothingCategory.bottoms,
      ClothingCategory.shoes,
    ]) {
      if (index.count(category) > 0) continue;
      // Tops and bottoms are not essential for someone who wears dresses.
      final essential = category == ClothingCategory.shoes || !hasDressOutfits;
      gaps.add(WardrobeGap(
        id: 'category-${category.name}',
        kind: GapKind.category,
        severity: essential && noOutfit
            ? GapSeverity.critical
            : essential
                ? GapSeverity.important
                : GapSeverity.minor,
        title: 'Dolabında ${_categoryNames[category]} yok',
        evidence: noOutfit
            ? 'Şu an tam bir kombin oluşturulamıyor '
                '(üst + alt + ayakkabı veya elbise + ayakkabı).'
            : 'Dolabında hiç ${_categoryNames[category]} parçası yok.',
        templateIds: _ids(allowed.where((t) =>
            t.category == category &&
            t.seasons.contains(season) &&
            (t.isNeutral || category == ClothingCategory.bottoms))),
      ));
    }
    final needsLayer = season == ClothingSeason.winter ||
        season == ClothingSeason.autumn ||
        (weather != null && weather.temperature < 12);
    if (needsLayer && index.count(ClothingCategory.outerwear) == 0) {
      gaps.add(WardrobeGap(
        id: 'category-outerwear',
        kind: GapKind.category,
        severity: GapSeverity.important,
        title: 'Dış giyim parçan yok',
        evidence: weather != null && weather.temperature < 12
            ? 'Hava ${weather.temperature.round()}°C ve dolabında dış giyim '
                'bulunmuyor.'
            : 'Serin mevsimdeyiz ve dolabında dış giyim bulunmuyor.',
        templateIds: _ids(allowed.where((t) =>
            t.category == ClothingCategory.outerwear &&
            t.seasons.contains(season))),
      ));
    }
    return gaps;
  }

  // B. Color gaps -------------------------------------------------------------

  List<WardrobeGap> _colorGaps(WardrobeIndex index,
      List<ClothingTemplate> allowed, StyleBoxPreferences preferences) {
    final gaps = <WardrobeGap>[];
    for (final category in [
      ClothingCategory.tops,
      ClothingCategory.bottoms,
      ClothingCategory.shoes,
    ]) {
      final owned = index.of(category);
      final known =
          owned.where((item) => colorFamilyOf(item.color) != null).toList();
      // Needs a few garments with recognized colors to say anything.
      if (known.length < 2 || known.length < owned.length ~/ 2) continue;
      if (known.any((item) => colorFamilyOf(item.color)!.isNeutral)) continue;
      gaps.add(WardrobeGap(
        id: 'color-neutral-${category.name}',
        kind: GapKind.color,
        severity: GapSeverity.important,
        title: 'Nötr renkli ${_categoryNames[category]} eksik',
        evidence: '${known.length} ${_categoryNames[category]} parçanın '
            'hiçbiri nötr (beyaz, siyah, gri, bej, lacivert…) değil; '
            'renkli parçaları dengelemek zorlaşıyor.',
        templateIds:
            _ids(allowed.where((t) => t.category == category && t.isNeutral)),
      ));
    }
    // Colors the user likes in reference looks but does not own at all.
    final owned = {
      for (final item in index.items) normalizeTurkish(item.color),
    };
    final liked = preferences.personalization.preferredColors.keys
        .map(normalizeTurkish)
        .where((color) => !owned.any((own) => own.contains(color)))
        .toSet();
    final matching = allowed.where(
        (t) => liked.any((color) => normalizeTurkish(t.color).contains(color)));
    if (matching.isNotEmpty) {
      gaps.add(WardrobeGap(
        id: 'color-liked',
        kind: GapKind.color,
        severity: GapSeverity.minor,
        title: 'Sevdiğin renklerde parça az',
        evidence: 'Beğendiğin görünümlerdeki ${liked.join(', ')} '
            'renkleri dolabında yok.',
        templateIds: _ids(matching),
      ));
    }
    return gaps;
  }

  // C. Season gaps ------------------------------------------------------------

  /// Garments with explicit seasons that exclude [season], or none at all.
  static bool _covers(ClothingItem item, ClothingSeason season) =>
      item.seasons.isEmpty || item.seasons.contains(season);

  List<WardrobeGap> _seasonGaps(WardrobeIndex index,
      List<ClothingTemplate> allowed, ClothingSeason current) {
    final gaps = <WardrobeGap>[];
    final tops = index.of(ClothingCategory.tops);
    final bottoms = index.of(ClothingCategory.bottoms);
    final outer = index.of(ClothingCategory.outerwear);
    bool summerReady(ClothingItem item) =>
        _covers(item, ClothingSeason.summer) ||
        item.isBreathable == true ||
        (item.warmthLevel != null && item.warmthLevel! <= 2);
    bool winterReady(ClothingItem item) =>
        _covers(item, ClothingSeason.winter) ||
        (item.warmthLevel != null && item.warmthLevel! >= 4);

    void check(
        ClothingSeason season,
        List<ClothingItem> owned,
        bool Function(ClothingItem) ready,
        ClothingCategory category,
        String title) {
      if (owned.isEmpty || owned.any(ready)) return;
      final relevant = season == current ||
          (season == ClothingSeason.summer &&
              current == ClothingSeason.spring) ||
          (season == ClothingSeason.winter && current == ClothingSeason.autumn);
      gaps.add(WardrobeGap(
        id: 'season-${season.name}-${category.name}',
        kind: GapKind.season,
        severity: relevant ? GapSeverity.important : GapSeverity.minor,
        title: title,
        evidence: '${owned.length} ${_categoryNames[category]} parçanın '
            'hiçbiri bu mevsim için işaretlenmemiş.',
        templateIds: _ids(allowed.where(
            (t) => t.category == category && t.seasons.contains(season))),
      ));
    }

    check(ClothingSeason.summer, tops, summerReady, ClothingCategory.tops,
        'Yazlık üst giyim eksik');
    check(ClothingSeason.summer, bottoms, summerReady, ClothingCategory.bottoms,
        'Yazlık alt giyim eksik');
    check(ClothingSeason.winter, tops, winterReady, ClothingCategory.tops,
        'Kışlık üst giyim eksik');
    check(ClothingSeason.winter, outer, winterReady, ClothingCategory.outerwear,
        'Kışlık dış giyim eksik');
    // Transitional: something for spring/autumn on top of a T-shirt.
    final transitional = [ClothingSeason.spring, ClothingSeason.autumn];
    if (outer.isNotEmpty &&
        !outer.any((item) => transitional.any((s) => _covers(item, s)))) {
      gaps.add(WardrobeGap(
        id: 'season-transitional-outerwear',
        kind: GapKind.season,
        severity: transitional.contains(current)
            ? GapSeverity.important
            : GapSeverity.minor,
        title: 'Geçiş mevsimi için hafif dış giyim eksik',
        evidence: 'Dış giyim parçaların ilkbahar/sonbahar için '
            'işaretlenmemiş.',
        templateIds: _ids(allowed.where((t) =>
            t.category == ClothingCategory.outerwear &&
            t.seasons.containsAll(transitional) &&
            (t.warmthLevel ?? 3) <= 3)),
      ));
    }
    return gaps;
  }

  // D. Occasion gaps -----------------------------------------------------------

  /// Occasions that matter to this user (always everyday).
  static Set<ClothingOccasion> relevantOccasions(StyleBoxPreferences prefs) {
    final styles = prefs.preferredStyles;
    return {
      ClothingOccasion.everyday,
      if (styles.contains(ClothingStyle.classic) ||
          styles.contains(ClothingStyle.elegant) ||
          styles.contains(ClothingStyle.minimal))
        ClothingOccasion.work,
      if (styles.contains(ClothingStyle.elegant) ||
          styles.contains(ClothingStyle.classic))
        ClothingOccasion.formal,
      if (styles.contains(ClothingStyle.sporty)) ClothingOccasion.sport,
    };
  }

  List<WardrobeGap> _occasionGaps(WardrobeIndex index,
      List<ClothingTemplate> allowed, StyleBoxPreferences preferences) {
    final gaps = <WardrobeGap>[];
    bool covers(ClothingItem item, ClothingOccasion o) =>
        item.occasions.isEmpty || item.occasions.contains(o);
    for (final occasion in relevantOccasions(preferences)) {
      for (final category in [ClothingCategory.tops, ClothingCategory.shoes]) {
        final owned = index.of(category);
        if (owned.isEmpty) continue; // a category gap already covers it
        final dressesCover = category == ClothingCategory.tops &&
            index.of(ClothingCategory.dresses).any((d) => covers(d, occasion));
        if (owned.any((item) => covers(item, occasion)) || dressesCover) {
          continue;
        }
        gaps.add(WardrobeGap(
          id: 'occasion-${occasion.name}-${category.name}',
          kind: GapKind.occasion,
          severity: occasion == ClothingOccasion.everyday
              ? GapSeverity.important
              : GapSeverity.minor,
          title: '${_occasionNames[occasion]} için '
              '${_categoryNames[category]} eksik',
          evidence: '${owned.length} ${_categoryNames[category]} parçanın '
              'hiçbiri ${_occasionNames[occasion]} kullanımı için '
              'işaretlenmemiş.',
          templateIds: _ids(allowed.where(
              (t) => t.category == category && t.occasions.contains(occasion))),
        ));
      }
    }
    return gaps;
  }

  // E. Weather gaps ------------------------------------------------------------

  List<WardrobeGap> _weatherGaps(
      WardrobeIndex index,
      List<ClothingTemplate> allowed,
      ClothingSeason season,
      WeatherContext? weather) {
    final gaps = <WardrobeGap>[];
    final outer = index.of(ClothingCategory.outerwear);
    final rainProof = outer.any((item) =>
        item.isWaterproof == true ||
        item.validSubtype == ClothingSubtype.raincoat);
    final rainy = weather?.isRainy ?? false;
    if (!rainProof && season != ClothingSeason.summer) {
      gaps.add(WardrobeGap(
        id: 'weather-rain',
        kind: GapKind.weather,
        severity: rainy ? GapSeverity.important : GapSeverity.minor,
        title: 'Yağmur için dış giyim yok',
        evidence: rainy
            ? 'Bugün yağışlı ve su geçirmez olarak işaretli bir dış giyim '
                'parçan yok.'
            : 'Su geçirmez olarak işaretli bir dış giyim parçan yok.',
        templateIds: _ids(allowed.where((t) =>
            t.isWaterproof == true &&
            (t.category == ClothingCategory.outerwear ||
                t.category == ClothingCategory.shoes))),
      ));
    }
    final cold = weather != null && weather.temperature < 10;
    final warmLayer = [...outer, ...index.of(ClothingCategory.tops)].any(
        (item) =>
            (item.warmthLevel ?? 0) >= 4 ||
            item.validSubtype == ClothingSubtype.coat);
    if (!warmLayer && (cold || season == ClothingSeason.winter)) {
      gaps.add(WardrobeGap(
        id: 'weather-cold',
        kind: GapKind.weather,
        severity: GapSeverity.important,
        title: 'Soğuk hava için sıcak tutan parça eksik',
        evidence: cold
            ? 'Hava ${weather.temperature.round()}°C; sıcak tutan (4–5) '
                'olarak işaretli bir parçan veya montun yok.'
            : 'Kış mevsimi; sıcak tutan (4–5) olarak işaretli bir parçan '
                'veya montun yok.',
        templateIds: _ids(allowed.where((t) => (t.warmthLevel ?? 0) >= 4)),
      ));
    }
    final hot = weather != null && weather.temperature >= 25;
    final light = index.of(ClothingCategory.tops).any(
        (item) => item.isBreathable == true || (item.warmthLevel ?? 99) <= 1);
    if (hot && !light) {
      gaps.add(WardrobeGap(
        id: 'weather-hot',
        kind: GapKind.weather,
        severity: GapSeverity.important,
        title: 'Sıcak hava için hafif parça eksik',
        evidence: 'Hava ${weather.temperature.round()}°C; nefes alan veya '
            'çok hafif olarak işaretli bir üstün yok.',
        templateIds: _ids(allowed.where((t) =>
            t.isBreathable == true &&
            (t.category == ClothingCategory.tops ||
                t.category == ClothingCategory.bottoms))),
      ));
    }
    final windy = (weather?.windSpeedKmh ?? 0) >= 30;
    final windProof = outer.any((item) => item.isWindproof == true);
    if (!windProof && outer.isNotEmpty && windy) {
      gaps.add(WardrobeGap(
        id: 'weather-wind',
        kind: GapKind.weather,
        severity: GapSeverity.minor,
        title: 'Rüzgâra karşı koruyan dış giyim yok',
        evidence: 'Rüzgâr ${weather!.windSpeedKmh!.round()} km/sa; rüzgâr '
            'geçirmez olarak işaretli bir dış giyimin yok.',
        templateIds: _ids(allowed.where((t) =>
            t.category == ClothingCategory.outerwear && t.isWindproof == true)),
      ));
    }
    return gaps;
  }

  // F. Style gaps --------------------------------------------------------------

  List<WardrobeGap> _styleGaps(WardrobeIndex index,
      List<ClothingTemplate> allowed, StyleBoxPreferences preferences) {
    final tagged = index.items.where((item) => item.styles.isNotEmpty).toList();
    // Too few tagged garments to say a style is missing.
    if (tagged.length < 3) return const [];
    final explicit = preferences.personalization.explicitStyles;
    return [
      for (final style in preferences.preferredStyles)
        if (!tagged.any((item) => item.styles.contains(style)))
          WardrobeGap(
            id: 'style-${style.name}',
            kind: GapKind.style,
            severity: explicit.contains(style)
                ? GapSeverity.important
                : GapSeverity.minor,
            title: '${style.label} tarzında parça yok',
            evidence: 'Stil etiketi olan ${tagged.length} parçanın hiçbiri '
                '${style.label} değil.',
            templateIds: _ids(allowed.where((t) => t.styles.contains(style))),
          ),
    ];
  }

  // Laundry and under-used --------------------------------------------------

  /// Dirty base garments and how many outfits they add once washed, using
  /// only garments that are clean now.
  List<LaundryGap> _laundryGaps(WardrobeIndex index) {
    final cleanIndex = WardrobeIndex.build(
      index.ownerId,
      index.items.where((item) => item.laundryStatus == LaundryStatus.clean),
    );
    final gaps = <LaundryGap>[
      for (final item in index.items)
        if (item.laundryStatus == LaundryStatus.dirty &&
            _baseCategories.contains(item.category))
          LaundryGap(
            item: item,
            outfitsWhenClean: _potential
                .potentialOfItem(item, cleanIndex, withPreviews: false)
                .newOutfits,
          ),
    ]..sort((a, b) {
        final byCount = b.outfitsWhenClean.compareTo(a.outfitsWhenClean);
        return byCount != 0 ? byCount : a.item.id.compareTo(b.item.id);
      });
    return gaps;
  }

  static const _baseCategories = {
    ClothingCategory.tops,
    ClothingCategory.bottoms,
    ClothingCategory.shoes,
    ClothingCategory.dresses,
  };

  /// Clean garments not worn for 30+ days (or never) that combine with the
  /// clean wardrobe. Only when the user has some wear history: without it,
  /// "unused" cannot be told apart from "not tracked".
  List<ClothingItem> _underused(WardrobeIndex index, DateTime now) {
    if (!index.items.any((item) => item.wearCount > 0)) return const [];
    final limit = now.toUtc().subtract(const Duration(days: 30));
    final cleanIndex = WardrobeIndex.build(
      index.ownerId,
      index.items.where((item) => item.laundryStatus == LaundryStatus.clean),
    );
    final scored = <(ClothingItem, int)>[
      for (final item in cleanIndex.items)
        if (_baseCategories.contains(item.category) &&
            (item.lastWornAt == null || item.lastWornAt!.isBefore(limit)))
          (
            item,
            _potential
                .potentialOfItem(item, cleanIndex, withPreviews: false)
                .newOutfits,
          ),
    ]
      ..removeWhere((entry) => entry.$2 == 0)
      ..sort((a, b) {
        final byCount = b.$2.compareTo(a.$2);
        return byCount != 0 ? byCount : a.$1.id.compareTo(b.$1.id);
      });
    return [for (final entry in scored.take(5)) entry.$1];
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/models/wardrobe_analysis.dart';
import 'package:smartclothes/features/style_box/models/wardrobe_gap.dart';
import 'package:smartclothes/features/style_box/services/outfit_potential_service.dart';
import 'package:smartclothes/features/style_box/services/wardrobe_gap_analysis_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

import 'style_box_fakes.dart';

void main() {
  const service = WardrobeGapAnalysisService();
  WardrobeAnalysis analyze(List<ClothingItem> wardrobe,
          {StyleBoxPreferences prefs = const StyleBoxPreferences(),
          DateTime? now,
          WeatherContext? weather}) =>
      service.analyze(
        index: WardrobeIndex.build('demo', wardrobe),
        preferences: prefs,
        now: now ?? styleNow,
        weather: weather,
      );
  Set<String> ids(WardrobeAnalysis a) => {for (final g in a.gaps) g.id};

  test('empty wardrobe: no gaps, empty data level', () {
    final a = analyze(const []);
    expect(a.dataLevel, WardrobeDataLevel.empty);
    expect(a.gaps, isEmpty);
  });

  test('missing shoes is a critical category gap', () {
    final a = analyze([
      item('t1', ClothingCategory.tops, color: 'beyaz'),
      item('b1', ClothingCategory.bottoms, color: 'mavi'),
    ]);
    final gap = a.gaps.firstWhere((g) => g.id == 'category-shoes');
    expect(gap.severity, GapSeverity.critical);
    expect(gap.templateIds, isNotEmpty);
    expect(a.dataLevel, WardrobeDataLevel.limited);
    expect(a.baseOutfits, 0);
  });

  test('a dirty garment is owned: no gap, a laundry notice instead', () {
    final wardrobe = fullWardrobe()
        .map((i) =>
            i.id == 't1' ? i.copyWith(laundryStatus: LaundryStatus.dirty) : i)
        .toList();
    final a = analyze(wardrobe);
    expect(ids(a).where((id) => id.startsWith('category-')), isEmpty);
    final notice = a.laundryGaps.single;
    expect(notice.item.id, 't1');
    expect(notice.outfitsWhenClean, 3 * 2);
    expect(
        notice.message,
        'Beyaz tişört şu anda kirli. Temizlendiğinde 6 farklı kombin '
        'oluşturabilirsin.');
    // Only-shoes-dirty wardrobe still has shoes.
    final shoesDirty = fullWardrobe()
        .map((i) => i.category == ClothingCategory.shoes
            ? i.copyWith(laundryStatus: LaundryStatus.dirty)
            : i)
        .toList();
    expect(ids(analyze(shoesDirty)), isNot(contains('category-shoes')));
    expect(analyze(shoesDirty).baseOutfitsToday, 0);
  });

  test('all dirty: owned wardrobe, laundry explained', () {
    final a = analyze(fullWardrobe()
        .map((i) => i.copyWith(laundryStatus: LaundryStatus.dirty))
        .toList());
    expect(a.allDirty, isTrue);
    expect(a.laundryGaps, isNotEmpty);
    expect(ids(a).where((id) => id.startsWith('category-')), isEmpty);
  });

  test('neutral color gap only with enough known colors', () {
    final colorful = [
      item('t1', ClothingCategory.tops, color: 'kırmızı'),
      item('t2', ClothingCategory.tops, color: 'yeşil'),
      item('b1', ClothingCategory.bottoms, color: 'mavi'),
      item('s1', ClothingCategory.shoes, color: 'beyaz'),
    ];
    expect(ids(analyze(colorful)), contains('color-neutral-tops'));
    final unknown = [
      item('t1', ClothingCategory.tops, color: 'desenli'),
      item('t2', ClothingCategory.tops, color: 'çok renkli'),
      item('b1', ClothingCategory.bottoms, color: 'mavi'),
      item('s1', ClothingCategory.shoes, color: 'beyaz'),
    ];
    expect(ids(analyze(unknown)), isNot(contains('color-neutral-tops')));
  });

  test('season gaps need explicit season data', () {
    final summerOnly = [
      for (final id in ['t1', 't2'])
        item(id, ClothingCategory.tops,
            seasons: {ClothingSeason.summer}, warmth: 1),
      item('b1', ClothingCategory.bottoms),
      item('s1', ClothingCategory.shoes),
    ];
    final a = analyze(summerOnly);
    expect(ids(a), contains('season-winter-tops'));
    expect(a.gaps.firstWhere((g) => g.id == 'season-winter-tops').severity,
        GapSeverity.important);
    // No season data → treated as all-season, no gap.
    expect(ids(analyze(fullWardrobe())), isNot(contains('season-winter-tops')));
  });

  test('weather gaps: rain and cold, and no weather still works', () {
    final noRain =
        fullWardrobe().where((i) => i.id != 'o1' && i.id != 's2').toList();
    final rainy = analyze(noRain,
        weather: const WeatherContext(temperature: 8, isRainy: true));
    final rain = rainy.gaps.firstWhere((g) => g.id == 'weather-rain');
    expect(rain.severity, GapSeverity.important);
    expect(rain.templateIds, contains('outer-raincoat'));
    final dry = analyze(noRain);
    expect(dry.gaps.firstWhere((g) => g.id == 'weather-rain').severity,
        GapSeverity.minor);
    expect(ids(analyze(fullWardrobe())), isNot(contains('weather-rain')));
    final noWarm = noRain.where((i) => i.id != 't4').toList();
    expect(ids(analyze(noWarm)), contains('weather-cold'));
    expect(ids(analyze(noWarm, now: DateTime(2026, 7, 1))),
        isNot(contains('weather-cold')));
  });

  test('style gap only for preferred styles with tagged garments', () {
    final tagged = [
      for (final id in ['t1', 't2', 't3'])
        item(id, ClothingCategory.tops, styles: {ClothingStyle.casual}),
      item('b1', ClothingCategory.bottoms),
      item('s1', ClothingCategory.shoes),
    ];
    const elegant = StyleBoxPreferences(
        personalization:
            OutfitPersonalization(explicitStyles: {ClothingStyle.elegant}));
    final a = analyze(tagged, prefs: elegant);
    expect(a.gaps.firstWhere((g) => g.id == 'style-elegant').severity,
        GapSeverity.important);
    expect(ids(analyze(tagged)), isNot(contains('style-elegant')));
    expect(ids(analyze(fullWardrobe(), prefs: elegant)),
        isNot(contains('style-elegant'))); // no style tags at all
  });

  test('occasion gap for a relevant occasion only', () {
    final everydayOnly = [
      item('t1', ClothingCategory.tops, occasions: {ClothingOccasion.everyday}),
      item('b1', ClothingCategory.bottoms),
      item('s1', ClothingCategory.shoes,
          occasions: {ClothingOccasion.everyday}),
    ];
    const classic = StyleBoxPreferences(
        personalization:
            OutfitPersonalization(explicitStyles: {ClothingStyle.classic}));
    expect(ids(analyze(everydayOnly, prefs: classic)),
        containsAll(['occasion-work-tops', 'occasion-formal-shoes']));
    expect(ids(analyze(everydayOnly)), isNot(contains('occasion-work-tops')));
  });

  test('dresses and skirts only for users who wear them', () {
    final a = analyze(fullWardrobe());
    final all = a.gaps.expand((g) => g.templateIds).toSet();
    expect(all.where((id) => id.startsWith('dress-')), isEmpty);
    final allowed = WardrobeGapAnalysisService.allowedTemplates(
        const StyleBoxPreferences(), fullWardrobe());
    expect(allowed.where((t) => t.isDressOrSkirt), isEmpty);
    final withDress = [...fullWardrobe(), item('d1', ClothingCategory.dresses)];
    expect(
        WardrobeGapAnalysisService.allowedTemplates(
                const StyleBoxPreferences(), withDress)
            .where((t) => t.isDressOrSkirt),
        isNotEmpty);
    expect(
        WardrobeGapAnalysisService.allowedTemplates(
                const StyleBoxPreferences(includeDressesAndSkirts: true),
                fullWardrobe())
            .where((t) => t.isDressOrSkirt),
        isNotEmpty);
  });

  test('a complete wardrobe has no category gaps', () {
    final a = analyze(fullWardrobe());
    expect(a.dataLevel, WardrobeDataLevel.sufficient);
    expect(ids(a).where((id) => id.startsWith('category-')), isEmpty);
    expect(a.hasCriticalGap, isFalse);
    expect(a.baseOutfits, 4 * 3 * 2);
  });

  test('under-used garments only with wear history', () {
    expect(analyze(fullWardrobe()).underusedItems, isEmpty);
    final worn = fullWardrobe()
        .map((i) => i.id == 't2'
            ? i.copyWith(wearCount: 3, lastWornAt: styleNow.toUtc())
            : i)
        .toList();
    final a = analyze(worn);
    expect(a.underusedItems, isNotEmpty);
    expect(a.underusedItems.map((i) => i.id), isNot(contains('t2')));
  });
}

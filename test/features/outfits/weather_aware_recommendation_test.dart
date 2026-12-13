import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/outfits/models/suggested_outfit.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/outfits/services/weather_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

void main() {
  const engine = OutfitRecommendationService();
  final timestamp = DateTime.utc(2026, 12, 13);

  ClothingItem item(
    String id,
    ClothingCategory category, {
    String owner = 'demo',
    String color = 'siyah',
    LaundryStatus status = LaundryStatus.clean,
    bool favorite = false,
    ClothingSubtype? subtype,
    int? warmth,
    Set<ClothingSeason> seasons = const {},
    Set<ClothingStyle> styles = const {},
  }) =>
      ClothingItem(
        id: id,
        ownerId: owner,
        name: id,
        category: category,
        color: color,
        laundryStatus: status,
        isFavorite: favorite,
        subtype: subtype,
        warmthLevel: warmth,
        seasons: seasons,
        styles: styles,
        createdAt: timestamp,
        updatedAt: timestamp,
      );

  List<String> ids(Iterable<SuggestedOutfit> outfits) =>
      outfits.map((outfit) => outfit.id).toList();

  group('without weather data', () {
    final wardrobe = [
      item('top-a', ClothingCategory.tops, color: 'beyaz', favorite: true),
      item('top-b', ClothingCategory.tops, color: 'kırmızı'),
      item('pants', ClothingCategory.bottoms, color: 'lacivert'),
      item('shoe', ClothingCategory.shoes),
      item('coat', ClothingCategory.outerwear, subtype: ClothingSubtype.coat),
    ];

    test('results, scores and order are exactly those of Commit #13', () {
      final legacy = engine.recommend(ownerId: 'demo', wardrobe: wardrobe);
      final explicitNull =
          engine.recommend(ownerId: 'demo', wardrobe: wardrobe, weather: null);
      expect(ids(legacy), ['pants|shoe|top-a', 'pants|shoe|top-b']);
      expect(legacy.map((e) => e.score), [19, 14]);
      expect(ids(explicitNull), ids(legacy));
      expect(explicitNull.map((e) => e.score), [19, 14]);
      // No season filter and no weather: the coat is not added (#12 rule).
      expect(legacy.expand((e) => e.items).map((e) => e.id),
          isNot(contains('coat')));
      expect(legacy.every((e) => e.weatherScore == 0), isTrue);
      expect(legacy.first.reasons, isNot(contains('Bugünkü sıcaklığa uygun')));
    });

    test('winter filter still adds the coat as before', () {
      final results = engine.recommend(
        ownerId: 'demo',
        wardrobe: wardrobe,
        season: ClothingSeason.winter,
      );
      expect(results.first.items.map((e) => e.id), contains('coat'));
    });
  });

  test('cold weather adds a clean coat even without a season filter', () {
    final wardrobe = [
      item('tee', ClothingCategory.tops),
      item('pants', ClothingCategory.bottoms),
      item('shoe', ClothingCategory.shoes),
      item('coat', ClothingCategory.outerwear, subtype: ClothingSubtype.coat),
    ];
    final results = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      weather: const WeatherContext(temperature: 5),
    );
    expect(results.single.items.map((e) => e.id), contains('coat'));
    expect(results.single.reasons, contains('Soğuk hava için katmanlı kombin'));
    expect(results.single.weatherSignals, contains(WeatherSignal.coldLayering));
  });

  test('dresses also get a weather layer', () {
    final wardrobe = [
      item('dress', ClothingCategory.dresses),
      item('boots', ClothingCategory.shoes, subtype: ClothingSubtype.boots),
      item('coat', ClothingCategory.outerwear, subtype: ClothingSubtype.coat),
    ];
    final results = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      weather: const WeatherContext(temperature: -3, isSnowy: true),
    );
    expect(results.single.items.map((e) => e.id).toSet(),
        {'dress', 'boots', 'coat'});
    expect(results.single.reasons, contains('Karlı havaya uygun'));
  });

  test('hot weather does not add outerwear', () {
    final wardrobe = [
      item('tee', ClothingCategory.tops),
      item('pants', ClothingCategory.bottoms),
      item('shoe', ClothingCategory.shoes),
      item('coat', ClothingCategory.outerwear, subtype: ClothingSubtype.coat),
    ];
    final results = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      weather: const WeatherContext(temperature: 32),
    );
    expect(results.single.items.map((e) => e.id), isNot(contains('coat')));
  });

  test('rain picks the raincoat over a heavy coat and explains why', () {
    final wardrobe = [
      item('tee', ClothingCategory.tops),
      item('pants', ClothingCategory.bottoms),
      item('boots', ClothingCategory.shoes, subtype: ClothingSubtype.boots),
      item('coat', ClothingCategory.outerwear, subtype: ClothingSubtype.coat),
      item('raincoat', ClothingCategory.outerwear,
          subtype: ClothingSubtype.raincoat),
    ];
    final results = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      weather: const WeatherContext(temperature: 14, isRainy: true),
    );
    final chosen = results.single.items.map((e) => e.id);
    expect(chosen, contains('raincoat'));
    expect(chosen, isNot(contains('coat')));
    expect(results.single.reasons, contains('Yağmurlu havaya uygun'));
  });

  test('weather re-ranks: light top beats a favourite sweater at 30 °C', () {
    final wardrobe = [
      item('sweater', ClothingCategory.tops,
          subtype: ClothingSubtype.sweater, favorite: true),
      item('tee', ClothingCategory.tops, subtype: ClothingSubtype.tshirt),
      item('pants', ClothingCategory.bottoms),
      item('shoe', ClothingCategory.shoes),
    ];
    final neutral = engine.recommend(ownerId: 'demo', wardrobe: wardrobe);
    expect(neutral.first.items.first.id, 'sweater');
    final hot = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      weather: const WeatherContext(temperature: 30),
    );
    expect(hot.first.items.map((e) => e.id), contains('tee'));
    expect(hot.first.reasons, contains('Sıcak hava için hafif parçalar'));
  });

  test('dirty or foreign garments are never suggested, whatever the weather',
      () {
    final wardrobe = [
      item('tee', ClothingCategory.tops),
      item('pants', ClothingCategory.bottoms),
      item('shoe', ClothingCategory.shoes),
      item('dirty-raincoat', ClothingCategory.outerwear,
          subtype: ClothingSubtype.raincoat, status: LaundryStatus.dirty),
      item('foreign-raincoat', ClothingCategory.outerwear,
          subtype: ClothingSubtype.raincoat, owner: 'someone-else'),
      item('foreign-boots', ClothingCategory.shoes,
          subtype: ClothingSubtype.boots, owner: 'someone-else'),
      item('dirty-boots', ClothingCategory.shoes,
          subtype: ClothingSubtype.boots, status: LaundryStatus.dirty),
    ];
    for (final weather in const [
      WeatherContext(temperature: 12, isRainy: true),
      WeatherContext(temperature: -4, isSnowy: true),
      WeatherContext(temperature: 15, windSpeedKmh: 50),
    ]) {
      final results = engine.recommend(
          ownerId: 'demo', wardrobe: wardrobe, weather: weather);
      final used = results.expand((e) => e.items).map((e) => e.id).toSet();
      expect(used, isNot(contains('dirty-raincoat')));
      expect(used, isNot(contains('foreign-raincoat')));
      expect(used, isNot(contains('foreign-boots')));
      expect(used, isNot(contains('dirty-boots')));
      expect(results.expand((e) => e.items).every((e) => e.ownerId == 'demo'),
          isTrue);
    }
  });

  test('manual season filter is not overridden by the weather', () {
    final wardrobe = [
      item('wool-sweater', ClothingCategory.tops,
          subtype: ClothingSubtype.sweater, seasons: {ClothingSeason.winter}),
      item('tee', ClothingCategory.tops, seasons: {ClothingSeason.summer}),
      item('pants', ClothingCategory.bottoms),
      item('shoe', ClothingCategory.shoes),
    ];
    final results = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      season: ClothingSeason.summer,
      weather: const WeatherContext(temperature: -5),
    );
    final used = results.expand((e) => e.items).map((e) => e.id);
    expect(used, contains('tee'));
    expect(used, isNot(contains('wool-sweater')));
  });

  test('style personalization still applies alongside weather', () {
    final wardrobe = [
      item('minimal-top', ClothingCategory.tops,
          styles: {ClothingStyle.minimal}),
      item('pants', ClothingCategory.bottoms),
      item('shoe', ClothingCategory.shoes),
    ];
    const personalization =
        OutfitPersonalization(explicitStyles: {ClothingStyle.minimal});
    final results = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      personalization: personalization,
      weather: const WeatherContext(temperature: 20),
    );
    expect(results.single.reasons, contains('Tarz tercihlerinle uyumlu'));
    final neutralWeather = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      weather: const WeatherContext(temperature: 20),
    );
    expect(results.single.score - neutralWeather.single.score,
        personalization.styleBonus(wardrobe));
  });

  test('at most five unique outfits are returned with weather', () {
    final wardrobe = [
      for (var i = 0; i < 3; i++) item('top-$i', ClothingCategory.tops),
      for (var i = 0; i < 3; i++) item('bottom-$i', ClothingCategory.bottoms),
      item('sneakers', ClothingCategory.shoes,
          subtype: ClothingSubtype.sneakers),
      item('boots', ClothingCategory.shoes, subtype: ClothingSubtype.boots),
      item('jacket', ClothingCategory.outerwear,
          subtype: ClothingSubtype.jacket),
    ];
    final results = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      weather: const WeatherContext(temperature: 8, isRainy: true),
    );
    expect(results, hasLength(5));
    expect(ids(results).toSet(), hasLength(5));
    // Deterministic: same input, same order.
    final again = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe.reversed.toList(),
      weather: const WeatherContext(temperature: 8, isRainy: true),
    );
    expect(ids(again), ids(results));
  });

  test('when nothing suits the weather the best owned pieces are flagged', () {
    final wardrobe = [
      item('sweater', ClothingCategory.tops, subtype: ClothingSubtype.sweater),
      item('pants', ClothingCategory.bottoms),
      item('boots', ClothingCategory.shoes, subtype: ClothingSubtype.boots),
    ];
    final results = engine.recommend(
      ownerId: 'demo',
      wardrobe: wardrobe,
      weather: const WeatherContext(temperature: 35),
    );
    expect(results, hasLength(1));
    expect(results.single.isWeatherCompromise, isTrue);
    expect(results.single.reasons, isNot(contains('Bugünkü sıcaklığa uygun')));
  });

  test('weatherNeedsOuterwear mirrors the scoring rules', () {
    expect(engine.weatherNeedsOuterwear(const WeatherContext(temperature: 3)),
        isTrue);
    expect(engine.weatherNeedsOuterwear(const WeatherContext(temperature: 22)),
        isFalse);
  });
}

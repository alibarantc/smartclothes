import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/outfits/services/weather_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

void main() {
  const scoring = WeatherScoringService();
  final timestamp = DateTime.utc(2026, 12, 13);

  ClothingItem garment(
    String id,
    ClothingCategory category, {
    ClothingSubtype? subtype,
    int? warmth,
    bool? waterproof,
    bool? windproof,
    bool? breathable,
    Set<ClothingSeason> seasons = const {},
  }) =>
      ClothingItem(
        id: id,
        ownerId: 'demo',
        name: id,
        category: category,
        color: 'siyah',
        subtype: subtype,
        warmthLevel: warmth,
        isWaterproof: waterproof,
        isWindproof: windproof,
        isBreathable: breathable,
        seasons: seasons,
        createdAt: timestamp,
        updatedAt: timestamp,
      );

  WeatherContext weather(
    double temperature, {
    bool rain = false,
    bool snow = false,
    double? wind,
  }) =>
      WeatherContext(
        temperature: temperature,
        isRainy: rain,
        isSnowy: snow,
        windSpeedKmh: wind,
      );

  group('temperature bands cover every value without gaps', () {
    final cases = <double, TemperatureBand>{
      -20: TemperatureBand.freezing,
      -0.01: TemperatureBand.freezing,
      0: TemperatureBand.cold,
      9: TemperatureBand.cold,
      9.99: TemperatureBand.cold,
      10: TemperatureBand.cool,
      16: TemperatureBand.cool,
      16.5: TemperatureBand.cool,
      17: TemperatureBand.mild,
      23: TemperatureBand.mild,
      23.9: TemperatureBand.mild,
      24: TemperatureBand.warm,
      29: TemperatureBand.warm,
      29.99: TemperatureBand.warm,
      30: TemperatureBand.hot,
      42: TemperatureBand.hot,
    };
    cases.forEach((temperature, band) {
      test('$temperature °C → ${band.name}', () {
        expect(WeatherScoringService.bandFor(temperature), band);
      });
    });
  });

  final tee =
      garment('tee', ClothingCategory.tops, subtype: ClothingSubtype.tshirt);
  final sweater = garment('sweater', ClothingCategory.tops,
      subtype: ClothingSubtype.sweater);
  final jeans = garment('jeans', ClothingCategory.bottoms);
  final sneakers = garment('sneakers', ClothingCategory.shoes,
      subtype: ClothingSubtype.sneakers);
  final boots =
      garment('boots', ClothingCategory.shoes, subtype: ClothingSubtype.boots);
  final sandals = garment('sandals', ClothingCategory.shoes,
      subtype: ClothingSubtype.sandals);
  final coat = garment('coat', ClothingCategory.outerwear,
      subtype: ClothingSubtype.coat);
  final jacket = garment('jacket', ClothingCategory.outerwear,
      subtype: ClothingSubtype.jacket);
  final raincoat = garment('raincoat', ClothingCategory.outerwear,
      subtype: ClothingSubtype.raincoat);

  test('below 0 °C a thick coat is strongly preferred', () {
    final withCoat = scoring.score([sweater, jeans, boots, coat], weather(-5));
    final without = scoring.score([sweater, jeans, boots], weather(-5));
    expect(withCoat.points, greaterThan(without.points));
    // Missing the coat costs more than the coat bonus alone.
    expect(
        withCoat.points - without.points,
        WeatherScoreWeights.heavyOuterwearFreezing -
            WeatherScoreWeights.missingOuterwearFreezing);
    expect(withCoat.signals, contains(WeatherSignal.coldLayering));
  });

  test('0–9 °C favours sweaters, boots and a coat over summer pieces', () {
    final warm = scoring.score([sweater, jeans, boots, coat], weather(5));
    final light = scoring.score([tee, jeans, sandals], weather(5));
    expect(warm.points, greaterThan(light.points));
    expect(warm.signals, contains(WeatherSignal.temperatureMatch));
    expect(light.signals, isNot(contains(WeatherSignal.temperatureMatch)));
  });

  test('10–16 °C rewards a light layer', () {
    final layered = scoring.score([tee, jeans, sneakers, jacket], weather(13));
    final plain = scoring.score([tee, jeans, sneakers], weather(13));
    expect(layered.points - plain.points, WeatherScoreWeights.layerCool);
  });

  test('17–23 °C penalises heavy coats', () {
    final coatPoints =
        scoring.score([tee, jeans, sneakers, coat], weather(20)).points;
    final plain = scoring.score([tee, jeans, sneakers], weather(20)).points;
    expect(coatPoints - plain, WeatherScoreWeights.heavyOuterwearMild);
  });

  test('24–29 °C favours t-shirts and light pieces', () {
    final light = scoring.score([tee, jeans, sneakers], weather(26));
    final heavy = scoring.score([sweater, jeans, boots], weather(26));
    expect(light.points, greaterThan(heavy.points));
    expect(light.signals, contains(WeatherSignal.hotLight));
    expect(heavy.signals, isNot(contains(WeatherSignal.hotLight)));
  });

  test('30 °C and above strongly penalises thick outerwear', () {
    final breathableTee = garment('linen', ClothingCategory.tops,
        subtype: ClothingSubtype.tshirt, breathable: true);
    final withCoat =
        scoring.score([breathableTee, jeans, sandals, coat], weather(34));
    final without = scoring.score([breathableTee, jeans, sandals], weather(34));
    expect(without.points - withCoat.points,
        -WeatherScoreWeights.heavyOuterwearHot);
    expect(without.signals, contains(WeatherSignal.hotLight));
    expect(withCoat.signals, isNot(contains(WeatherSignal.hotLight)));
  });

  test('rain rewards waterproof layers and shoes, penalises open shoes', () {
    final ready =
        scoring.score([tee, jeans, boots, raincoat], weather(14, rain: true));
    final open = scoring.score([tee, jeans, sandals], weather(14, rain: true));
    expect(ready.signals, contains(WeatherSignal.rainReady));
    expect(open.signals, isNot(contains(WeatherSignal.rainReady)));
    expect(ready.points, greaterThan(open.points));

    final dry = scoring.score([tee, jeans, sandals], weather(14));
    expect(dry.points - open.points, -WeatherScoreWeights.openShoesRain);
  });

  test('an explicitly waterproof jacket counts for rain', () {
    final shell = garment('shell', ClothingCategory.outerwear,
        subtype: ClothingSubtype.jacket, waterproof: true);
    final result =
        scoring.score([tee, jeans, sneakers, shell], weather(12, rain: true));
    expect(result.signals, contains(WeatherSignal.rainReady));
  });

  test('snow rewards boots and a thick coat', () {
    final ready =
        scoring.score([sweater, jeans, boots, coat], weather(-2, snow: true));
    final poor =
        scoring.score([sweater, jeans, sandals], weather(-2, snow: true));
    expect(ready.signals, contains(WeatherSignal.snowReady));
    expect(poor.signals, isNot(contains(WeatherSignal.snowReady)));
    expect(ready.points - poor.points, greaterThan(20));
  });

  test('wind protection counts from 30 km/h', () {
    final windbreaker = garment('windbreaker', ClothingCategory.outerwear,
        subtype: ClothingSubtype.jacket, windproof: true);
    final outfit = [tee, jeans, sneakers, windbreaker];
    final calm = scoring.score(outfit, weather(13, wind: 29.9));
    final windy = scoring.score(outfit, weather(13, wind: 30));
    expect(calm.signals, isNot(contains(WeatherSignal.windReady)));
    expect(windy.signals, contains(WeatherSignal.windReady));
    expect(windy.points - calm.points, WeatherScoreWeights.windproofOuterwear);
    expect(scoring.isWindy(weather(13, wind: 30)), isTrue);
    expect(scoring.isWindy(weather(13)), isFalse);
  });

  test('unknown properties are never treated as verified', () {
    final unknownJacket = garment('mystery', ClothingCategory.outerwear);
    final result = scoring.score(
      [tee, jeans, sneakers, unknownJacket],
      weather(12, rain: true, wind: 45),
    );
    expect(result.signals, isNot(contains(WeatherSignal.rainReady)));
    expect(result.signals, isNot(contains(WeatherSignal.windReady)));
    expect(scoring.warmthOf(unknownJacket), isNull);
  });

  test('explicit warmth wins over subtype default; mismatched subtype ignored',
      () {
    final thinSweater = garment('thin', ClothingCategory.tops,
        subtype: ClothingSubtype.sweater, warmth: 2);
    expect(scoring.warmthOf(thinSweater), 2);
    final wrongSubtype = garment('odd', ClothingCategory.bottoms,
        subtype: ClothingSubtype.boots);
    expect(wrongSubtype.validSubtype, isNull);
    expect(scoring.warmthOf(wrongSubtype), isNull);
  });

  test('season tags help when warmth is unknown', () {
    final winterPants = garment('wool', ClothingCategory.bottoms,
        seasons: {ClothingSeason.winter});
    final summerPants = garment('linen', ClothingCategory.bottoms,
        seasons: {ClothingSeason.summer});
    final cold = weather(3);
    expect(
        scoring.score([winterPants], cold).points,
        WeatherScoreWeights.seasonMatch +
            WeatherScoreWeights.missingOuterwearCold);
    expect(
        scoring.score([summerPants], cold).points,
        WeatherScoreWeights.seasonMismatch +
            WeatherScoreWeights.missingOuterwearCold);
  });

  test('outerwear is needed for cold, rain, snow or strong wind only', () {
    expect(scoring.needsOuterwear(weather(5)), isTrue);
    expect(scoring.needsOuterwear(weather(16.9)), isTrue);
    expect(scoring.needsOuterwear(weather(20)), isFalse);
    expect(scoring.needsOuterwear(weather(26, rain: true)), isTrue);
    expect(scoring.needsOuterwear(weather(20, wind: 35)), isTrue);
    expect(scoring.needsOuterwear(weather(31)), isFalse);
  });

  test('scoring is deterministic', () {
    final outfit = [tee, jeans, sneakers, jacket];
    final first = scoring.score(outfit, weather(12, rain: true));
    final second = scoring.score(outfit.reversed, weather(12, rain: true));
    expect(first.points, second.points);
    expect(first.signals, second.signals);
  });
}

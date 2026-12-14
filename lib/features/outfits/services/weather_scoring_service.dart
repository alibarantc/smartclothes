import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

/// Feels-like temperature bands. Lower bounds are inclusive and upper bounds
/// exclusive, so every value (including fractions such as 9.5 °C) falls into
/// exactly one band:
///
/// | Band     | Range (°C)    |
/// |----------|---------------|
/// | freezing | t < 0         |
/// | cold     | 0 ≤ t < 10    |
/// | cool     | 10 ≤ t < 17   |
/// | mild     | 17 ≤ t < 24   |
/// | warm     | 24 ≤ t < 30   |
/// | hot      | t ≥ 30        |
enum TemperatureBand { freezing, cold, cool, mild, warm, hot }

/// Facts the scoring actually found, used to explain a suggestion. A reason
/// is shown only when its signal is present.
enum WeatherSignal {
  temperatureMatch,
  coldLayering,
  hotLight,
  rainReady,
  snowReady,
  windReady,
}

extension WeatherSignalReason on WeatherSignal {
  String get reason => switch (this) {
        WeatherSignal.temperatureMatch => 'Bugünkü sıcaklığa uygun',
        WeatherSignal.coldLayering => 'Soğuk hava için katmanlı kombin',
        WeatherSignal.hotLight => 'Sıcak hava için hafif parçalar',
        WeatherSignal.rainReady => 'Yağmurlu havaya uygun',
        WeatherSignal.snowReady => 'Karlı havaya uygun',
        WeatherSignal.windReady => 'Rüzgarlı havaya uygun',
      };
}

class WeatherScore {
  const WeatherScore({required this.points, required this.signals});

  static const WeatherScore neutral =
      WeatherScore(points: 0, signals: <WeatherSignal>{});

  final int points;
  final Set<WeatherSignal> signals;
}

/// All weather points in one place. See `docs/weather-integration.md` for
/// the full table. Values are added to the existing #12/#13 outfit score.
abstract final class WeatherScoreWeights {
  // Per garment (tops, bottoms, dresses, shoes).
  /// Known warmth inside the band's target range.
  static const int warmthMatch = 4;

  /// Known warmth two or more levels outside the target range.
  static const int warmthMismatch = -4;

  /// Unknown warmth, but the garment's seasons fit the band.
  static const int seasonMatch = 2;

  /// Unknown warmth and the garment is tagged only for the opposite season.
  static const int seasonMismatch = -2;

  /// Breathable garment in warm or hot weather.
  static const int breathableInHeat = 2;

  // Outerwear by temperature band.
  static const int heavyOuterwearFreezing = 8;
  static const int otherOuterwearFreezing = 3;
  static const int missingOuterwearFreezing = -6;
  static const int outerwearCold = 5;
  static const int missingOuterwearCold = -3;
  static const int layerCool = 3;
  static const int heavyOuterwearMild = -3;
  static const int heavyOuterwearWarm = -6;
  static const int lightOuterwearWarm = -2;
  static const int heavyOuterwearHot = -12;
  static const int lightOuterwearHot = -4;

  // Rain.
  static const int waterproofOuterwearRain = 6;
  static const int rainReadyShoes = 3;
  static const int openShoesRain = -6;

  // Snow.
  static const int bootsSnow = 6;
  static const int heavyOuterwearSnow = 6;
  static const int openShoesSnow = -8;

  // Strong wind.
  static const int windproofOuterwear = 5;
}

/// Rule-based, explainable weather scoring. Pure and deterministic: the same
/// garments and weather always give the same score.
class WeatherScoringService {
  const WeatherScoringService();

  /// Wind speed (km/h) from which wind protection is rewarded.
  static const double strongWindKmh = 30;

  /// Warmth assumed from a garment subtype when the user gave no explicit
  /// warmth level. The subtype itself is a user choice, so this is not a
  /// guess from the garment's name.
  static const Map<ClothingSubtype, int> subtypeWarmth = {
    ClothingSubtype.tshirt: 1,
    ClothingSubtype.shirt: 2,
    ClothingSubtype.sweater: 4,
    ClothingSubtype.sweatshirt: 3,
    ClothingSubtype.coat: 5,
    ClothingSubtype.jacket: 3,
    ClothingSubtype.raincoat: 2,
    ClothingSubtype.boots: 4,
    ClothingSubtype.sneakers: 2,
    ClothingSubtype.sandals: 1,
    ClothingSubtype.classicShoes: 2,
  };

  static TemperatureBand bandFor(double temperature) {
    if (temperature < 0) return TemperatureBand.freezing;
    if (temperature < 10) return TemperatureBand.cold;
    if (temperature < 17) return TemperatureBand.cool;
    if (temperature < 24) return TemperatureBand.mild;
    if (temperature < 30) return TemperatureBand.warm;
    return TemperatureBand.hot;
  }

  /// Inclusive warmth range (1–5) suited to a band for non-outerwear pieces.
  static (int, int) targetWarmth(TemperatureBand band) => switch (band) {
        TemperatureBand.freezing => (3, 5),
        TemperatureBand.cold => (3, 5),
        TemperatureBand.cool => (2, 4),
        TemperatureBand.mild => (1, 3),
        TemperatureBand.warm => (1, 2),
        TemperatureBand.hot => (1, 2),
      };

  static Set<ClothingSeason> _preferredSeasons(TemperatureBand band) =>
      switch (band) {
        TemperatureBand.freezing => const {ClothingSeason.winter},
        TemperatureBand.cold => const {
            ClothingSeason.winter,
            ClothingSeason.autumn,
          },
        TemperatureBand.cool => const {
            ClothingSeason.autumn,
            ClothingSeason.spring,
          },
        TemperatureBand.mild => const {
            ClothingSeason.spring,
            ClothingSeason.autumn,
          },
        TemperatureBand.warm => const {
            ClothingSeason.summer,
            ClothingSeason.spring,
          },
        TemperatureBand.hot => const {ClothingSeason.summer},
      };

  static Set<ClothingSeason> _oppositeSeasons(TemperatureBand band) =>
      switch (band) {
        TemperatureBand.freezing || TemperatureBand.cold => const {
            ClothingSeason.summer
          },
        TemperatureBand.warm || TemperatureBand.hot => const {
            ClothingSeason.winter
          },
        TemperatureBand.cool ||
        TemperatureBand.mild =>
          const <ClothingSeason>{},
      };

  bool isWindy(WeatherContext weather) =>
      (weather.windSpeedKmh ?? 0) >= strongWindKmh;

  /// Whether the weather calls for an outer layer, independent of the
  /// manually selected season filter.
  bool needsOuterwear(WeatherContext weather) {
    final band = bandFor(weather.temperature);
    return band == TemperatureBand.freezing ||
        band == TemperatureBand.cold ||
        band == TemperatureBand.cool ||
        weather.isRainy ||
        weather.isSnowy ||
        isWindy(weather);
  }

  /// Explicit warmth level first, then the subtype default, else unknown.
  int? warmthOf(ClothingItem item) {
    final explicit = item.warmthLevel;
    if (explicit != null) return explicit;
    final subtype = item.validSubtype;
    return subtype == null ? null : subtypeWarmth[subtype];
  }

  bool _isWaterproofOuterwear(ClothingItem item) =>
      item.category == ClothingCategory.outerwear &&
      (item.isWaterproof == true ||
          item.validSubtype == ClothingSubtype.raincoat);

  bool _isOpenShoe(ClothingItem item) =>
      item.category == ClothingCategory.shoes &&
      item.validSubtype == ClothingSubtype.sandals;

  bool _isBoot(ClothingItem item) =>
      item.category == ClothingCategory.shoes &&
      item.validSubtype == ClothingSubtype.boots;

  bool _isRainReadyShoe(ClothingItem item) =>
      item.category == ClothingCategory.shoes &&
      (item.isWaterproof == true || _isBoot(item));

  WeatherScore score(Iterable<ClothingItem> garments, WeatherContext weather) {
    final items = garments.toList();
    final band = bandFor(weather.temperature);
    final (minWarmth, maxWarmth) = targetWarmth(band);
    final preferred = _preferredSeasons(band);
    final opposite = _oppositeSeasons(band);
    final heat = band == TemperatureBand.warm || band == TemperatureBand.hot;

    var points = 0;
    var matched = 0;
    var mismatched = 0;
    var lightPieces = 0;
    var warmKnownPieces = 0;

    final outerwear = <ClothingItem>[];
    for (final item in items) {
      if (item.category == ClothingCategory.outerwear) {
        outerwear.add(item);
        continue;
      }
      final warmth = warmthOf(item);
      if (warmth != null) {
        final distance = warmth < minWarmth
            ? minWarmth - warmth
            : warmth > maxWarmth
                ? warmth - maxWarmth
                : 0;
        if (distance == 0) {
          points += WeatherScoreWeights.warmthMatch;
          matched++;
        } else if (distance >= 2) {
          points += WeatherScoreWeights.warmthMismatch;
          mismatched++;
        }
        if (warmth <= 2) lightPieces++;
        if (warmth >= 3) warmKnownPieces++;
      } else if (item.seasons.isNotEmpty) {
        if (item.seasons.any(preferred.contains)) {
          points += WeatherScoreWeights.seasonMatch;
          matched++;
        } else if (opposite.isNotEmpty &&
            item.seasons.every(opposite.contains)) {
          points += WeatherScoreWeights.seasonMismatch;
          mismatched++;
        }
      }
      if (heat && item.isBreathable == true) {
        points += WeatherScoreWeights.breathableInHeat;
        lightPieces++;
      }
    }

    final outerwearPoints = _outerwearPoints(band, outerwear);
    points += outerwearPoints;

    final signals = <WeatherSignal>{};
    if (matched >= 2 && mismatched == 0 && outerwearPoints >= 0) {
      signals.add(WeatherSignal.temperatureMatch);
    }
    if ((band == TemperatureBand.freezing || band == TemperatureBand.cold) &&
        outerwear.isNotEmpty &&
        outerwearPoints > 0) {
      signals.add(WeatherSignal.coldLayering);
    }
    final heavyLayer = outerwear.any((item) => (warmthOf(item) ?? 0) >= 3);
    if (heat &&
        !heavyLayer &&
        mismatched == 0 &&
        warmKnownPieces == 0 &&
        lightPieces > 0) {
      signals.add(WeatherSignal.hotLight);
    }

    final openShoes = items.any(_isOpenShoe);
    if (weather.isRainy) {
      final waterproofLayer = outerwear.any(_isWaterproofOuterwear);
      final rainShoes = items.any(_isRainReadyShoe);
      if (waterproofLayer) {
        points += WeatherScoreWeights.waterproofOuterwearRain;
      }
      if (rainShoes) points += WeatherScoreWeights.rainReadyShoes;
      if (openShoes) points += WeatherScoreWeights.openShoesRain;
      if ((waterproofLayer || rainShoes) && !openShoes) {
        signals.add(WeatherSignal.rainReady);
      }
    }

    if (weather.isSnowy) {
      final boots = items.any(_isBoot);
      final warmLayer = outerwear.any((item) => (warmthOf(item) ?? 0) >= 4);
      if (boots) points += WeatherScoreWeights.bootsSnow;
      if (warmLayer) points += WeatherScoreWeights.heavyOuterwearSnow;
      if (openShoes) points += WeatherScoreWeights.openShoesSnow;
      if ((boots || warmLayer) && !openShoes) {
        signals.add(WeatherSignal.snowReady);
      }
    }

    if (isWindy(weather) && outerwear.any((item) => item.isWindproof == true)) {
      points += WeatherScoreWeights.windproofOuterwear;
      signals.add(WeatherSignal.windReady);
    }

    return WeatherScore(
      points: points,
      signals: Set<WeatherSignal>.unmodifiable(signals),
    );
  }

  int _outerwearPoints(TemperatureBand band, List<ClothingItem> outerwear) {
    final warmths = outerwear.map(warmthOf).toList();
    final hasAny = outerwear.isNotEmpty;
    final hasHeavy = warmths.any((warmth) => (warmth ?? 0) >= 4);
    final hasMediumOrHeavy = warmths.any((warmth) => (warmth ?? 0) >= 3);
    switch (band) {
      case TemperatureBand.freezing:
        if (hasHeavy) return WeatherScoreWeights.heavyOuterwearFreezing;
        if (hasAny) return WeatherScoreWeights.otherOuterwearFreezing;
        return WeatherScoreWeights.missingOuterwearFreezing;
      case TemperatureBand.cold:
        return hasAny
            ? WeatherScoreWeights.outerwearCold
            : WeatherScoreWeights.missingOuterwearCold;
      case TemperatureBand.cool:
        final suitable = warmths.any((warmth) => warmth == null || warmth <= 4);
        return suitable ? WeatherScoreWeights.layerCool : 0;
      case TemperatureBand.mild:
        return hasHeavy ? WeatherScoreWeights.heavyOuterwearMild : 0;
      case TemperatureBand.warm:
        if (hasMediumOrHeavy) return WeatherScoreWeights.heavyOuterwearWarm;
        return hasAny ? WeatherScoreWeights.lightOuterwearWarm : 0;
      case TemperatureBand.hot:
        if (hasMediumOrHeavy) return WeatherScoreWeights.heavyOuterwearHot;
        return hasAny ? WeatherScoreWeights.lightOuterwearHot : 0;
    }
  }
}

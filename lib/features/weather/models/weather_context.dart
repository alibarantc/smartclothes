import 'package:smartclothes/features/weather/models/weather_model.dart';

/// The weather facts the outfit engine is allowed to use.
///
/// Built from a [WeatherModel] only when the data is recent enough; older
/// data is shown to the user but never used for scoring.
class WeatherContext {
  const WeatherContext({
    required this.temperature,
    this.isRainy = false,
    this.isSnowy = false,
    this.windSpeedKmh,
  });

  /// Weather older than this is not used for outfit scoring.
  static const Duration maxAge = Duration(hours: 6);

  /// Precipitation (mm) from which a non-snow interval counts as rainy even
  /// if the weather code does not say so.
  static const double rainPrecipitationThresholdMm = 0.2;

  /// Feels-like temperature when known, otherwise air temperature (°C).
  final double temperature;
  final bool isRainy;
  final bool isSnowy;
  final double? windSpeedKmh;

  static WeatherContext? fromWeather(
    WeatherModel? weather, {
    required DateTime now,
  }) {
    if (weather == null) return null;
    final age = weather.age(now);
    // A timestamp slightly in the future (clock skew) is tolerated; a large
    // one means the record cannot be trusted.
    if (age > maxAge || age < const Duration(minutes: -10)) return null;
    final temperature = weather.effectiveTemperature;
    if (!temperature.isFinite) return null;
    final snowy = weather.condition.isSnowy;
    final rainy = !snowy &&
        (weather.condition.isWet ||
            (weather.precipitation ?? 0) >= rainPrecipitationThresholdMm);
    return WeatherContext(
      temperature: temperature,
      isRainy: rainy,
      isSnowy: snowy,
      windSpeedKmh: weather.windSpeed,
    );
  }
}

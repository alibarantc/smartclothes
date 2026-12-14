import 'package:smartclothes/features/weather/models/weather_condition.dart';

/// Thrown when a weather payload (API or cache) is missing required values
/// or contains values that cannot be trusted.
class WeatherDataException implements Exception {
  const WeatherDataException(this.message);

  final String message;

  @override
  String toString() => 'WeatherDataException: $message';
}

/// Current weather for one location, as returned by Open-Meteo.
///
/// Only [temperature] and [fetchedAt] are required. Every other value is
/// optional because a partial API answer must not crash the app, and a
/// missing value is never replaced by an invented default.
class WeatherModel {
  const WeatherModel({
    required this.temperature,
    required this.fetchedAt,
    this.apparentTemperature,
    this.humidity,
    this.windSpeed,
    this.precipitation,
    this.weatherCode,
    this.dailyMin,
    this.dailyMax,
    this.observedAt,
  });

  /// Air temperature at 2 m (°C).
  final double temperature;

  /// "Feels like" temperature (°C).
  final double? apparentTemperature;

  /// Relative humidity at 2 m (%).
  final int? humidity;

  /// Wind speed at 10 m (km/h).
  final double? windSpeed;

  /// Precipitation of the current interval (mm).
  final double? precipitation;

  /// WMO weather interpretation code.
  final int? weatherCode;

  /// Today's minimum / maximum temperature (°C).
  final double? dailyMin;
  final double? dailyMax;

  /// Time the API says the values are valid for (UTC), if provided.
  final DateTime? observedAt;

  /// When this app received the data (UTC). Used for cache age and the
  /// "son güncelleme" label.
  final DateTime fetchedAt;

  WeatherCondition get condition => WeatherCondition.fromWmoCode(weatherCode);

  String get description => describeWeatherCode(weatherCode);

  /// Feels-like temperature when known, otherwise the air temperature.
  double get effectiveTemperature => apparentTemperature ?? temperature;

  Duration age(DateTime now) => now.toUtc().difference(fetchedAt.toUtc());

  /// Parses an Open-Meteo `/v1/forecast` response that was requested with
  /// `current=temperature_2m,apparent_temperature,relative_humidity_2m,
  /// precipitation,weather_code,wind_speed_10m` and
  /// `daily=temperature_2m_min,temperature_2m_max`.
  factory WeatherModel.fromOpenMeteo(
    Object? json, {
    required DateTime fetchedAt,
  }) {
    if (json is! Map) {
      throw const WeatherDataException('Yanıt bir JSON nesnesi değil');
    }
    if (json['error'] == true) {
      throw WeatherDataException(
          'API hatası: ${json['reason'] ?? 'bilinmiyor'}');
    }
    final current = json['current'];
    if (current is! Map) {
      throw const WeatherDataException('current alanı eksik');
    }
    final temperature = _temperature(current['temperature_2m']);
    if (temperature == null) {
      throw const WeatherDataException('temperature_2m eksik veya geçersiz');
    }

    final daily = json['daily'];
    double? firstDaily(String key) {
      if (daily is! Map) return null;
      final values = daily[key];
      if (values is! List || values.isEmpty) return null;
      return _temperature(values.first);
    }

    var dailyMin = firstDaily('temperature_2m_min');
    var dailyMax = firstDaily('temperature_2m_max');
    if (dailyMin != null && dailyMax != null && dailyMin > dailyMax) {
      // A contradictory pair is not shown rather than guessed.
      dailyMin = null;
      dailyMax = null;
    }

    final offset = json['utc_offset_seconds'];
    return WeatherModel(
      temperature: temperature,
      apparentTemperature: _temperature(current['apparent_temperature']),
      humidity: _humidity(current['relative_humidity_2m']),
      windSpeed: _nonNegative(current['wind_speed_10m'], max: 500),
      precipitation: _nonNegative(current['precipitation'], max: 1000),
      weatherCode: _weatherCode(current['weather_code']),
      dailyMin: dailyMin,
      dailyMax: dailyMax,
      observedAt: _localTimeToUtc(current['time'], offset is int ? offset : 0),
      fetchedAt: fetchedAt.toUtc(),
    );
  }

  /// Compact JSON used for the local cache. Contains no coordinates.
  Map<String, dynamic> toCacheJson() => {
        'temperature': temperature,
        'apparentTemperature': apparentTemperature,
        'humidity': humidity,
        'windSpeed': windSpeed,
        'precipitation': precipitation,
        'weatherCode': weatherCode,
        'dailyMin': dailyMin,
        'dailyMax': dailyMax,
        'observedAt': observedAt?.millisecondsSinceEpoch,
        'fetchedAt': fetchedAt.millisecondsSinceEpoch,
      };

  factory WeatherModel.fromCacheJson(Object? json) {
    if (json is! Map) {
      throw const WeatherDataException('Önbellek kaydı geçersiz');
    }
    final temperature = _temperature(json['temperature']);
    final fetchedAt = json['fetchedAt'];
    if (temperature == null || fetchedAt is! int || fetchedAt <= 0) {
      throw const WeatherDataException('Önbellek kaydı eksik');
    }
    final observedAt = json['observedAt'];
    return WeatherModel(
      temperature: temperature,
      apparentTemperature: _temperature(json['apparentTemperature']),
      humidity: _humidity(json['humidity']),
      windSpeed: _nonNegative(json['windSpeed'], max: 500),
      precipitation: _nonNegative(json['precipitation'], max: 1000),
      weatherCode: _weatherCode(json['weatherCode']),
      dailyMin: _temperature(json['dailyMin']),
      dailyMax: _temperature(json['dailyMax']),
      observedAt: observedAt is int
          ? DateTime.fromMillisecondsSinceEpoch(observedAt, isUtc: true)
          : null,
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(fetchedAt, isUtc: true),
    );
  }

  static double? _finite(Object? value) {
    if (value is! num) return null;
    final result = value.toDouble();
    return result.isFinite ? result : null;
  }

  /// Plausible near-surface temperatures only; anything else is corrupt.
  static double? _temperature(Object? value) {
    final result = _finite(value);
    if (result == null || result < -90 || result > 60) return null;
    return result;
  }

  static int? _humidity(Object? value) {
    final result = _finite(value);
    if (result == null || result < 0 || result > 100) return null;
    return result.round();
  }

  static double? _nonNegative(Object? value, {required double max}) {
    final result = _finite(value);
    if (result == null || result < 0 || result > max) return null;
    return result;
  }

  static int? _weatherCode(Object? value) {
    final result = _finite(value);
    if (result == null || result < 0 || result > 99 || result % 1 != 0) {
      return null;
    }
    return result.toInt();
  }

  /// Open-Meteo returns local ISO times without an offset (for example
  /// `2026-12-13T14:45`) plus `utc_offset_seconds`.
  static DateTime? _localTimeToUtc(Object? value, int offsetSeconds) {
    if (value is! String || value.isEmpty) return null;
    final parsed = DateTime.tryParse('${value}Z');
    if (parsed == null) return null;
    return parsed.subtract(Duration(seconds: offsetSeconds));
  }
}

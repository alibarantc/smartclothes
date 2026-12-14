import 'dart:async';

import 'package:smartclothes/features/weather/models/weather_location.dart';
import 'package:smartclothes/features/weather/models/weather_model.dart';
import 'package:smartclothes/features/weather/services/geocoding_service.dart';
import 'package:smartclothes/features/weather/services/location_service.dart';
import 'package:smartclothes/features/weather/services/weather_service.dart';

/// Shared fakes for weather tests: no GPS, network or Firebase involved.

Map<String, dynamic> openMeteoJson({
  Object? temperature = 12.4,
  Object? apparent = 10.1,
  Object? humidity = 71,
  Object? wind = 14.2,
  Object? precipitation = 0.0,
  Object? code = 2,
  Object? min = 6.5,
  Object? max = 14.8,
}) =>
    {
      'latitude': 41.0,
      'longitude': 29.0,
      'utc_offset_seconds': 10800,
      'timezone': 'Europe/Istanbul',
      'current': {
        'time': '2026-12-13T14:45',
        'interval': 900,
        'temperature_2m': temperature,
        'apparent_temperature': apparent,
        'relative_humidity_2m': humidity,
        'precipitation': precipitation,
        'weather_code': code,
        'wind_speed_10m': wind,
      },
      'daily': {
        'time': ['2026-12-13'],
        'temperature_2m_min': [min],
        'temperature_2m_max': [max],
      },
    };

WeatherModel sampleWeather({
  double temperature = 12,
  double? apparent,
  int? code = 2,
  double? wind = 10,
  double? precipitation = 0,
  DateTime? fetchedAt,
}) =>
    WeatherModel(
      temperature: temperature,
      apparentTemperature: apparent,
      humidity: 60,
      windSpeed: wind,
      precipitation: precipitation,
      weatherCode: code,
      dailyMin: temperature - 3,
      dailyMax: temperature + 3,
      fetchedAt: fetchedAt ?? DateTime.utc(2026, 12, 13, 12),
    );

const istanbul = WeatherLocation(
  latitude: 41.01384,
  longitude: 28.94966,
  name: 'İstanbul',
  admin1: 'İstanbul',
  country: 'Türkiye',
  countryCode: 'TR',
);

const izmir = WeatherLocation(
  latitude: 38.41273,
  longitude: 27.13838,
  name: 'İzmir',
  admin1: 'İzmir',
  country: 'Türkiye',
  countryCode: 'TR',
);

class FakeWeatherService implements WeatherService {
  FakeWeatherService({this.weather, this.error});

  WeatherModel? weather;
  WeatherException? error;

  /// When set, requests wait for this completer instead of answering.
  Completer<WeatherModel>? pending;

  /// Per-place completers keyed by the (rounded) request latitude, to let
  /// tests finish concurrent requests in any order.
  final Map<double, Completer<WeatherModel>> pendingByLatitude =
      <double, Completer<WeatherModel>>{};
  final List<(double, double)> requests = <(double, double)>[];

  int get calls => requests.length;

  @override
  Future<WeatherModel> fetchCurrent({
    required double latitude,
    required double longitude,
  }) async {
    requests.add((latitude, longitude));
    final perPlace = pendingByLatitude[latitude];
    if (perPlace != null) return perPlace.future;
    final waiting = pending;
    if (waiting != null) return waiting.future;
    final failure = error;
    if (failure != null) throw failure;
    return weather ?? sampleWeather();
  }
}

class FakeLocationService implements LocationService {
  FakeLocationService([LocationResult? result])
      : result = result ??
            const LocationSuccess(latitude: 41.0123, longitude: 28.9765);

  LocationResult result;
  int calls = 0;
  int appSettingsOpened = 0;
  int locationSettingsOpened = 0;

  /// When set, requests wait for this completer instead of answering.
  Completer<LocationResult>? pending;

  @override
  Future<LocationResult> getCurrentLocation() async {
    calls++;
    final waiting = pending;
    if (waiting != null) return waiting.future;
    return result;
  }

  @override
  Future<bool> openAppSettings() async {
    appSettingsOpened++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettingsOpened++;
    return true;
  }
}

class FakeGeocodingService implements GeocodingService {
  FakeGeocodingService({Map<String, List<WeatherLocation>>? results})
      : results = results ?? <String, List<WeatherLocation>>{};

  final Map<String, List<WeatherLocation>> results;
  final Map<String, Completer<List<WeatherLocation>>> pending =
      <String, Completer<List<WeatherLocation>>>{};
  final List<String> queries = <String>[];
  WeatherException? error;

  @override
  Future<List<WeatherLocation>> searchCities(String query) async {
    queries.add(query);
    final waiting = pending[query];
    if (waiting != null) return waiting.future;
    final failure = error;
    if (failure != null) throw failure;
    return results[query] ?? const <WeatherLocation>[];
  }
}

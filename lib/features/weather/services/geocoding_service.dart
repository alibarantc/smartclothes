import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:smartclothes/features/weather/services/weather_gateway.dart';
import 'package:smartclothes/features/weather/models/weather_location.dart';
import 'package:smartclothes/features/weather/services/weather_service.dart';

/// Looks up cities by name for manual weather location selection.
abstract class GeocodingService {
  Future<List<WeatherLocation>> searchCities(String query);
}

/// Open-Meteo geocoding API client (no API key, Turkish names when available).
class OpenMeteoGeocodingService implements GeocodingService {
  OpenMeteoGeocodingService({
    http.Client? client,
    this.timeout = const Duration(seconds: 8),
    this.resultCount = 10,
  }) : _client = client ?? http.Client();

  static const String host = 'geocoding-api.open-meteo.com';
  static const String path = '/v1/search';

  /// Open-Meteo returns nothing for shorter queries.
  static const int minimumQueryLength = 2;

  final http.Client _client;
  final Duration timeout;
  final int resultCount;

  static Uri buildUri(String query, {int count = 10}) {
    return Uri.https(host, path, {
      'name': query,
      'count': '$count',
      'language': 'tr',
      'format': 'json',
    });
  }

  @override
  Future<List<WeatherLocation>> searchCities(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < minimumQueryLength) return const <WeatherLocation>[];

    final http.Response response;
    try {
      response = await requestWeather(
        _client,
        buildUri(trimmed, count: resultCount),
        {'name': trimmed},
      ).timeout(timeout);
    } on TimeoutException {
      throw const WeatherException(WeatherErrorType.timeout);
    } catch (_) {
      throw const WeatherException(WeatherErrorType.network);
    }
    if (response.statusCode != 200) {
      throw WeatherException(
        WeatherErrorType.http,
        statusCode: response.statusCode,
      );
    }
    try {
      return parseResults(jsonDecode(utf8.decode(response.bodyBytes)));
    } on FormatException {
      throw const WeatherException(WeatherErrorType.invalidData);
    }
  }

  /// Malformed entries are skipped; a missing `results` key means no match.
  static List<WeatherLocation> parseResults(Object? json) {
    if (json is! Map) {
      throw const FormatException('Geocoding response is not an object');
    }
    final results = json['results'];
    if (results is! List) return const <WeatherLocation>[];
    final locations = <WeatherLocation>[];
    final seen = <String>{};
    for (final entry in results) {
      if (entry is! Map) continue;
      final location = WeatherLocation.tryFromJson({
        'latitude': entry['latitude'],
        'longitude': entry['longitude'],
        'name': entry['name'],
        'admin1': entry['admin1'],
        'country': entry['country'],
        'countryCode': entry['country_code'],
      });
      if (location == null) continue;
      // The API can return the same place twice (e.g. city and district).
      final key = '${location.fullLabel}|${location.cacheKey}';
      if (seen.add(key)) locations.add(location);
    }
    return List<WeatherLocation>.unmodifiable(locations);
  }
}

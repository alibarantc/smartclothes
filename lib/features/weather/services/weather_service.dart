import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:smartclothes/features/weather/services/weather_gateway.dart';
import 'package:smartclothes/features/weather/models/weather_model.dart';

enum WeatherErrorType {
  /// The request took longer than the configured timeout.
  timeout,

  /// No connection, DNS failure, TLS error and similar.
  network,

  /// The server answered with a non-200 status code.
  http,

  /// The body was not valid JSON or lacked required values.
  invalidData,
}

class WeatherException implements Exception {
  const WeatherException(this.type, {this.statusCode});

  final WeatherErrorType type;
  final int? statusCode;

  /// Network problems allow falling back to the last cached data.
  bool get isConnectivityProblem =>
      type == WeatherErrorType.timeout || type == WeatherErrorType.network;

  /// Turkish message for the UI. Never contains coordinates.
  String get userMessage => switch (type) {
        WeatherErrorType.timeout =>
          'Hava durumu servisi zamanında yanıt vermedi.',
        WeatherErrorType.network =>
          'İnternet bağlantısı yok veya hava durumu servisine ulaşılamıyor.',
        WeatherErrorType.http => statusCode == 429
            ? 'Hava durumu servisi şu an çok yoğun. Biraz sonra tekrar dene.'
            : 'Hava durumu servisi hata verdi (${statusCode ?? '?'}).',
        WeatherErrorType.invalidData =>
          'Hava durumu verisi okunamadı. Daha sonra tekrar dene.',
      };

  @override
  String toString() => 'WeatherException($type, status: $statusCode)';
}

/// Fetches current conditions for a coordinate pair.
abstract class WeatherService {
  Future<WeatherModel> fetchCurrent({
    required double latitude,
    required double longitude,
  });
}

/// Open-Meteo forecast API client. Free for non-commercial use, no API key.
/// Data licence: CC BY 4.0, attribution "Weather data by Open-Meteo.com".
class OpenMeteoWeatherService implements WeatherService {
  OpenMeteoWeatherService({
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
    DateTime Function()? clock,
  })  : _client = client ?? http.Client(),
        _clock = clock ?? DateTime.now;

  static const String host = 'api.open-meteo.com';
  static const String path = '/v1/forecast';

  static const List<String> currentFields = [
    'temperature_2m',
    'apparent_temperature',
    'relative_humidity_2m',
    'precipitation',
    'weather_code',
    'wind_speed_10m',
  ];

  static const List<String> dailyFields = [
    'temperature_2m_min',
    'temperature_2m_max',
  ];

  final http.Client _client;
  final Duration timeout;
  final DateTime Function() _clock;

  static Uri buildUri({required double latitude, required double longitude}) {
    return Uri.https(host, path, {
      'latitude': latitude.toStringAsFixed(2),
      'longitude': longitude.toStringAsFixed(2),
      'current': currentFields.join(','),
      'daily': dailyFields.join(','),
      'timezone': 'auto',
      'forecast_days': '1',
      'wind_speed_unit': 'kmh',
      'temperature_unit': 'celsius',
      'precipitation_unit': 'mm',
    });
  }

  @override
  Future<WeatherModel> fetchCurrent({
    required double latitude,
    required double longitude,
  }) async {
    final uri = buildUri(latitude: latitude, longitude: longitude);
    final http.Response response;
    try {
      response = await requestWeather(_client, uri, {
        'latitude': double.parse(latitude.toStringAsFixed(2)),
        'longitude': double.parse(longitude.toStringAsFixed(2)),
      }).timeout(timeout);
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
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return WeatherModel.fromOpenMeteo(decoded, fetchedAt: _clock().toUtc());
    } on FormatException {
      throw const WeatherException(WeatherErrorType.invalidData);
    } on WeatherDataException {
      throw const WeatherException(WeatherErrorType.invalidData);
    }
  }
}

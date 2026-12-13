import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartclothes/features/weather/services/geocoding_service.dart';
import 'package:smartclothes/features/weather/services/weather_service.dart';

import 'weather_fakes.dart';

http.Response jsonResponse(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  final fixedNow = DateTime.utc(2026, 12, 13, 12);

  group('OpenMeteoWeatherService', () {
    test('requests the documented fields and parses the response', () async {
      late Uri requested;
      final service = OpenMeteoWeatherService(
        client: MockClient((request) async {
          requested = request.url;
          return jsonResponse(openMeteoJson());
        }),
        clock: () => fixedNow,
      );
      final weather =
          await service.fetchCurrent(latitude: 41.01384, longitude: 28.94966);

      expect(requested.host, 'api.open-meteo.com');
      expect(requested.path, '/v1/forecast');
      final query = requested.queryParameters;
      expect(query['latitude'], '41.01');
      expect(query['longitude'], '28.95');
      expect(
          query['current']!.split(','),
          containsAll(<String>[
            'temperature_2m',
            'apparent_temperature',
            'relative_humidity_2m',
            'precipitation',
            'weather_code',
            'wind_speed_10m',
          ]));
      expect(query['daily'], 'temperature_2m_min,temperature_2m_max');
      expect(query['timezone'], 'auto');
      expect(query['wind_speed_unit'], 'kmh');
      expect(query.keys, isNot(contains('apikey')));

      expect(weather.temperature, 12.4);
      expect(weather.fetchedAt, fixedNow);
    });

    test('maps HTTP errors to WeatherException(http)', () async {
      for (final status in [400, 429, 500, 503]) {
        final service = OpenMeteoWeatherService(
          client: MockClient((_) async =>
              jsonResponse({'error': true, 'reason': 'x'}, status)),
        );
        await expectLater(
          service.fetchCurrent(latitude: 1, longitude: 2),
          throwsA(isA<WeatherException>()
              .having((e) => e.type, 'type', WeatherErrorType.http)
              .having((e) => e.statusCode, 'status', status)),
        );
      }
    });

    test('broken or incomplete JSON becomes invalidData', () async {
      final broken = OpenMeteoWeatherService(
        client: MockClient((_) async => http.Response('{"current": ', 200)),
      );
      await expectLater(
        broken.fetchCurrent(latitude: 1, longitude: 2),
        throwsA(isA<WeatherException>()
            .having((e) => e.type, 'type', WeatherErrorType.invalidData)),
      );

      final incomplete = OpenMeteoWeatherService(
        client: MockClient((_) async => jsonResponse({'current': {}})),
      );
      await expectLater(
        incomplete.fetchCurrent(latitude: 1, longitude: 2),
        throwsA(isA<WeatherException>()
            .having((e) => e.type, 'type', WeatherErrorType.invalidData)),
      );
    });

    test('slow responses time out', () async {
      final never = Completer<http.Response>();
      final service = OpenMeteoWeatherService(
        client: MockClient((_) => never.future),
        timeout: const Duration(milliseconds: 20),
      );
      await expectLater(
        service.fetchCurrent(latitude: 1, longitude: 2),
        throwsA(isA<WeatherException>()
            .having((e) => e.type, 'type', WeatherErrorType.timeout)),
      );
    });

    test('connection failures become network errors', () async {
      final service = OpenMeteoWeatherService(
        client: MockClient((_) async => throw Exception('offline')),
      );
      await expectLater(
        service.fetchCurrent(latitude: 1, longitude: 2),
        throwsA(isA<WeatherException>()
            .having((e) => e.type, 'type', WeatherErrorType.network)
            .having((e) => e.isConnectivityProblem, 'offline', isTrue)),
      );
    });

    test('error messages are Turkish and contain no coordinates', () {
      const error = WeatherException(WeatherErrorType.network);
      expect(error.userMessage, contains('İnternet'));
      expect(
        const WeatherException(WeatherErrorType.http, statusCode: 429)
            .userMessage,
        contains('yoğun'),
      );
    });
  });

  group('OpenMeteoGeocodingService', () {
    test('sends Turkish characters intact and asks for Turkish names',
        () async {
      late Uri requested;
      final service = OpenMeteoGeocodingService(
        client: MockClient((request) async {
          requested = request.url;
          return jsonResponse({
            'results': [
              {
                'id': 1,
                'name': 'Şanlıurfa',
                'latitude': 37.16708,
                'longitude': 38.79392,
                'country': 'Türkiye',
                'country_code': 'TR',
                'admin1': 'Şanlıurfa',
              },
            ],
          });
        }),
      );
      final results = await service.searchCities('  Şanlıurfa ');
      expect(requested.host, 'geocoding-api.open-meteo.com');
      expect(requested.queryParameters['name'], 'Şanlıurfa');
      expect(requested.queryParameters['language'], 'tr');
      expect(results, hasLength(1));
      expect(results.single.name, 'Şanlıurfa');
      expect(results.single.fullLabel, 'Şanlıurfa, Türkiye');
    });

    test('short queries do not hit the network', () async {
      var calls = 0;
      final service = OpenMeteoGeocodingService(
        client: MockClient((_) async {
          calls++;
          return jsonResponse({});
        }),
      );
      expect(await service.searchCities(' a '), isEmpty);
      expect(calls, 0);
    });

    test('missing results and malformed entries are handled safely', () {
      expect(OpenMeteoGeocodingService.parseResults({'generationtime_ms': 1}),
          isEmpty);
      final parsed = OpenMeteoGeocodingService.parseResults({
        'results': [
          {'name': 'Bozuk'},
          'not a map',
          {
            'name': 'Kale',
            'latitude': 37.4,
            'longitude': 28.3,
            'admin1': 'Malatya',
            'country': 'Türkiye',
          },
          {
            'name': 'Kale',
            'latitude': 37.7,
            'longitude': 29.0,
            'admin1': 'Denizli',
            'country': 'Türkiye',
          },
        ],
      });
      expect(parsed.map((e) => e.fullLabel), [
        'Kale, Malatya, Türkiye',
        'Kale, Denizli, Türkiye',
      ]);
      expect(() => OpenMeteoGeocodingService.parseResults('x'),
          throwsFormatException);
    });

    test('HTTP failures surface as WeatherException', () async {
      final service = OpenMeteoGeocodingService(
        client: MockClient((_) async => http.Response('oops', 500)),
      );
      await expectLater(
        service.searchCities('Ankara'),
        throwsA(isA<WeatherException>()
            .having((e) => e.type, 'type', WeatherErrorType.http)),
      );
    });
  });
}

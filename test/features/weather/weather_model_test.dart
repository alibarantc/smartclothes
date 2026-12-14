import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/weather/models/weather_condition.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';
import 'package:smartclothes/features/weather/models/weather_location.dart';
import 'package:smartclothes/features/weather/models/weather_model.dart';

import 'weather_fakes.dart';

void main() {
  final fetchedAt = DateTime.utc(2026, 12, 13, 11, 50);

  group('WeatherModel.fromOpenMeteo', () {
    test('parses every requested value', () {
      final weather =
          WeatherModel.fromOpenMeteo(openMeteoJson(), fetchedAt: fetchedAt);
      expect(weather.temperature, 12.4);
      expect(weather.apparentTemperature, 10.1);
      expect(weather.humidity, 71);
      expect(weather.windSpeed, 14.2);
      expect(weather.precipitation, 0.0);
      expect(weather.weatherCode, 2);
      expect(weather.condition, WeatherCondition.partlyCloudy);
      expect(weather.dailyMin, 6.5);
      expect(weather.dailyMax, 14.8);
      expect(weather.fetchedAt, fetchedAt);
      // 14:45 at UTC+3 is 11:45 UTC.
      expect(weather.observedAt, DateTime.utc(2026, 12, 13, 11, 45));
      expect(weather.effectiveTemperature, 10.1);
    });

    test('missing optional values stay null instead of invented defaults', () {
      final json = openMeteoJson(
        apparent: null,
        humidity: null,
        wind: 'fast',
        precipitation: -1,
        code: null,
      )..remove('daily');
      final weather = WeatherModel.fromOpenMeteo(json, fetchedAt: fetchedAt);
      expect(weather.temperature, 12.4);
      expect(weather.apparentTemperature, isNull);
      expect(weather.humidity, isNull);
      expect(weather.windSpeed, isNull);
      expect(weather.precipitation, isNull);
      expect(weather.weatherCode, isNull);
      expect(weather.condition, WeatherCondition.unknown);
      expect(weather.dailyMin, isNull);
      expect(weather.dailyMax, isNull);
      expect(weather.effectiveTemperature, 12.4);
    });

    test('rejects responses without a usable current temperature', () {
      expect(
        () => WeatherModel.fromOpenMeteo(<String, dynamic>{},
            fetchedAt: fetchedAt),
        throwsA(isA<WeatherDataException>()),
      );
      expect(
        () => WeatherModel.fromOpenMeteo(openMeteoJson(temperature: null),
            fetchedAt: fetchedAt),
        throwsA(isA<WeatherDataException>()),
      );
      expect(
        () => WeatherModel.fromOpenMeteo(openMeteoJson(temperature: '12'),
            fetchedAt: fetchedAt),
        throwsA(isA<WeatherDataException>()),
      );
      expect(
        () => WeatherModel.fromOpenMeteo(openMeteoJson(temperature: 999),
            fetchedAt: fetchedAt),
        throwsA(isA<WeatherDataException>()),
      );
      expect(
        () => WeatherModel.fromOpenMeteo([1, 2, 3], fetchedAt: fetchedAt),
        throwsA(isA<WeatherDataException>()),
      );
      expect(
        () => WeatherModel.fromOpenMeteo(
            {'error': true, 'reason': 'Latitude must be in range'},
            fetchedAt: fetchedAt),
        throwsA(isA<WeatherDataException>()),
      );
    });

    test('drops contradictory or malformed daily values', () {
      final swapped = WeatherModel.fromOpenMeteo(
        openMeteoJson(min: 20, max: 10),
        fetchedAt: fetchedAt,
      );
      expect(swapped.dailyMin, isNull);
      expect(swapped.dailyMax, isNull);

      final json = openMeteoJson();
      (json['daily'] as Map)['temperature_2m_min'] = <Object>[];
      final empty = WeatherModel.fromOpenMeteo(json, fetchedAt: fetchedAt);
      expect(empty.dailyMin, isNull);
      expect(empty.dailyMax, 14.8);
    });

    test('rejects non-integer or out of range weather codes', () {
      expect(
        WeatherModel.fromOpenMeteo(openMeteoJson(code: 2.5),
                fetchedAt: fetchedAt)
            .weatherCode,
        isNull,
      );
      expect(
        WeatherModel.fromOpenMeteo(openMeteoJson(code: 150),
                fetchedAt: fetchedAt)
            .weatherCode,
        isNull,
      );
    });

    test('cache JSON round-trips without coordinates', () {
      final weather =
          WeatherModel.fromOpenMeteo(openMeteoJson(), fetchedAt: fetchedAt);
      final json = weather.toCacheJson();
      expect(json.keys, isNot(contains('latitude')));
      expect(json.keys, isNot(contains('longitude')));
      final restored = WeatherModel.fromCacheJson(json);
      expect(restored.temperature, weather.temperature);
      expect(restored.apparentTemperature, weather.apparentTemperature);
      expect(restored.humidity, weather.humidity);
      expect(restored.windSpeed, weather.windSpeed);
      expect(restored.weatherCode, weather.weatherCode);
      expect(restored.dailyMin, weather.dailyMin);
      expect(restored.dailyMax, weather.dailyMax);
      expect(restored.fetchedAt, weather.fetchedAt);
      expect(restored.observedAt, weather.observedAt);
      expect(() => WeatherModel.fromCacheJson({'temperature': 3}),
          throwsA(isA<WeatherDataException>()));
    });
  });

  group('WMO codes in Turkish', () {
    test('groups map to the supported Turkish conditions', () {
      final expected = <int, String>{
        0: 'Güneşli',
        1: 'Güneşli',
        2: 'Parçalı bulutlu',
        3: 'Bulutlu',
        45: 'Sisli',
        48: 'Sisli',
        51: 'Yağmurlu',
        61: 'Yağmurlu',
        67: 'Yağmurlu',
        82: 'Yağmurlu',
        71: 'Karlı',
        77: 'Karlı',
        86: 'Karlı',
        95: 'Fırtınalı',
        99: 'Fırtınalı',
      };
      expected.forEach((code, label) {
        expect(WeatherCondition.fromWmoCode(code).label, label,
            reason: 'code $code');
      });
    });

    test('unknown codes are not guessed', () {
      expect(WeatherCondition.fromWmoCode(null), WeatherCondition.unknown);
      expect(WeatherCondition.fromWmoCode(4), WeatherCondition.unknown);
      expect(WeatherCondition.fromWmoCode(98), WeatherCondition.unknown);
      expect(WeatherCondition.unknown.label, 'Bilinmiyor');
    });

    test('detailed descriptions are Turkish', () {
      expect(describeWeatherCode(0), 'Açık ve güneşli');
      expect(describeWeatherCode(63), 'Orta şiddetli yağmur');
      expect(describeWeatherCode(75), 'Yoğun kar yağışı');
      expect(describeWeatherCode(95), 'Gök gürültülü fırtına');
      expect(describeWeatherCode(null), 'Bilinmiyor');
    });

    test('thunderstorm counts as wet, snow as snowy', () {
      expect(WeatherCondition.thunderstorm.isWet, isTrue);
      expect(WeatherCondition.rain.isWet, isTrue);
      expect(WeatherCondition.snow.isWet, isFalse);
      expect(WeatherCondition.snow.isSnowy, isTrue);
    });
  });

  group('WeatherContext', () {
    final now = DateTime.utc(2026, 12, 13, 12);

    test('uses feels-like temperature, falls back to air temperature', () {
      final feels = WeatherContext.fromWeather(
        sampleWeather(temperature: 5, apparent: 1, fetchedAt: now),
        now: now,
      );
      expect(feels!.temperature, 1);
      final air = WeatherContext.fromWeather(
        sampleWeather(temperature: 5, fetchedAt: now),
        now: now,
      );
      expect(air!.temperature, 5);
    });

    test('data older than 6 hours is never used for scoring', () {
      final fresh = sampleWeather(
        fetchedAt: now.subtract(const Duration(hours: 5, minutes: 59)),
      );
      final old = sampleWeather(
        fetchedAt: now.subtract(const Duration(hours: 6, minutes: 1)),
      );
      expect(WeatherContext.fromWeather(fresh, now: now), isNotNull);
      expect(WeatherContext.fromWeather(old, now: now), isNull);
      expect(WeatherContext.fromWeather(null, now: now), isNull);
    });

    test('rain, snow and precipitation flags', () {
      final rain = WeatherContext.fromWeather(
          sampleWeather(code: 61, fetchedAt: now),
          now: now)!;
      expect(rain.isRainy, isTrue);
      expect(rain.isSnowy, isFalse);

      final drizzleByAmount = WeatherContext.fromWeather(
          sampleWeather(code: 3, precipitation: 0.6, fetchedAt: now),
          now: now)!;
      expect(drizzleByAmount.isRainy, isTrue);

      final snow = WeatherContext.fromWeather(
          sampleWeather(code: 73, precipitation: 2, fetchedAt: now),
          now: now)!;
      expect(snow.isSnowy, isTrue);
      expect(snow.isRainy, isFalse);
    });
  });

  group('WeatherLocation', () {
    test('device positions are never serialised and use a coarse key', () {
      const device =
          WeatherLocation.device(latitude: 41.01384, longitude: 28.94966);
      expect(device.cacheKey, 'device:41.0,28.9');
      expect(device.cacheKey, isNot(contains('41.01')));
      expect(device.toJson, throwsStateError);
      expect(device.requestLatitude, 41.01);
      expect(device.requestLongitude, 28.95);
    });

    test('same-named cities are told apart by region and country', () {
      const a = WeatherLocation(
          latitude: 39.9,
          longitude: 32.8,
          name: 'Kale',
          admin1: 'Denizli',
          country: 'Türkiye');
      const b = WeatherLocation(
          latitude: 37.4,
          longitude: 28.3,
          name: 'Kale',
          admin1: 'Malatya',
          country: 'Türkiye');
      expect(a.fullLabel, 'Kale, Denizli, Türkiye');
      expect(b.fullLabel, 'Kale, Malatya, Türkiye');
      expect(a.cacheKey, isNot(b.cacheKey));
    });

    test('city JSON round-trips and malformed records are rejected', () {
      final restored = WeatherLocation.tryFromJson(istanbul.toJson());
      expect(restored, istanbul);
      expect(WeatherLocation.tryFromJson({'latitude': 'x'}), isNull);
      expect(
          WeatherLocation.tryFromJson(
              {'latitude': 120, 'longitude': 10, 'name': 'X'}),
          isNull);
      expect(WeatherLocation.tryFromJson(null), isNull);
    });
  });
}

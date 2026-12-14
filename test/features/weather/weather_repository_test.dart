import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/weather/models/weather_location.dart';
import 'package:smartclothes/features/weather/models/weather_model.dart';
import 'package:smartclothes/features/weather/repositories/weather_repository.dart';
import 'package:smartclothes/features/weather/services/weather_service.dart';

import 'weather_fakes.dart';

void main() {
  late DateTime now;
  late FakeWeatherService service;
  late WeatherRepository repository;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.utc(2026, 12, 13, 12);
    service = FakeWeatherService();
    service.weather = sampleWeather(temperature: 8, fetchedAt: now);
    repository = WeatherRepository(service: service, clock: () => now);
  });

  test('fresh cache (< 30 min) for the same place avoids a request', () async {
    final first =
        await repository.getWeather(identity: 'u1', location: istanbul);
    expect(first.fromCache, isFalse);
    expect(service.calls, 1);

    now = now.add(const Duration(minutes: 29));
    final second =
        await repository.getWeather(identity: 'u1', location: istanbul);
    expect(second.fromCache, isTrue);
    expect(second.weather.temperature, 8);
    expect(service.calls, 1);
  });

  test('cache expires after 30 minutes', () async {
    await repository.getWeather(identity: 'u1', location: istanbul);
    now = now.add(const Duration(minutes: 30));
    service.weather = sampleWeather(temperature: 9, fetchedAt: now);
    final result =
        await repository.getWeather(identity: 'u1', location: istanbul);
    expect(result.fromCache, isFalse);
    expect(result.weather.temperature, 9);
    expect(service.calls, 2);
  });

  test('a different city never reuses the old cache', () async {
    await repository.getWeather(identity: 'u1', location: istanbul);
    service.weather = sampleWeather(temperature: 18, fetchedAt: now);
    final result = await repository.getWeather(identity: 'u1', location: izmir);
    expect(result.fromCache, isFalse);
    expect(result.weather.temperature, 18);
    expect(service.calls, 2);
  });

  test('moving the device ~11 km invalidates the cache', () async {
    const here = WeatherLocation.device(latitude: 41.01, longitude: 28.97);
    const nearby = WeatherLocation.device(latitude: 41.04, longitude: 28.99);
    const elsewhere = WeatherLocation.device(latitude: 41.31, longitude: 28.97);
    await repository.getWeather(identity: 'u1', location: here);
    await repository.getWeather(identity: 'u1', location: nearby);
    expect(service.calls, 1, reason: 'same ~11 km cell');
    await repository.getWeather(identity: 'u1', location: elsewhere);
    expect(service.calls, 2);
  });

  test('manual refresh bypasses the cache', () async {
    await repository.getWeather(identity: 'u1', location: istanbul);
    await repository.getWeather(
        identity: 'u1', location: istanbul, forceRefresh: true);
    expect(service.calls, 2);
  });

  test('offline: last data for the same place is shown with its time',
      () async {
    await repository.getWeather(identity: 'u1', location: istanbul);
    now = now.add(const Duration(hours: 2));
    service.error = const WeatherException(WeatherErrorType.network);
    final result =
        await repository.getWeather(identity: 'u1', location: istanbul);
    expect(result.isOffline, isTrue);
    expect(result.fromCache, isTrue);
    expect(result.weather.fetchedAt, DateTime.utc(2026, 12, 13, 12));
  });

  test('offline without cache for that place rethrows', () async {
    await repository.getWeather(identity: 'u1', location: istanbul);
    service.error = const WeatherException(WeatherErrorType.timeout);
    await expectLater(
      repository.getWeather(identity: 'u1', location: izmir),
      throwsA(isA<WeatherException>()),
    );
  });

  test('client errors (4xx) do not fall back to old data', () async {
    await repository.getWeather(identity: 'u1', location: istanbul);
    service.error =
        const WeatherException(WeatherErrorType.http, statusCode: 400);
    await expectLater(
      repository.getWeather(
          identity: 'u1', location: istanbul, forceRefresh: true),
      throwsA(isA<WeatherException>()),
    );
  });

  test('concurrent identical requests share one network call', () async {
    service.pending = Completer<WeatherModel>();
    final a = repository.getWeather(identity: 'u1', location: istanbul);
    final b = repository.getWeather(identity: 'u1', location: istanbul);
    // Let both reach the service before answering.
    await Future<void>.delayed(Duration.zero);
    service.pending!.complete(sampleWeather(temperature: 4, fetchedAt: now));
    final results = await Future.wait([a, b]);
    expect(service.calls, 1);
    expect(results.map((r) => r.weather.temperature), [4, 4]);

    // After completion a new forced request goes out again.
    service.pending = null;
    await repository.getWeather(
        identity: 'u1', location: istanbul, forceRefresh: true);
    expect(service.calls, 2);
  });

  test('a slow old request cannot overwrite the newer city in the cache',
      () async {
    final slowIstanbul = Completer<WeatherModel>();
    final fastIzmir = Completer<WeatherModel>();
    service.pendingByLatitude[istanbul.requestLatitude] = slowIstanbul;
    service.pendingByLatitude[izmir.requestLatitude] = fastIzmir;

    final first = repository.getWeather(identity: 'u1', location: istanbul);
    final second = repository.getWeather(identity: 'u1', location: izmir);
    await Future<void>.delayed(Duration.zero);

    fastIzmir.complete(sampleWeather(temperature: 21, fetchedAt: now));
    await second;
    slowIstanbul.complete(sampleWeather(temperature: 9, fetchedAt: now));
    final stale = await first;
    // The caller still gets its own answer...
    expect(stale.weather.temperature, 9);

    // ...but the cache keeps the newest choice (İzmir), so İzmir is served
    // from cache and stays available offline.
    service.pendingByLatitude.clear();
    service.error = const WeatherException(WeatherErrorType.network);
    final cached = await repository.getWeather(identity: 'u1', location: izmir);
    expect(cached.fromCache, isTrue);
    expect(cached.weather.temperature, 21);
    final entry = await const WeatherCache().read('u1');
    expect(entry!.locationKey, izmir.cacheKey);
  });

  test('accounts never share cached weather', () async {
    await repository.getWeather(identity: 'u1', location: istanbul);
    final other =
        await repository.getWeather(identity: 'u2', location: istanbul);
    expect(other.fromCache, isFalse);
    expect(service.calls, 2);
  });

  test('stored cache contains no precise device coordinates', () async {
    const device =
        WeatherLocation.device(latitude: 41.012345, longitude: 28.976543);
    await repository.getWeather(identity: 'u1', location: device);
    final storage = await SharedPreferences.getInstance();
    final stored = storage.getString(const WeatherCache().storageKey('u1'))!;
    expect(stored, isNot(contains('41.01')));
    expect(stored, isNot(contains('28.97')));
    expect(stored, contains('device:41.0,29.0'));
    // The request itself is rounded to ~1 km.
    expect(service.requests.single, (41.01, 28.98));
  });

  test('corrupt cache is ignored instead of crashing', () async {
    SharedPreferences.setMockInitialValues({
      const WeatherCache().storageKey('u1'): '{not json',
    });
    final result =
        await repository.getWeather(identity: 'u1', location: istanbul);
    expect(result.fromCache, isFalse);
  });
}

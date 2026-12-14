import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/weather/repositories/weather_repository.dart';
import 'package:smartclothes/features/weather/services/location_service.dart';
import 'package:smartclothes/features/weather/services/weather_location_store.dart';
import 'package:smartclothes/features/weather/services/weather_service.dart';

import 'weather_fakes.dart';

void main() {
  late DateTime now;
  late FakeWeatherService service;
  late FakeLocationService location;

  WeatherController build() => WeatherController(
        locationService: location,
        repository: WeatherRepository(service: service, clock: () => now),
        clock: () => now,
      );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.utc(2026, 12, 13, 12);
    service = FakeWeatherService(
        weather: sampleWeather(temperature: 7, fetchedAt: now));
    location = FakeLocationService();
  });

  test('without a saved choice nothing is requested and no city is invented',
      () async {
    final controller = build();
    await controller.initialize('u1');
    expect(controller.state.status, WeatherStatus.idle);
    expect(controller.state.weather, isNull);
    expect(controller.state.location, isNull);
    expect(controller.weatherContext, isNull);
    expect(location.calls, 0);
    expect(service.calls, 0);
  });

  test('device location success shows weather and remembers the choice',
      () async {
    final controller = build();
    await controller.initialize('u1');
    await controller.useDeviceLocation();
    expect(controller.state.status, WeatherStatus.success);
    expect(controller.state.location!.isDeviceLocation, isTrue);
    expect(controller.weatherContext!.temperature, 7);

    final saved = await const WeatherLocationStore().load('u1');
    expect(saved.mode, WeatherLocationMode.device);

    // A new app start restores device mode automatically.
    final restarted = build();
    await restarted.initialize('u1');
    expect(restarted.state.status, WeatherStatus.success);
    expect(location.calls, 2);
  });

  test('permission denied is reported and not remembered', () async {
    location.result = const LocationError(LocationFailure.permissionDenied);
    final controller = build();
    await controller.initialize('u1');
    await controller.useDeviceLocation();
    expect(controller.state.status, WeatherStatus.permissionDenied);
    expect(controller.state.weather, isNull);
    expect(service.calls, 0);
    final saved = await const WeatherLocationStore().load('u1');
    expect(saved.mode, WeatherLocationMode.none);
  });

  test('permanent denial offers the app settings', () async {
    location.result =
        const LocationError(LocationFailure.permissionDeniedForever);
    final controller = build();
    await controller.initialize('u1');
    await controller.useDeviceLocation();
    expect(controller.state.status, WeatherStatus.permissionDeniedForever);
    await controller.openAppSettings();
    expect(location.appSettingsOpened, 1);
  });

  test('disabled location services are reported', () async {
    location.result = const LocationError(LocationFailure.servicesDisabled);
    final controller = build();
    await controller.initialize('u1');
    await controller.useDeviceLocation();
    expect(controller.state.status, WeatherStatus.locationDisabled);
    await controller.openLocationSettings();
    expect(location.locationSettingsOpened, 1);
  });

  test('location timeout becomes a recoverable error', () async {
    location.result = const LocationError(LocationFailure.timeout);
    final controller = build();
    await controller.initialize('u1');
    await controller.useDeviceLocation();
    expect(controller.state.status, WeatherStatus.error);
    expect(controller.state.message, contains('zamanında'));
  });

  test('weather timeout without cache becomes an error state', () async {
    service.error = const WeatherException(WeatherErrorType.timeout);
    final controller = build();
    await controller.initialize('u1');
    await controller.selectCity(istanbul);
    expect(controller.state.status, WeatherStatus.error);
    expect(controller.state.message, contains('zamanında'));
    expect(controller.weatherContext, isNull);
  });

  test('manual city is saved, restored and works without location permission',
      () async {
    location.result = const LocationError(LocationFailure.permissionDenied);
    final controller = build();
    await controller.initialize('u1');
    await controller.selectCity(istanbul);
    expect(controller.state.status, WeatherStatus.success);
    expect(controller.state.city, istanbul);
    expect(location.calls, 0);

    final restarted = build();
    await restarted.initialize('u1');
    expect(restarted.state.mode, WeatherLocationMode.manual);
    expect(restarted.state.city, istanbul);
    expect(restarted.state.status, WeatherStatus.success);
    expect(location.calls, 0);
  });

  test('switching back to automatic location forgets the city', () async {
    final controller = build();
    await controller.initialize('u1');
    await controller.selectCity(istanbul);
    await controller.useDeviceLocation();
    expect(controller.state.mode, WeatherLocationMode.device);
    final saved = await const WeatherLocationStore().load('u1');
    expect(saved.mode, WeatherLocationMode.device);
    expect(saved.city, isNull);
  });

  test('changing city updates weather and notifies listeners', () async {
    final controller = build();
    var notifications = 0;
    controller.addListener(() => notifications++);
    await controller.initialize('u1');
    await controller.selectCity(istanbul);
    service.weather = sampleWeather(temperature: 21, fetchedAt: now);
    await controller.selectCity(izmir);
    expect(controller.state.city, izmir);
    expect(controller.state.weather!.temperature, 21);
    expect(notifications, greaterThan(2));
  });

  test('offline refresh keeps the last data and marks it', () async {
    final controller = build();
    await controller.initialize('u1');
    await controller.selectCity(istanbul);
    now = now.add(const Duration(hours: 1));
    service.error = const WeatherException(WeatherErrorType.network);
    await controller.refresh();
    expect(controller.state.status, WeatherStatus.offline);
    expect(controller.state.weather!.temperature, 7);
    expect(controller.weatherContext, isNotNull);
  });

  test('offline data older than 6 hours is shown but not used for scoring',
      () async {
    final controller = build();
    await controller.initialize('u1');
    await controller.selectCity(istanbul);
    now = now.add(const Duration(hours: 7));
    service.error = const WeatherException(WeatherErrorType.network);
    await controller.refresh();
    expect(controller.state.status, WeatherStatus.offline);
    expect(controller.state.weather, isNotNull);
    expect(controller.weatherContext, isNull);
    expect(controller.hasStaleWeather, isTrue);
  });

  test('a slower old request cannot overwrite a newer city choice', () async {
    final controller = build();
    await controller.initialize('u1');
    location.pending = Completer<LocationResult>();
    final deviceRequest = controller.useDeviceLocation();
    await controller.selectCity(izmir);
    location.pending!
        .complete(const LocationSuccess(latitude: 41.0, longitude: 29.0));
    await deviceRequest;
    expect(controller.state.mode, WeatherLocationMode.manual);
    expect(controller.state.city, izmir);
  });

  test('accounts do not share location choices', () async {
    final controller = build();
    await controller.initialize('u1');
    await controller.selectCity(istanbul);
    await controller.initialize('u2');
    expect(controller.state.status, WeatherStatus.idle);
    expect(controller.state.city, isNull);
    await controller.initialize('u1');
    expect(controller.state.city, istanbul);
  });

  test('identityFor maps missing owners to guest', () {
    expect(WeatherController.identityFor(null), 'guest');
    expect(WeatherController.identityFor(''), 'guest');
    expect(WeatherController.identityFor('demo'), 'demo');
  });
}

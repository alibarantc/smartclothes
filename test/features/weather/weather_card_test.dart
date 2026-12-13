import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/core/theme/app_theme.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/weather/models/weather_location.dart';
import 'package:smartclothes/features/weather/presentation/city_search_sheet.dart';
import 'package:smartclothes/features/weather/presentation/weather_card.dart';
import 'package:smartclothes/features/weather/repositories/weather_repository.dart';
import 'package:smartclothes/features/weather/services/location_service.dart';
import 'package:smartclothes/features/weather/services/weather_service.dart';

import 'weather_fakes.dart';

void main() {
  late DateTime now;
  late FakeWeatherService service;
  late FakeLocationService location;
  late FakeGeocodingService geocoding;
  late WeatherController controller;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.utc(2026, 12, 13, 12);
    service = FakeWeatherService(
      weather: sampleWeather(temperature: 7, apparent: 4, fetchedAt: now),
    );
    location = FakeLocationService();
    geocoding = FakeGeocodingService(results: {
      'İzm': [izmir],
    });
    controller = WeatherController(
      locationService: location,
      repository: WeatherRepository(service: service, clock: () => now),
      clock: () => now,
    );
  });

  Future<void> pumpCard(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: WeatherCard(
            controller: controller,
            identity: 'u1',
            geocoding: geocoding,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('asks for a choice first and shows no invented weather',
      (tester) async {
    await pumpCard(tester);
    expect(find.byKey(const ValueKey('weather-prompt')), findsOneWidget);
    expect(find.text('Konumumu kullan'), findsOneWidget);
    expect(find.text('Şehir seç'), findsOneWidget);
    expect(find.textContaining('°C'), findsNothing);
    expect(location.calls, 0);
    expect(service.calls, 0);
  });

  testWidgets('device location success shows all weather details',
      (tester) async {
    await pumpCard(tester);
    await tester.tap(find.text('Konumumu kullan'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('weather-success')), findsOneWidget);
    expect(find.text('7°C'), findsOneWidget);
    expect(find.text('Hissedilen 4°C'), findsOneWidget);
    expect(find.text('Parçalı bulutlu'), findsOneWidget);
    expect(find.text('En düşük 4°C · En yüksek 10°C'), findsOneWidget);
    expect(find.text('Nem %60'), findsOneWidget);
    expect(find.text('Rüzgar 10 km/sa'), findsOneWidget);
    expect(find.text('Mevcut konum'), findsOneWidget);
    expect(find.textContaining('Son güncelleme:'), findsOneWidget);
    expect(
        find.text('Hava verisi: Open-Meteo.com (CC BY 4.0)'), findsOneWidget);
    expect(find.byKey(const ValueKey('weather-refresh')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('weather-change-location')), findsOneWidget);
  });

  testWidgets('permission denied offers retry and manual city', (tester) async {
    location.result = const LocationError(LocationFailure.permissionDenied);
    await pumpCard(tester);
    await tester.tap(find.text('Konumumu kullan'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather-permission-denied')),
        findsOneWidget);
    expect(find.text('Tekrar dene'), findsOneWidget);
    expect(find.text('Şehir seç'), findsOneWidget);
  });

  testWidgets('permanent denial links to app settings', (tester) async {
    location.result =
        const LocationError(LocationFailure.permissionDeniedForever);
    await pumpCard(tester);
    await tester.tap(find.text('Konumumu kullan'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather-permission-denied-forever')),
        findsOneWidget);
    await tester.tap(find.text('Ayarları aç'));
    await tester.pumpAndSettle();
    expect(location.appSettingsOpened, 1);
  });

  testWidgets('disabled location services link to location settings',
      (tester) async {
    location.result = const LocationError(LocationFailure.servicesDisabled);
    await pumpCard(tester);
    await tester.tap(find.text('Konumumu kullan'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather-location-disabled')),
        findsOneWidget);
    await tester.tap(find.text('Konum ayarları'));
    await tester.pumpAndSettle();
    expect(location.locationSettingsOpened, 1);
  });

  testWidgets('offline refresh shows the cached data with a notice',
      (tester) async {
    await pumpCard(tester);
    await controller.selectCity(istanbul);
    await tester.pumpAndSettle();
    expect(find.text('İstanbul, Türkiye'), findsOneWidget);

    service.error = const WeatherException(WeatherErrorType.network);
    await tester.tap(find.byKey(const ValueKey('weather-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather-offline')), findsOneWidget);
    expect(find.text('7°C'), findsOneWidget);
  });

  testWidgets('API errors without cache show an error with retry',
      (tester) async {
    service.error =
        const WeatherException(WeatherErrorType.http, statusCode: 500);
    await pumpCard(tester);
    await controller.selectCity(istanbul);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather-error')), findsOneWidget);
    expect(find.textContaining('500'), findsOneWidget);

    service.error = null;
    await tester.tap(find.text('Tekrar dene'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather-success')), findsOneWidget);
  });

  testWidgets('manual city can be searched and selected', (tester) async {
    await pumpCard(tester);
    await tester.tap(find.text('Şehir seç'));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const ValueKey('city-search-field')), 'İzm');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    expect(find.text('İzmir'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('city-result-0')));
    await tester.pumpAndSettle();

    expect(find.text('İzmir, Türkiye'), findsOneWidget);
    expect(controller.state.city, izmir);
    expect(location.calls, 0);
  });

  testWidgets('no overflow on a small screen with a long city name',
      (tester) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpCard(tester);
    await controller.selectCity(const WeatherLocation(
      latitude: 37.0,
      longitude: 35.3,
      name: 'Çok Uzun İsimli Bir Yerleşim Yeri Örneği',
      admin1: 'Kahramanmaraş Büyükşehir Belediyesi Bölgesi',
      country: 'Türkiye Cumhuriyeti',
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather-success')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('CitySearchSheet', () {
    Future<void> pumpSheet(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: CitySearchSheet(geocoding: geocoding)),
      ));
      await tester.pump();
    }

    const ankara = WeatherLocation(
        latitude: 39.92, longitude: 32.85, name: 'Ankara', country: 'Türkiye');
    const adana = WeatherLocation(
        latitude: 37.0, longitude: 35.32, name: 'Adana', country: 'Türkiye');

    testWidgets('debounces typing into a single request', (tester) async {
      geocoding.results['Ank'] = [ankara];
      await pumpSheet(tester);
      final field = find.byKey(const ValueKey('city-search-field'));
      await tester.enterText(field, 'An');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(field, 'Ank');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(geocoding.queries, ['Ank']);
      expect(find.text('Ankara'), findsOneWidget);
    });

    testWidgets('an older slow answer never replaces newer results',
        (tester) async {
      geocoding.pending['Ank'] = Completer<List<WeatherLocation>>();
      geocoding.pending['Ada'] = Completer<List<WeatherLocation>>();
      await pumpSheet(tester);
      final field = find.byKey(const ValueKey('city-search-field'));

      await tester.enterText(field, 'Ank');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.enterText(field, 'Ada');
      await tester.pump(const Duration(milliseconds: 450));
      expect(geocoding.queries, ['Ank', 'Ada']);

      geocoding.pending['Ada']!.complete([adana]);
      await tester.pump();
      geocoding.pending['Ank']!.complete([ankara]);
      await tester.pump();

      expect(find.text('Adana'), findsOneWidget);
      expect(find.text('Ankara'), findsNothing);
    });

    testWidgets('shows empty and error states', (tester) async {
      await pumpSheet(tester);
      final field = find.byKey(const ValueKey('city-search-field'));
      await tester.enterText(field, 'Xyzq');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(find.byKey(const ValueKey('city-search-empty')), findsOneWidget);

      geocoding.error = const WeatherException(WeatherErrorType.network);
      await tester.enterText(field, 'Muğla');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(find.byKey(const ValueKey('city-search-error')), findsOneWidget);
    });

    testWidgets('same-named places show region and country', (tester) async {
      geocoding.results['Kale'] = const [
        WeatherLocation(
            latitude: 37.4,
            longitude: 28.3,
            name: 'Kale',
            admin1: 'Malatya',
            country: 'Türkiye'),
        WeatherLocation(
            latitude: 37.7,
            longitude: 29.0,
            name: 'Kale',
            admin1: 'Denizli',
            country: 'Türkiye'),
      ];
      await pumpSheet(tester);
      await tester.enterText(
          find.byKey(const ValueKey('city-search-field')), 'Kale');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(find.text('Malatya, Türkiye'), findsOneWidget);
      expect(find.text('Denizli, Türkiye'), findsOneWidget);
    });
  });
}

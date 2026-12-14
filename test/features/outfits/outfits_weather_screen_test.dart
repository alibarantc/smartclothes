import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/outfits/presentation/outfits_screen.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/weather/repositories/weather_repository.dart';

import '../weather/weather_fakes.dart';

void main() {
  const repo = LocalWardrobeRepository();
  final now = DateTime.utc(2026, 12, 13, 12);
  late FakeWeatherService service;
  late WeatherController controller;

  ClothingItem garment(
    String id,
    ClothingCategory category, {
    ClothingSubtype? subtype,
  }) =>
      ClothingItem(
        id: id,
        ownerId: 'demo',
        name: id,
        category: category,
        color: 'siyah',
        subtype: subtype,
        createdAt: now,
        updatedAt: now,
      );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService();
    service = FakeWeatherService(
        weather: sampleWeather(temperature: 3, fetchedAt: now));
    controller = WeatherController(
      locationService: FakeLocationService(),
      repository: WeatherRepository(service: service, clock: () => now),
      clock: () => now,
    );
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: OutfitsScreen(
        ownerId: 'demo',
        repository: repo,
        weatherController: controller,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> saveBasics() async {
    await repo.saveItem(garment('shirt', ClothingCategory.tops));
    await repo.saveItem(garment('pants', ClothingCategory.bottoms));
    await repo.saveItem(garment('shoes', ClothingCategory.shoes));
  }

  testWidgets('without weather the screen explains how to enable it',
      (tester) async {
    await saveBasics();
    await open(tester);
    expect(find.text('1 kombin önerisi'), findsOneWidget);
    expect(
      find.text(
          'Havaya göre sıralama için Ana Sayfa’dan konum veya şehir seç.'),
      findsOneWidget,
    );
    expect(find.text('Soğuk hava için katmanlı kombin'), findsNothing);
  });

  testWidgets('cold weather adds the coat and shows a real reason',
      (tester) async {
    await saveBasics();
    await repo.saveItem(garment('coat', ClothingCategory.outerwear,
        subtype: ClothingSubtype.coat));
    await controller.initialize('demo');
    await controller.selectCity(istanbul);
    await open(tester);

    expect(find.textContaining('sıralamaya dahil'), findsOneWidget);
    expect(find.textContaining('coat'), findsOneWidget);
    expect(find.text('Soğuk hava için katmanlı kombin'), findsOneWidget);
    expect(find.byKey(const ValueKey('outfits-no-outerwear')), findsNothing);
  });

  testWidgets('missing outerwear is explained instead of invented',
      (tester) async {
    await saveBasics();
    await controller.initialize('demo');
    await controller.selectCity(istanbul);
    await open(tester);
    expect(find.byKey(const ValueKey('outfits-no-outerwear')), findsOneWidget);
    expect(find.text('1 kombin önerisi'), findsOneWidget);
  });

  testWidgets('changing the city re-ranks suggestions immediately',
      (tester) async {
    await saveBasics();
    await repo.saveItem(garment('coat', ClothingCategory.outerwear,
        subtype: ClothingSubtype.coat));
    await controller.initialize('demo');
    await controller.selectCity(istanbul);
    await open(tester);
    expect(find.textContaining('coat'), findsOneWidget);

    service.weather = sampleWeather(temperature: 31, fetchedAt: now);
    await controller.selectCity(izmir);
    await tester.pumpAndSettle();
    expect(find.textContaining('coat'), findsNothing);
  });
}

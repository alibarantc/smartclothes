// Performance measurement (Commit #21). Skipped unless PERF_OUT is given:
//
//   flutter test test/perf/perf_measure_test.dart \
//     --dart-define=PERF_OUT=/tmp/perf-after.json
//
// Runs the same scenario on a small and a large synthetic wardrobe and
// writes read counts and timings as JSON. Read counts are exact; timings
// are wall-clock on the machine running the tests (flutter_tester, no
// device), median of several runs where noted.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/core/navigation/main_navigation_screen.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/onboarding/services/preferences_store.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/repositories/local_shopping_repository.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/repositories/local_style_box_repository.dart';
import 'package:smartclothes/features/style_box/services/style_box_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/repositories/local_wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository_factory.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';

import 'perf_support.dart';

const perfOut = String.fromEnvironment('PERF_OUT');

int _median(List<int> values) => (values..sort())[values.length ~/ 2];

void main() {
  final enabled = perfOut.isNotEmpty;
  final results = <String, Object>{};

  tearDownAll(() {
    if (!enabled) return;
    results['environment'] = {
      'runner': 'flutter test (flutter_tester, headless), demo mode',
      'machine':
          '${Platform.numberOfProcessors} CPU, ${Platform.operatingSystem}',
      'dart': Platform.version.split(' ').first,
    };
    File(perfOut)
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });

  Future<(CountingWardrobeRepository, CountingWearHistoryRepository)> seed(
      WidgetTester tester, int size) async {
    final garments = syntheticWardrobe(size);
    SharedPreferences.setMockInitialValues({
      const LocalWardrobeRepository().storageKey('demo'):
          jsonEncode(garments.map((g) => g.toJson()).toList()),
    });
    AuthService.instance = AuthService()..enterDemoMode();
    // Fresh controllers per run (no state from the previous size).
    WearHistoryController.instance = WearHistoryController();
    SavedOutfitsController.instance = SavedOutfitsController();
    StyleBoxController.instance = StyleBoxController();
    WeatherController.instance = WeatherController();
    final wardrobe =
        CountingWardrobeRepository(const LocalWardrobeRepository());
    final wear =
        CountingWearHistoryRepository(const LocalWearHistoryRepository());
    await tester.runAsync(() async {
      await const PreferencesStore().save(
          'demo',
          const UserPreferences(
              styles: {ClothingStyle.casual}, isComplete: true));
      final days = size < 50 ? 10 : 40;
      for (var d = 0; d < days; d++) {
        final day = DateTime(2026, 12, 14).subtract(Duration(days: d));
        final picked = [garments[d % garments.length]];
        await const LocalWearHistoryRepository().recordWear(
          WearHistoryEntry(
            id: 'w$d',
            ownerId: 'demo',
            outfitName: 'Kombin $d',
            garmentSnapshots: [
              for (final g in picked)
                GarmentSnapshot(
                    clothingItemId: g.id,
                    name: g.name,
                    category: g.category,
                    color: g.color),
            ],
            wornAt: day.toUtc(),
            localDate: localDateOf(day),
            timeZoneOffsetMinutes: 180,
            source: WearSource.singleItem,
            createdAt: day.toUtc(),
            updatedAt: day.toUtc(),
          ),
          requireClean: false,
        );
      }
    });
    // Same wrapping as production (shared in-flight reads); the counter
    // sits underneath, so it counts real backend reads.
    WardrobeRepositoryFactory.debugOverride =
        () => CoalescingWardrobeRepository(wardrobe);
    WearHistoryRepositoryFactory.debugOverride = () => wear;
    addTearDown(() {
      WardrobeRepositoryFactory.debugOverride = null;
      WearHistoryRepositoryFactory.debugOverride = null;
    });
    return (wardrobe, wear);
  }

  Future<int> settle(WidgetTester tester) async {
    final watch = Stopwatch()..start();
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
    }
    return watch.elapsedMilliseconds;
  }

  Map<String, Object> snapshot(CountingWardrobeRepository w,
          CountingWearHistoryRepository h, int ms) =>
      {
        'wardrobeListCalls': w.listCalls,
        'wardrobeDocumentsRead': w.documentsRead,
        'wearHistoryCalls': h.total,
        'wearHistoryByMethod': Map.of(h.calls),
        'elapsedMs': ms,
      };

  for (final size in [20, 500]) {
    testWidgets('app flow, $size garments', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (wardrobe, wear) = await seed(tester, size);
      final flow = <String, Object>{};
      await tester.pumpWidget(
          const MaterialApp(home: MainNavigationScreen(ownerId: 'demo')));
      flow['1_home_open'] = snapshot(wardrobe, wear, await settle(tester));

      Future<void> tab(String label, String key) async {
        wardrobe.reset();
        wear.reset();
        await tester.tap(find.descendant(
            of: find.byType(NavigationBar), matching: find.text(label)));
        flow[key] = snapshot(wardrobe, wear, await settle(tester));
      }

      await tab('Dolabım', '2_to_wardrobe');
      await tab('Kombinler', '3_to_outfits');
      await tab('Ana Sayfa', '4_back_home');
      await tab('Kombinler', '5_to_outfits_again');
      await tab('Dolabım', '6_to_wardrobe_again');
      results['flow_$size'] = flow;
    }, skip: !enabled);
  }

  for (final size in [20, 500]) {
    test('style box analysis, $size garments', () {
      final wardrobe = syntheticWardrobe(size);
      const service = StyleBoxScoringService();
      final times = <int>[];
      for (var run = 0; run < 5; run++) {
        final watch = Stopwatch()..start();
        service.run(StyleBoxInput(
          ownerId: 'demo',
          wardrobe: wardrobe,
          preferences: const StyleBoxPreferences(),
          now: DateTime.utc(2026, 12, 14, 12),
        ));
        times.add(watch.elapsedMicroseconds);
      }
      results['style_box_$size'] = {
        'medianMs': _median(times) / 1000,
        'runs': times.length,
      };
    }, skip: !enabled);
  }

  for (final purchases in [20, 500]) {
    test('purchase history paging, $purchases purchases', () async {
      final now = DateTime.utc(2026, 12, 14);
      SharedPreferences.setMockInitialValues({
        LocalStyleBoxRepository.storageKey('demo'): jsonEncode({
          'wishlist': [
            for (var i = 0; i < purchases; i++)
              ShoppingListItem(
                id: 'manual-p${i.toString().padLeft(6, '0')}',
                ownerId: 'demo',
                name: 'Ürün $i',
                status: ShoppingStatus.purchased,
                actualPriceMinor: 1000 + i,
                purchasedAt: now.subtract(Duration(hours: i)),
                createdAt: now.subtract(const Duration(days: 30)),
                updatedAt: now,
              ).toJson(),
          ],
          'feedback': [],
        }),
      });
      final repo = LocalShoppingRepository(clock: () => now);
      final pages = <int>[];
      var pageCount = 0;
      var seen = 0;
      (int, String)? cursor;
      do {
        final watch = Stopwatch()..start();
        final page = await repo.listPurchases('demo', limit: 20, after: cursor);
        pages.add(watch.elapsedMicroseconds);
        seen += page.items.length;
        cursor = page.nextCursor;
        pageCount++;
      } while (cursor != null);
      expect(seen, purchases);
      results['purchases_$purchases'] = {
        'pages': pageCount,
        'medianPageMs': _median(pages) / 1000,
        'totalMs': pages.fold(0, (a, b) => a + b) / 1000,
      };
    }, skip: !enabled);
  }

  testWidgets('photo decode for an 84 dp thumbnail', (tester) async {
    // A 3024×4032 camera-sized image (JPEG-like workload, PNG encoded).
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 3024, 4032),
          Paint()..color = const Color(0xFF556B2F));
      final image = await recorder.endRecording().toImage(3024, 4032);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    });
    Future<Map<String, num>> decode(int? targetWidth) async {
      final times = <int>[];
      var pixels = 0;
      for (var run = 0; run < 5; run++) {
        final watch = Stopwatch()..start();
        final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes!),
            targetWidth: targetWidth);
        final frame = await codec.getNextFrame();
        times.add(watch.elapsedMicroseconds);
        pixels = frame.image.width * frame.image.height;
        frame.image.dispose();
      }
      return {
        'medianMs': _median(times) / 1000,
        'decodedMegabytes': pixels * 4 / (1024 * 1024),
      };
    }

    final full = await tester.runAsync(() => decode(null));
    // 84 dp × 3 (highest common device pixel ratio).
    final thumb = await tester.runAsync(() => decode(252));
    results['photo_decode'] = {
      'source': '3024x4032',
      'full': full!,
      'thumbnail252px': thumb!,
    };
  }, skip: !enabled);
}

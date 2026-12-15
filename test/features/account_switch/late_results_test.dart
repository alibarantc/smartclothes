// Commit #21: a read that belonged to the previous account and finishes
// after an account switch must never show that account's data on the new
// screen, nor point shared controllers back at it.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/outfits/presentation/outfits_screen.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/presentation/wardrobe_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/repositories/local_wear_history_repository.dart';

/// Local wardrobe whose reads for [slowOwner] wait for [gate].
class _SlowForOwner implements WardrobeRepository {
  _SlowForOwner(this.slowOwner);

  final String slowOwner;
  final Completer<void> gate = Completer<void>();
  final LocalWardrobeRepository inner = const LocalWardrobeRepository();

  @override
  Future<List<ClothingItem>> listItems(String ownerId) async {
    final items = await inner.listItems(ownerId);
    if (ownerId == slowOwner) await gate.future;
    return items;
  }

  @override
  Future<void> saveItem(ClothingItem item) => inner.saveItem(item);

  @override
  Future<void> deleteItem(String ownerId, String itemId) =>
      inner.deleteItem(ownerId, itemId);
}

class _NoImages implements WardrobeImageStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  final now = DateTime.utc(2026, 12, 1);

  ClothingItem garment(String owner, String id, ClothingCategory category) =>
      ClothingItem(
        id: id,
        ownerId: owner,
        name: '$owner ${category.name}',
        category: category,
        color: 'siyah',
        createdAt: now,
        updatedAt: now,
      );

  Future<void> seed(String owner, String prefix) async {
    const repo = LocalWardrobeRepository();
    await repo.saveItem(garment(owner, '${prefix}top', ClothingCategory.tops));
    await repo
        .saveItem(garment(owner, '${prefix}bottom', ClothingCategory.bottoms));
    await repo
        .saveItem(garment(owner, '${prefix}shoe', ClothingCategory.shoes));
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService();
    await seed('demo', 'd');
    await seed('real', 'r');
  });

  WearHistoryController wearController() => WearHistoryController(
        repositoryResolver: () => const LocalWearHistoryRepository(),
        wardrobeResolver: () => const LocalWardrobeRepository(),
      );

  SavedOutfitsController savedController() => SavedOutfitsController(
        repositoryResolver: () => const LocalSavedOutfitRepository(),
        wardrobeResolver: () => const LocalWardrobeRepository(),
      );

  for (final replaceTree in [false, true]) {
    final how = replaceTree ? 'new screen (sign-in)' : 'same screen';
    testWidgets(
        'Kombinler: a late demo read after switching to a real account '
        'changes nothing ($how)', (tester) async {
      final repository = _SlowForOwner('demo');
      final wear = wearController();
      final saved = savedController();
      final weather = WeatherController();
      addTearDown(wear.dispose);
      addTearDown(saved.dispose);
      addTearDown(weather.dispose);

      Widget screen(String owner) => MaterialApp(
            home: OutfitsScreen(
              key: replaceTree ? ValueKey(owner) : null,
              ownerId: owner,
              repository: repository,
              wearHistoryController: wear,
              savedOutfitsController: saved,
              weatherController: weather,
            ),
          );

      await tester.pumpWidget(screen('demo'));
      await tester.pump();
      // Demo's read is still running when the user signs in.
      await tester.pumpWidget(screen('real'));
      await tester.pumpAndSettle();
      expect(wear.ownerId, 'real');
      expect(saved.ownerId, 'real');
      expect(weather.identity, 'real');
      expect(find.textContaining('real tops'), findsWidgets);

      repository.gate.complete();
      await tester.pumpAndSettle();

      expect(wear.ownerId, 'real');
      expect(saved.ownerId, 'real');
      expect(weather.identity, 'real');
      expect(find.textContaining('demo '), findsNothing);
      expect(find.textContaining('real tops'), findsWidgets);
    });
  }

  testWidgets('Dolabım: a late read of the previous account is discarded',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _SlowForOwner('demo');
    Widget screen(String owner) => MaterialApp(
          home: WardrobeScreen(
              ownerId: owner, repository: repository, images: _NoImages()),
        );
    await tester.pumpWidget(screen('demo'));
    await tester.pump();
    await tester.pumpWidget(screen('real'));
    await tester.pumpAndSettle();
    expect(find.text('real tops'), findsOneWidget);

    repository.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('real tops'), findsOneWidget);
    expect(find.text('demo tops'), findsNothing);
  });
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/onboarding/services/preferences_store.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/style_box/repositories/local_style_box_repository.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/repositories/local_wear_history_repository.dart';

import 'style_box_fakes.dart';

/// Counts how often the wardrobe is read.
class CountingWardrobe extends LocalWardrobeRepository {
  CountingWardrobe();
  int reads = 0;
  Completer<void>? gate;

  @override
  Future<List<ClothingItem>> listItems(String ownerId) async {
    reads++;
    await gate?.future;
    return super.listItems(ownerId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late StyleBoxController controller;
  late CountingWardrobe wardrobe;
  late WearHistoryController wear;

  Future<void> seed(List<ClothingItem> items) async {
    for (final item in items) {
      await const LocalWardrobeRepository().saveItem(item);
    }
  }

  StyleBoxController build({int isolateThreshold = 250}) => StyleBoxController(
        repositoryResolver: () =>
            LocalStyleBoxRepository(clock: () => styleNow),
        wardrobeResolver: () => wardrobe,
        clock: () => styleNow,
        savedOutfits: SavedOutfitsController(
          repositoryResolver: () => const LocalSavedOutfitRepository(),
          wardrobeResolver: () => const LocalWardrobeRepository(),
        ),
        weather: WeatherController(),
        wearHistory: wear,
        isolateThreshold: isolateThreshold,
        debounce: Duration.zero,
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await seed([...fullWardrobe(), ...fullWardrobe(owner: 'other')]);
    wardrobe = CountingWardrobe();
    wear = WearHistoryController(
      repositoryResolver: () =>
          LocalWearHistoryRepository(clock: () => styleNow),
      wardrobeResolver: () => const LocalWardrobeRepository(),
      clock: () => styleNow,
    );
    controller = build();
  });

  tearDown(() => controller.dispose());

  test('loads once per account and analyzes the wardrobe', () async {
    await controller.initialize('demo');
    await controller.initialize('demo');
    expect(controller.status, StyleBoxStatus.ready);
    expect(wardrobe.reads, 1);
    expect(controller.result!.analysis.totalItems, fullWardrobe().length);
    expect(controller.result!.top, isNotEmpty);
  });

  test('uses the style profile when one is saved', () async {
    await const PreferencesStore().save(
        'demo',
        const UserPreferences(
            styles: {ClothingStyle.classic}, isComplete: true));
    await controller.initialize('demo');
    expect(controller.preferences.preferredStyles, {ClothingStyle.classic});
    expect(controller.result!.ranked.any((r) => r.components['style'] == 1),
        isTrue);
  });

  test('wishlist toggles; hide and restore change the suggestions', () async {
    await controller.initialize('demo');
    final id = controller.result!.top.first.template.id;
    await controller.toggleWishlist(id);
    expect(controller.isWishlisted(id), isTrue);
    expect(controller.wishlist.single.id, id);
    await controller.toggleWishlist(id);
    expect(controller.isWishlisted(id), isFalse);

    await controller.hide(id);
    expect(controller.result!.byTemplate(id), isNull);
    expect(controller.hiddenTemplates.single.id, id);
    await controller.restore(id);
    expect(controller.result!.byTemplate(id), isNotNull);
  });

  test('adding the garment fulfils the suggestion and re-analyzes', () async {
    await controller.initialize('demo');
    final target = controller.result!.top.first;
    final before = controller.result!.analysis.totalItems;
    final t = target.template;
    final real = item('new-real', t.category,
        name: t.name,
        color: t.color,
        subtype: t.subtype,
        seasons: t.seasons,
        occasions: t.occasions,
        styles: t.styles,
        warmth: t.warmthLevel);
    await const LocalWardrobeRepository().saveItem(real);
    await controller.garmentAdded(target.template.id, real);
    expect(controller.result!.analysis.totalItems, before + 1);
    expect(controller.result!.byTemplate(target.template.id), isNull);
    expect(
        controller.userData.feedback[target.template.id]!.linkedClothingItemId,
        'new-real');
    // Nothing virtual reached the stored wardrobe.
    final stored = await const LocalWardrobeRepository().listItems('demo');
    expect(stored.any((i) => ClothingTemplate.isVirtualId(i.id)), isFalse);
  });

  test('garment changes from wear tracking re-run the analysis', () async {
    await controller.initialize('demo');
    expect(controller.result!.analysis.laundryGaps, isEmpty);
    final dirty =
        fullWardrobe().first.copyWith(laundryStatus: LaundryStatus.dirty);
    wear.addGarmentListener((_) {});
    // Simulate the wear controller's garment notification.
    controller.updateWardrobe('demo', [
      dirty,
      ...fullWardrobe().skip(1),
    ]);
    await controller.schedule();
    expect(controller.result!.analysis.laundryGaps.single.item.id, dirty.id);
  });

  test('switching accounts drops late results and does not mix data', () async {
    wardrobe.gate = Completer<void>();
    final pending = controller.initialize('demo');
    final other = controller.initialize('other');
    wardrobe.gate!.complete();
    await Future.wait([pending, other]);
    expect(controller.ownerId, 'other');
    expect(controller.wardrobe.every((i) => i.ownerId == 'other'), isTrue);
    await controller.initialize(null);
    expect(controller.status, StyleBoxStatus.unavailable);
    expect(controller.result, isNull);
  });

  test('large wardrobes are analyzed in a background isolate', () async {
    controller.dispose();
    controller = build(isolateThreshold: 3);
    await controller.initialize('demo');
    expect(controller.status, StyleBoxStatus.ready);
    expect(controller.result!.top, isNotEmpty);
  });

  test('repeated requests are merged into one run', () async {
    await controller.initialize('demo');
    final runs = <Future<void>>[
      for (var i = 0; i < 5; i++) controller.schedule(),
    ];
    expect(runs.toSet().length, 1);
    await Future.wait(runs);
    expect(controller.status, StyleBoxStatus.ready);
  });
}

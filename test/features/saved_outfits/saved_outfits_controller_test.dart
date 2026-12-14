import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/saved_outfits/repositories/saved_outfit_repository.dart';
import 'package:smartclothes/features/saved_outfits/repositories/saved_outfit_repository_factory.dart';
import 'package:smartclothes/features/saved_outfits/services/outfit_availability_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';

import 'saved_outfit_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CountingSavedOutfitRepository repository;
  late FlakyWardrobeRepository wardrobe;

  SavedOutfitsController build() => SavedOutfitsController(
        repositoryResolver: () => repository,
        wardrobeResolver: () => wardrobe,
        clock: () => testNow,
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    wardrobe = FlakyWardrobeRepository();
    repository = CountingSavedOutfitRepository(wardrobe: wardrobe);
    await seedWardrobe([...basicWardrobe('demo'), ...basicWardrobe('u2')]);
  });

  const base = ['top1', 'bottom1', 'shoe1'];

  group('availability', () {
    const service = OutfitAvailabilityService();
    final outfit = savedOutfit('o1', base);

    test('ready when every garment exists and is clean', () {
      final report = service.evaluate(
          outfit, OutfitAvailabilityService.index(basicWardrobe()));
      expect(report.status, OutfitAvailability.ready);
      expect(report.status.label, 'Giyilmeye hazır');
      expect(report.items.map((e) => e.id), base);
    });

    test('dirty when a garment is in the laundry, ready again when clean', () {
      final items = basicWardrobe();
      final dirty = [
        for (final item in items)
          item.id == 'bottom1'
              ? item.copyWith(laundryStatus: LaundryStatus.dirty)
              : item,
      ];
      final report =
          service.evaluate(outfit, OutfitAvailabilityService.index(dirty));
      expect(report.status, OutfitAvailability.dirty);
      expect(report.dirtyItems.single.id, 'bottom1');
      expect(
          service
              .evaluate(outfit, OutfitAvailabilityService.index(items))
              .status,
          OutfitAvailability.ready);
    });

    test('missing when a garment was deleted; the outfit is kept', () {
      final items = basicWardrobe().where((e) => e.id != 'top1');
      final report =
          service.evaluate(outfit, OutfitAvailabilityService.index(items));
      expect(report.status, OutfitAvailability.missing);
      expect(report.missingIds, ['top1']);
      expect(report.items.map((e) => e.id), ['bottom1', 'shoe1']);
    });

    test('a read error is "unknown", never "missing"', () {
      final report = service.evaluate(outfit, null);
      expect(report.status, OutfitAvailability.unknown);
      expect(report.missingIds, isEmpty);
    });

    test('garments of another owner count as missing', () {
      final report = service.evaluate(
          outfit, OutfitAvailabilityService.index(basicWardrobe('u2')));
      expect(report.status, OutfitAvailability.missing);
    });

    test('renamed garments show their new name', () {
      final renamed = [
        for (final item in basicWardrobe())
          item.id == 'top1' ? item.copyWith(name: 'Yeni gömlek') : item,
      ];
      final report =
          service.evaluate(outfit, OutfitAvailabilityService.index(renamed));
      expect(report.items.first.name, 'Yeni gömlek');
    });
  });

  test('loads once per account; tab switches do not re-read', () async {
    final controller = build();
    await controller.initialize('demo');
    await controller.initialize('demo');
    await controller.initialize('demo');
    expect(repository.listCalls, 1);
    expect(wardrobe.listCalls, 1);
    expect(controller.status, SavedOutfitsStatus.ready);
  });

  test('a shared wardrobe read is reused', () async {
    final controller = build();
    await controller.initialize('demo',
        wardrobeItems: await const LocalWardrobeRepository().listItems('demo'));
    expect(wardrobe.listCalls, 0);
    expect(controller.wardrobeById, isNotNull);
  });

  test('quick double taps save exactly one outfit', () async {
    final controller = build();
    await controller.initialize('demo');
    repository.createDelay = const Duration(milliseconds: 20);
    final first = controller.saveOutfit(clothingItemIds: base, name: 'A');
    final second = controller
        .saveOutfit(clothingItemIds: ['shoe1', 'bottom1', 'top1'], name: 'B');
    expect(controller.isSaving(SavedOutfit.fingerprintOf(base)), isTrue);
    final results = await Future.wait([first, second]);
    expect(results[0].id, results[1].id);
    expect(repository.createCalls, 1);
    expect(controller.outfits, hasLength(1));
    await expectLater(
      controller.saveOutfit(clothingItemIds: base, name: 'C'),
      throwsA(isA<DuplicateOutfitException>()),
    );
  });

  test('favourite toggles optimistically and rolls back on failure', () async {
    final controller = build();
    await controller.initialize('demo');
    final outfit =
        await controller.saveOutfit(clothingItemIds: base, name: 'A');
    repository.failFavorite = true;
    final pending = controller.setFavorite(outfit, true);
    expect(controller.byId(outfit.id)!.isFavorite, isTrue,
        reason: 'optimistic update');
    await expectLater(pending, throwsA(isA<StateError>()));
    expect(controller.byId(outfit.id)!.isFavorite, isFalse,
        reason: 'rolled back');

    repository.failFavorite = false;
    await controller.setFavorite(outfit, true);
    expect(controller.favorites.map((e) => e.id), [outfit.id]);
  });

  test('favouriting a recommendation saves it; unfavouriting keeps it',
      () async {
    final controller = build();
    await controller.initialize('demo');
    await controller.toggleRecommendationFavorite(
        clothingItemIds: base, defaultName: 'Beyaz gömlek kombini');
    final saved = controller.byFingerprint(SavedOutfit.fingerprintOf(base))!;
    expect(saved.isFavorite, isTrue);
    expect(saved.source, SavedOutfitSource.recommended);

    await controller.toggleRecommendationFavorite(
        clothingItemIds: base, defaultName: 'x');
    expect(controller.byId(saved.id)!.isFavorite, isFalse);
    expect(controller.outfits, hasLength(1));
  });

  test('a conflicting update shows the newest version', () async {
    final controller = build();
    await controller.initialize('demo');
    final outfit =
        await controller.saveOutfit(clothingItemIds: base, name: 'A');
    // Another device favourites it directly in storage.
    await repository.inner.setFavorite('demo', outfit.id, isFavorite: true);
    await expectLater(
      controller.updateOutfit(outfit.copyWith(name: 'B')),
      throwsA(isA<SavedOutfitConflictException>()),
    );
    expect(controller.byId(outfit.id)!.isFavorite, isTrue);
    expect(controller.byId(outfit.id)!.name, 'A');
    expect(
        savedOutfitErrorMessage(
            SavedOutfitConflictException(controller.byId(outfit.id)!)),
        contains('başka bir yerde'));
  });

  test('switching accounts resets state and ignores stale results', () async {
    final controller = build();
    await controller.initialize('demo');
    await controller.saveOutfit(clothingItemIds: base, name: 'Demo');

    final slow = Completer<void>();
    repository.createDelay = const Duration(milliseconds: 30);
    final late = controller.saveOutfit(
        clothingItemIds: ['dress1', 'shoe1'],
        name: 'Late').whenComplete(slow.complete);
    await controller.initialize('u2');
    expect(controller.outfits, isEmpty);
    await late;
    await slow.future;
    // The demo save finished after the switch; it must not leak into u2.
    expect(controller.outfits, isEmpty);
    expect(controller.ownerId, 'u2');

    await controller.initialize('demo');
    expect(
        controller.outfits.map((e) => e.name), containsAll(['Demo', 'Late']));
  });

  test('list errors are reported and retry recovers', () async {
    repository.failList = true;
    final controller = build();
    await controller.initialize('demo');
    expect(controller.status, SavedOutfitsStatus.error);
    repository.failList = false;
    await controller.refresh();
    expect(controller.status, SavedOutfitsStatus.ready);
  });

  test('a wardrobe read failure gives "unknown" availability', () async {
    final controller = build();
    await controller.initialize('demo');
    final outfit =
        await controller.saveOutfit(clothingItemIds: base, name: 'A');
    wardrobe.fail = true;
    await controller.refreshWardrobe();
    expect(
        controller.availabilityOf(outfit).status, OutfitAvailability.unknown);
    wardrobe.fail = false;
    await controller.refreshWardrobe();
    expect(controller.availabilityOf(outfit).status, OutfitAvailability.ready);
  });

  test('deleting an outfit keeps garments', () async {
    final controller = build();
    await controller.initialize('demo');
    final outfit =
        await controller.saveOutfit(clothingItemIds: base, name: 'A');
    await controller.deleteOutfit(outfit);
    expect(controller.outfits, isEmpty);
    expect((await const LocalWardrobeRepository().listItems('demo')).length,
        basicWardrobe().length);
  });

  test('without a user the controller is unavailable and reads nothing',
      () async {
    final controller = build();
    await controller.initialize(null);
    expect(controller.status, SavedOutfitsStatus.unavailable);
    expect(repository.listCalls, 0);
    await expectLater(
      controller.saveOutfit(clothingItemIds: base, name: 'A'),
      throwsA(isA<StateError>()),
    );
  });

  test('demo mode uses the on-device repository', () {
    final auth = AuthService();
    auth.enterDemoMode();
    expect(SavedOutfitRepositoryFactory.forCurrentSession(authService: auth),
        isA<LocalSavedOutfitRepository>());
    expect(
        () => SavedOutfitRepositoryFactory.forCurrentSession(
            authService: AuthService()),
        throwsStateError);
  });

  test('error messages are Turkish', () {
    final existing = savedOutfit('o1', base, name: 'Ofis');
    expect(savedOutfitErrorMessage(DuplicateOutfitException(existing)),
        contains('Ofis'));
    expect(savedOutfitErrorMessage(const ForeignGarmentException(['x'])),
        contains('dolabında'));
    expect(savedOutfitErrorMessage(Exception('x')), contains('tekrar dene'));
  });
}

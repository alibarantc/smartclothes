import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/repositories/firestore_saved_outfit_repository.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/saved_outfits/repositories/saved_outfit_repository.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/firestore_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

import 'saved_outfit_fakes.dart';

/// The same contract runs against both implementations. The Firestore one
/// uses fake_cloud_firestore for behaviour only; security rules are tested
/// separately against the real emulator (firestore-tests/).
void main() {
  runContract(
    'LocalSavedOutfitRepository',
    () async {
      SharedPreferences.setMockInitialValues({});
      const wardrobe = LocalWardrobeRepository();
      return (const LocalSavedOutfitRepository(), wardrobe);
    },
    concurrencyIsModelled: true,
  );

  runContract(
    'FirestoreSavedOutfitRepository',
    () async {
      final firestore = FakeFirebaseFirestore();
      final wardrobe = FirestoreWardrobeRepository(firestore: firestore);
      return (
        FirestoreSavedOutfitRepository(
            firestore: firestore, wardrobe: wardrobe),
        wardrobe,
      );
    },
    // fake_cloud_firestore runs transactions without isolation or retries,
    // so it cannot model two devices racing. That guarantee is verified
    // against the real emulator in firestore-tests/ (concurrent
    // transactions + rules that forbid rewriting a key document).
    concurrencyIsModelled: false,
  );

  group('FirestoreSavedOutfitRepository storage', () {
    late FakeFirebaseFirestore firestore;
    late FirestoreSavedOutfitRepository repository;
    late FirestoreWardrobeRepository wardrobe;

    setUp(() async {
      firestore = FakeFirebaseFirestore();
      wardrobe = FirestoreWardrobeRepository(firestore: firestore);
      repository = FirestoreSavedOutfitRepository(
          firestore: firestore, wardrobe: wardrobe);
      for (final item in basicWardrobe('u1')) {
        await wardrobe.saveItem(item);
      }
    });

    Future<Map<String, dynamic>?> keyDoc(String fingerprint) async =>
        (await firestore.doc('users/u1/savedOutfitKeys/fp-$fingerprint').get())
            .data();

    test('writes the outfit and its uniqueness key together', () async {
      final outfit =
          savedOutfit('o1', ['top1', 'bottom1', 'shoe1'], owner: 'u1');
      await repository.createOutfit(outfit);
      final stored = await firestore.doc('users/u1/savedOutfits/o1').get();
      expect(stored.data()?['fingerprint'], 'bottom1.shoe1.top1');
      expect(await keyDoc('bottom1.shoe1.top1'), {'outfitId': 'o1'});
    });

    test('editing garments moves the key; deleting removes it', () async {
      await repository.createOutfit(
          savedOutfit('o1', ['top1', 'bottom1', 'shoe1'], owner: 'u1'));
      final before = (await repository.getOutfit('u1', 'o1'))!;
      await repository.updateOutfit(before.copyWith(
        clothingItemIds: ['top2', 'bottom1', 'shoe1'],
        updatedAt: testNow.add(const Duration(minutes: 1)),
      ));
      expect(await keyDoc('bottom1.shoe1.top1'), isNull);
      expect(await keyDoc('bottom1.shoe1.top2'), {'outfitId': 'o1'});

      await repository.deleteOutfit('u1', 'o1');
      expect(await keyDoc('bottom1.shoe1.top2'), isNull);
      expect((await firestore.doc('users/u1/savedOutfits/o1').get()).exists,
          isFalse);
    });

    test('malformed documents are skipped', () async {
      await repository
          .createOutfit(savedOutfit('o1', ['dress1', 'shoe1'], owner: 'u1'));
      await firestore
          .doc('users/u1/savedOutfits/broken')
          .set({'id': 'broken', 'name': 42});
      final list = await repository.listOutfits('u1');
      expect(list.map((e) => e.id), ['o1']);
    });
  });
}

typedef RepoPair = (SavedOutfitRepository, WardrobeRepository);

void runContract(
  String name,
  Future<RepoPair> Function() create, {
  required bool concurrencyIsModelled,
}) {
  group(name, () {
    late SavedOutfitRepository repository;
    late WardrobeRepository wardrobe;

    setUp(() async {
      final pair = await create();
      repository = pair.$1;
      wardrobe = pair.$2;
      for (final item in [...basicWardrobe('u1'), ...basicWardrobe('u2')]) {
        await wardrobe.saveItem(item);
      }
    });

    final base = ['top1', 'bottom1', 'shoe1'];

    test('create, read, list, update and delete', () async {
      final created =
          await repository.createOutfit(savedOutfit('o1', base, owner: 'u1'));
      expect(created.id, 'o1');
      expect((await repository.getOutfit('u1', 'o1'))!.name, 'Kombin');
      expect(await repository.getOutfit('u1', 'nope'), isNull);

      await repository.createOutfit(savedOutfit('o2', ['dress1', 'shoe1'],
          owner: 'u1', createdAt: testNow.add(const Duration(hours: 1))));
      expect(
          (await repository.listOutfits('u1')).map((e) => e.id), ['o2', 'o1']);

      final updated = await repository.updateOutfit(created.copyWith(
        name: 'Yeni ad',
        notes: 'Not',
        updatedAt: testNow.add(const Duration(minutes: 3)),
      ));
      expect(updated.name, 'Yeni ad');
      expect(updated.notes, 'Not');
      expect(updated.createdAt, created.createdAt);
      expect(updated.source, created.source);

      await repository.deleteOutfit('u1', 'o1');
      expect(await repository.getOutfit('u1', 'o1'), isNull);
      expect((await repository.listOutfits('u1')).map((e) => e.id), ['o2']);
    });

    test('deleting an outfit keeps the real garments', () async {
      await repository.createOutfit(savedOutfit('o1', base, owner: 'u1'));
      await repository.deleteOutfit('u1', 'o1');
      final garments = await wardrobe.listItems('u1');
      expect(garments.map((e) => e.id), containsAll(base));
    });

    test('favourites can be added and removed without deleting', () async {
      await repository.createOutfit(savedOutfit('o1', base, owner: 'u1'));
      final fav = await repository.setFavorite('u1', 'o1', isFavorite: true);
      expect(fav.isFavorite, isTrue);
      expect((await repository.listFavorites('u1')).map((e) => e.id), ['o1']);
      await repository.setFavorite('u1', 'o1', isFavorite: false);
      expect(await repository.listFavorites('u1'), isEmpty);
      expect(await repository.getOutfit('u1', 'o1'), isNotNull);
      await expectLater(
        repository.setFavorite('u1', 'missing', isFavorite: true),
        throwsA(isA<SavedOutfitNotFoundException>()),
      );
    });

    test('the same garments in any order cannot be saved twice', () async {
      await repository.createOutfit(savedOutfit('o1', base, owner: 'u1'));
      await expectLater(
        repository.createOutfit(
            savedOutfit('o2', ['shoe1', 'top1', 'bottom1'], owner: 'u1')),
        throwsA(isA<DuplicateOutfitException>()
            .having((e) => e.existing.id, 'existing', 'o1')),
      );
      final duplicate = await repository
          .findDuplicateOutfit('u1', ['shoe1', 'bottom1', 'top1']);
      expect(duplicate?.id, 'o1');
      expect(
          await repository.findDuplicateOutfit('u1', base,
              excludeOutfitId: 'o1'),
          isNull);
    });

    test('concurrent saves of one outfit create exactly one record',
        skip: concurrencyIsModelled
            ? false
            : 'Verified on the Firestore emulator (firestore-tests/)',
        () async {
      final results = await Future.wait([
        repository
            .createOutfit(savedOutfit('a', base, owner: 'u1'))
            .then<Object>((value) => value, onError: (Object e) => e),
        repository
            .createOutfit(
                savedOutfit('b', ['shoe1', 'bottom1', 'top1'], owner: 'u1'))
            .then<Object>((value) => value, onError: (Object e) => e),
      ]);
      expect(results.whereType<SavedOutfit>(), hasLength(1));
      expect(results.whereType<DuplicateOutfitException>(), hasLength(1));
      expect(await repository.listOutfits('u1'), hasLength(1));
    });

    test('editing into another outfit\'s garments is a duplicate', () async {
      await repository.createOutfit(savedOutfit('o1', base, owner: 'u1'));
      final second = await repository
          .createOutfit(savedOutfit('o2', ['dress1', 'shoe1'], owner: 'u1'));
      await expectLater(
        repository.updateOutfit(second.copyWith(
          clothingItemIds: ['bottom1', 'top1', 'shoe1'],
          updatedAt: testNow.add(const Duration(minutes: 1)),
        )),
        throwsA(isA<DuplicateOutfitException>()),
      );
      expect((await repository.getOutfit('u1', 'o2'))!.clothingItemIds,
          ['dress1', 'shoe1']);
    });

    test('garments of another user or unknown garments are rejected', () async {
      await wardrobe
          .saveItem(garment('only-u2', ClothingCategory.tops, owner: 'u2'));
      await expectLater(
        repository.createOutfit(
            savedOutfit('o1', ['only-u2', 'bottom1', 'shoe1'], owner: 'u1')),
        throwsA(isA<ForeignGarmentException>()),
      );
      await expectLater(
        repository.createOutfit(
            savedOutfit('o2', ['ghost', 'bottom1', 'shoe1'], owner: 'u1')),
        throwsA(isA<ForeignGarmentException>()),
      );
    });

    test('users never see each other\'s outfits', () async {
      await repository.createOutfit(savedOutfit('o1', base, owner: 'u1'));
      await repository.createOutfit(savedOutfit('o9', base, owner: 'u2'));
      expect((await repository.listOutfits('u1')).map((e) => e.id), ['o1']);
      expect((await repository.listOutfits('u2')).map((e) => e.id), ['o9']);
      expect(await repository.getOutfit('u2', 'o1'), isNull);
      await repository.deleteOutfit('u2', 'o1');
      expect(await repository.getOutfit('u1', 'o1'), isNotNull);
    });

    test('a deleted garment does not break the saved outfit', () async {
      await repository.createOutfit(savedOutfit('o1', base, owner: 'u1'));
      await wardrobe.deleteItem('u1', 'top1');
      final outfit = (await repository.getOutfit('u1', 'o1'))!;
      expect(outfit.clothingItemIds, base);
      // Renaming / favouriting still works with the missing piece.
      final renamed = await repository.updateOutfit(outfit.copyWith(
          name: 'Eksik parçalı',
          updatedAt: testNow.add(const Duration(minutes: 1))));
      expect(renamed.name, 'Eksik parçalı');
      final favourite =
          await repository.setFavorite('u1', 'o1', isFavorite: true);
      // Changing garments while keeping the missing one is rejected.
      await expectLater(
        repository.updateOutfit(favourite.copyWith(
          clothingItemIds: ['top1', 'bottom1', 'shoe1', 'coat1'],
          updatedAt: testNow.add(const Duration(minutes: 2)),
        )),
        throwsA(isA<ForeignGarmentException>()),
      );
    });

    test('an update from an outdated copy is rejected (revision)', () async {
      final created =
          await repository.createOutfit(savedOutfit('o1', base, owner: 'u1'));
      expect(created.revision, 0);
      // "Device B" favourites the outfit: revision 0 -> 1.
      final onDeviceB =
          await repository.setFavorite('u1', 'o1', isFavorite: true);
      expect(onDeviceB.revision, 1);
      // "Device A" still holds revision 0 and renames it.
      await expectLater(
        repository.updateOutfit(created.copyWith(
            name: 'Eski kopya',
            updatedAt: testNow.add(const Duration(minutes: 1)))),
        throwsA(isA<SavedOutfitConflictException>()
            .having((e) => e.current.isFavorite, 'current favourite', isTrue)
            .having((e) => e.current.revision, 'current revision', 1)),
      );
      final stored = (await repository.getOutfit('u1', 'o1'))!;
      expect(stored.name, 'Kombin');
      expect(stored.isFavorite, isTrue);

      // Re-applying on the latest copy works and bumps the revision.
      final renamed = await repository.updateOutfit(stored.copyWith(
          name: 'Güncel', updatedAt: testNow.add(const Duration(minutes: 2))));
      expect(renamed.revision, 2);
      expect(renamed.isFavorite, isTrue);
    });

    test('updating a missing outfit fails clearly', () async {
      await expectLater(
        repository.updateOutfit(savedOutfit('nope', base, owner: 'u1')),
        throwsA(isA<SavedOutfitNotFoundException>()),
      );
    });
  });
}

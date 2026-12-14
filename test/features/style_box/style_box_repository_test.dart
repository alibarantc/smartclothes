import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/repositories/firestore_style_box_repository.dart';
import 'package:smartclothes/features/style_box/repositories/local_style_box_repository.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/firestore_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

import 'style_box_fakes.dart';

typedef Setup = Future<(StyleBoxRepository, WardrobeRepository)> Function();

void main() {
  runContract('LocalStyleBoxRepository', () async {
    SharedPreferences.setMockInitialValues({});
    return (const LocalStyleBoxRepository(), const LocalWardrobeRepository());
  });
  runContract('FirestoreStyleBoxRepository', () async {
    final firestore = FakeFirebaseFirestore();
    return (
      FirestoreStyleBoxRepository(firestore: firestore),
      FirestoreWardrobeRepository(firestore: firestore),
    );
  });

  test('corrupt local data reads as empty, not as an error', () async {
    SharedPreferences.setMockInitialValues(
        {LocalStyleBoxRepository.storageKey('demo'): '{not json'});
    final data = await const LocalStyleBoxRepository().load('demo');
    expect(data.wishlist, isEmpty);
    expect(data.feedback, isEmpty);
  });

  test('storage failures surface as errors', () async {
    const repository = FirestoreStyleBoxRepository(firestore: null);
    await expectLater(repository.load('demo'), throwsA(isA<StateError>()));
  });
}

void runContract(String name, Setup setup) {
  group(name, () {
    late StyleBoxRepository repository;
    late WardrobeRepository wardrobe;

    setUp(() async {
      (repository, wardrobe) = await setup();
      for (final garment in [
        ...fullWardrobe(),
        ...fullWardrobe(owner: 'bob')
      ]) {
        await wardrobe.saveItem(garment);
      }
    });

    test('add and remove; a second add keeps one entry', () async {
      final first =
          await repository.addToWishlist('demo', 'top-white-basic-tee');
      final second =
          await repository.addToWishlist('demo', 'top-white-basic-tee');
      expect(second.createdAt, first.createdAt);
      var data = await repository.load('demo');
      expect(data.wishlist.keys, ['top-white-basic-tee']);
      await repository.removeFromWishlist('demo', 'top-white-basic-tee');
      await repository.removeFromWishlist('demo', 'top-white-basic-tee');
      data = await repository.load('demo');
      expect(data.wishlist, isEmpty);
    });

    test('hide and restore; hiding removes it from the wishlist', () async {
      await repository.addToWishlist('demo', 'acc-belt');
      await repository.setFeedback(
          'demo', 'acc-belt', StyleBoxFeedbackType.notInterested);
      var data = await repository.load('demo');
      expect(data.wishlist, isEmpty);
      expect(data.idsWith(StyleBoxFeedbackType.notInterested), {'acc-belt'});
      await repository.clearFeedback('demo', 'acc-belt');
      data = await repository.load('demo');
      expect(data.feedback, isEmpty);
    });

    test('"already owned" links only the owner\'s existing garment', () async {
      final entry = await repository.setFeedback(
          'demo', 'top-white-basic-tee', StyleBoxFeedbackType.alreadyOwned,
          linkedClothingItemId: 't1');
      expect(entry.linkedClothingItemId, 't1');
      await expectLater(
        repository.setFeedback(
            'demo', 'acc-bag', StyleBoxFeedbackType.alreadyOwned,
            linkedClothingItemId: 'ghost'),
        throwsA(isA<StyleBoxValidationException>()),
      );
      await expectLater(
        repository.setFeedback(
            'demo', 'acc-bag', StyleBoxFeedbackType.notInterested,
            linkedClothingItemId: 't1'),
        throwsA(isA<StyleBoxValidationException>()),
      );
      expect((await repository.load('demo')).feedback.keys,
          ['top-white-basic-tee']);
    });

    test('unknown templates are rejected', () async {
      await expectLater(repository.addToWishlist('demo', 'buy-this-now'),
          throwsA(isA<StyleBoxValidationException>()));
      await expectLater(
          repository.setFeedback(
              'demo', 'nope', StyleBoxFeedbackType.notInterested),
          throwsA(isA<StyleBoxValidationException>()));
    });

    test('accounts are isolated', () async {
      await repository.addToWishlist('demo', 'shoe-loafer');
      await repository.setFeedback(
          'demo', 'acc-scarf', StyleBoxFeedbackType.notInterested);
      final other = await repository.load('bob');
      expect(other.wishlist, isEmpty);
      expect(other.feedback, isEmpty);
    });
  });
}

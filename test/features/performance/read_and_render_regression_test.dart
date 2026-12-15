// Commit #21 performance fixes: fewer wardrobe reads, no repeated ranking on
// rebuilds, thumbnail-sized photo decoding — without losing freshness after
// edits or account isolation.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/outfits/services/recommendation_memo.dart';
import 'package:smartclothes/features/outfits/services/usage_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

import '../../perf/perf_support.dart';

/// Holds every read open until [release].
class _HeldRepository implements WardrobeRepository {
  _HeldRepository(this.inner);

  final WardrobeRepository inner;
  Completer<void> gate = Completer<void>();
  int listCalls = 0;

  void release() {
    gate.complete();
    gate = Completer<void>();
  }

  @override
  Future<List<ClothingItem>> listItems(String ownerId) async {
    listCalls++;
    final items = await inner.listItems(ownerId);
    await gate.future;
    return items;
  }

  @override
  Future<void> saveItem(ClothingItem item) => inner.saveItem(item);

  @override
  Future<void> deleteItem(String ownerId, String itemId) =>
      inner.deleteItem(ownerId, itemId);
}

class _CountingImages implements WardrobeImageStore {
  int reads = 0;

  @override
  Future<Uint8List?> read({required String ownerId, required String itemId}) {
    reads++;
    return Future.value(Uint8List.fromList([1, 2, 3]));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GarmentPhotoCache.clear();
  });

  group('shared wardrobe reads', () {
    test('simultaneous reads of one wardrobe make one backend read', () async {
      await const LocalWardrobeRepository()
          .saveItem(syntheticWardrobe(3).first);
      final held = _HeldRepository(const LocalWardrobeRepository());
      final repository = CoalescingWardrobeRepository(held);
      final reads = [for (var i = 0; i < 5; i++) repository.listItems('demo')];
      await pumpEventQueue();
      held.release();
      final results = await Future.wait(reads);
      expect(held.listCalls, 1);
      expect(results.map((r) => r.length).toSet(), {1});
      // Each caller owns its list: changing one leaves the others intact.
      results.first.clear();
      expect(results[1], hasLength(1));
      expect(CoalescingWardrobeRepository.debugInFlightCount, 0);
    });

    test('a read after the shared one finished sees later edits', () async {
      final held = _HeldRepository(const LocalWardrobeRepository());
      final repository = CoalescingWardrobeRepository(held);
      final first = repository.listItems('demo');
      await pumpEventQueue();
      held.release();
      expect(await first, isEmpty);
      await const LocalWardrobeRepository()
          .saveItem(syntheticWardrobe(1).single);
      final second = repository.listItems('demo');
      await pumpEventQueue();
      held.release();
      expect(await second, hasLength(1));
      expect(held.listCalls, 2);
    });

    test('a save through the repository is never hidden by an older read',
        () async {
      final held = _HeldRepository(const LocalWardrobeRepository());
      final repository = CoalescingWardrobeRepository(held);
      final before = repository.listItems('demo');
      await pumpEventQueue();
      await repository.saveItem(syntheticWardrobe(1).single);
      final after = repository.listItems('demo');
      await pumpEventQueue();
      held.release();
      expect(await before, isEmpty);
      expect(await after, hasLength(1));
      expect(held.listCalls, 2);
    });

    test('different accounts never share a read', () async {
      await const LocalWardrobeRepository()
          .saveItem(syntheticWardrobe(1, owner: 'alice').single);
      final held = _HeldRepository(const LocalWardrobeRepository());
      final repository = CoalescingWardrobeRepository(held);
      final alice = repository.listItems('alice');
      final bob = repository.listItems('bob');
      await pumpEventQueue();
      held.release();
      expect(await alice, hasLength(1));
      expect(await bob, isEmpty);
      expect(held.listCalls, 2);
    });

    test('a failed read is reported to every caller and not kept', () async {
      final repository = CoalescingWardrobeRepository(
          _FailingOnce(const LocalWardrobeRepository()));
      final a = repository.listItems('demo');
      final b = repository.listItems('demo');
      await expectLater(a, throwsStateError);
      await expectLater(b, throwsStateError);
      expect(await repository.listItems('demo'), isEmpty);
    });
  });

  group('recommendation memo', () {
    final wardrobe = syntheticWardrobe(40);

    test('same inputs (also a fresh copy of the same data) reuse the result',
        () {
      final memo = RecommendationMemo();
      final first = memo.recommend(ownerId: 'demo', wardrobe: wardrobe);
      final again = memo.recommend(ownerId: 'demo', wardrobe: wardrobe);
      final reread = memo.recommend(
        ownerId: 'demo',
        wardrobe: [
          for (final item in wardrobe) ClothingItem.fromJson(item.toJson())
        ],
        personalization: const OutfitPersonalization(),
        weather: null,
      );
      expect(memo.computeCount, 1);
      expect(identical(first, again), isTrue);
      expect(identical(first, reread), isTrue);
    });

    test('any change recomputes and matches a fresh engine call', () {
      const engine = OutfitRecommendationService();
      final memo = RecommendationMemo();
      memo.recommend(ownerId: 'demo', wardrobe: wardrobe);
      final top = memo.recommend(ownerId: 'demo', wardrobe: wardrobe).first;
      final edited = [
        for (final item in wardrobe)
          item.id == top.items.first.id
              ? item.copyWith(laundryStatus: LaundryStatus.dirty)
              : item,
      ];
      final usage = WearUsageContext(
        today: DateTime(2026, 12, 1),
        lastWornDayByFingerprint: const {},
        wearsLast7DaysByItem: {top.items.last.id: 3},
        hasHistory: true,
      );
      final cases = <List<Object?>>[
        ['edit', edited, null, null, null],
        ['season', wardrobe, ClothingSeason.winter, null, null],
        ['weather', wardrobe, null, const WeatherContext(temperature: 2), null],
        ['usage', wardrobe, null, null, usage],
      ];
      var expected = 1;
      for (final c in cases) {
        final list = c[1]! as List<ClothingItem>;
        final season = c[2] as ClothingSeason?;
        final weather = c[3] as WeatherContext?;
        final usageContext = c[4] as WearUsageContext?;
        final result = memo.recommend(
            ownerId: 'demo',
            wardrobe: list,
            season: season,
            weather: weather,
            usage: usageContext);
        expected++;
        expect(memo.computeCount, expected, reason: '${c[0]}');
        final fresh = engine.recommend(
            ownerId: 'demo',
            wardrobe: list,
            season: season,
            weather: weather,
            usage: usageContext);
        expect(result.map((o) => '${o.id}:${o.score}'),
            fresh.map((o) => '${o.id}:${o.score}'),
            reason: '${c[0]}');
      }
      // The edited garment is no longer suggested.
      expect(
          memo
              .recommend(ownerId: 'demo', wardrobe: edited)
              .expand((o) => o.items)
              .any((i) => i.id == top.items.first.id),
          isFalse);
    });

    test('another owner never gets the cached result', () {
      final memo = RecommendationMemo();
      final mine = memo.recommend(ownerId: 'demo', wardrobe: wardrobe);
      expect(mine, isNotEmpty);
      expect(memo.recommend(ownerId: 'other', wardrobe: wardrobe), isEmpty);
      expect(memo.computeCount, 2);
    });
  });

  group('garment photos', () {
    test('decoded at thumbnail size, not camera resolution', () {
      final provider = thumbnailProvider(MemoryImage(Uint8List(1)),
          boxWidth: 56, boxHeight: 56, devicePixelRatio: 3);
      expect(provider, isA<ResizeImage>());
      final resize = provider as ResizeImage;
      expect(resize.width, 336);
      expect(resize.height, 336);
      expect(resize.policy, ResizeImagePolicy.fit);
      expect(resize.allowUpscaling, isFalse);
    });

    test('cover keeps enough pixels for 4:3 and 16:9 photos', () async {
      // A box is filled by the photo's shorter side; with a 2× longest-side
      // budget that side stays ≥ the box for aspect ratios up to 2:1.
      for (final (w, h) in [(4032, 3024), (3024, 4032), (1920, 1080)]) {
        const box = 100.0;
        final provider = thumbnailProvider(MemoryImage(Uint8List(1)),
            boxWidth: box, boxHeight: box, devicePixelRatio: 1) as ResizeImage;
        final scale = provider.width! / (w > h ? w : h);
        final shorter = (w < h ? w : h) * scale;
        expect(shorter, greaterThanOrEqualTo(box), reason: '${w}x$h');
      }
    });

    test('switching accounts drops the previous account\'s photos', () async {
      final images = _CountingImages();
      final alice = syntheticWardrobe(3, owner: 'alice');
      for (final item in alice) {
        await GarmentPhotoCache.load(images, item);
      }
      expect(GarmentPhotoCache.debugLength, 3);
      await GarmentPhotoCache.load(images, alice.first);
      expect(images.reads, 3); // served from memory
      await GarmentPhotoCache.load(
          images, syntheticWardrobe(1, owner: 'bob').single);
      expect(GarmentPhotoCache.debugLength, 1);
      await GarmentPhotoCache.load(images, alice.first);
      expect(images.reads, 5); // alice's photo was not kept
    });
  });
}

class _FailingOnce implements WardrobeRepository {
  _FailingOnce(this.inner);

  final WardrobeRepository inner;
  bool failed = false;

  @override
  Future<List<ClothingItem>> listItems(String ownerId) async {
    await Future<void>.delayed(Duration.zero);
    if (!failed) {
      failed = true;
      throw StateError('offline');
    }
    return inner.listItems(ownerId);
  }

  @override
  Future<void> saveItem(ClothingItem item) => inner.saveItem(item);

  @override
  Future<void> deleteItem(String ownerId, String itemId) =>
      inner.deleteItem(ownerId, itemId);
}

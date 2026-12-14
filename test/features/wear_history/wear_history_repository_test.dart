import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/firestore_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wear_history/repositories/firestore_wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/repositories/local_wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';

import '../saved_outfits/saved_outfit_fakes.dart';
import 'wear_fakes.dart';

typedef Setup = Future<(WearHistoryRepository, WardrobeRepository)> Function();

/// The same contract runs against the local (demo) and Firestore
/// implementations. fake_cloud_firestore checks behaviour only; the rules,
/// real transaction isolation and concurrent duplicates are verified in the
/// Firestore emulator (firestore-tests/).
void main() {
  runContract('LocalWearHistoryRepository', () async {
    SharedPreferences.setMockInitialValues({});
    return (
      const LocalWearHistoryRepository(),
      const LocalWardrobeRepository()
    );
  });

  runContract('FirestoreWearHistoryRepository', () async {
    final firestore = FakeFirebaseFirestore();
    return (
      FirestoreWearHistoryRepository(firestore: firestore),
      FirestoreWardrobeRepository(firestore: firestore),
    );
  });

  group('FirestoreWearHistoryRepository storage', () {
    test('writes entry, day key and garment counters', () async {
      final firestore = FakeFirebaseFirestore();
      final wardrobe = FirestoreWardrobeRepository(firestore: firestore);
      final repository = FirestoreWearHistoryRepository(firestore: firestore);
      for (final item in basicWardrobe('u1')) {
        await wardrobe.saveItem(item);
      }
      final items = await wardrobe.listItems('u1');
      final outfit = items
          .where((item) => ['top1', 'bottom1', 'shoe1'].contains(item.id))
          .toList();
      final entry = wearEntry('w1', outfit, owner: 'u1', dirty: {'top1'});
      await repository.recordWear(entry, requireClean: true);

      final stored = await firestore.doc('users/u1/wearHistory/w1').get();
      expect(stored.data()!['fingerprint'], 'bottom1.shoe1.top1');
      final key =
          await firestore.doc('users/u1/wearKeys/${entry.dedupeKey}').get();
      expect(key.data(), {'entryId': 'w1'});
      final top = await firestore.doc('users/u1/wardrobeItems/top1').get();
      expect(top.data()!['wearCount'], 1);
      expect(top.data()!['laundryStatus'], 'dirty');
      expect(top.data()!['laundryMutationId'], 'w1');
      expect(top.data()!['lastWearEntryId'], 'w1');

      await repository.deleteWearEntry('u1', 'w1');
      expect(
          (await firestore.doc('users/u1/wearKeys/${entry.dedupeKey}').get())
              .exists,
          isFalse);
    });
  });
}

void runContract(String name, Setup setup) {
  group(name, () {
    late WearHistoryRepository repository;
    late WardrobeRepository wardrobe;

    Future<Map<String, ClothingItem>> garments([String owner = 'demo']) async =>
        {for (final item in await wardrobe.listItems(owner)) item.id: item};

    Future<List<ClothingItem>> pick(List<String> ids,
        [String owner = 'demo']) async {
      final all = await garments(owner);
      return [for (final id in ids) all[id]!];
    }

    setUp(() async {
      (repository, wardrobe) = await setup();
      for (final item in basicWardrobe()) {
        await wardrobe.saveItem(item);
      }
    });

    test('records an outfit: history, counters and selected laundry', () async {
      final outfit = await pick(['top1', 'bottom1', 'shoe1']);
      final entry = wearEntry('w1', outfit, dirty: {'top1', 'bottom1'});
      final result = await repository.recordWear(entry, requireClean: true);
      expect(result.alreadyRecorded, isFalse);
      expect(await repository.getWearEntry('demo', 'w1'), entry);

      final after = await garments();
      expect(after['top1']!.laundryStatus, LaundryStatus.dirty);
      expect(after['bottom1']!.laundryStatus, LaundryStatus.dirty);
      // Not selected: stays clean.
      expect(after['shoe1']!.laundryStatus, LaundryStatus.clean);
      for (final id in ['top1', 'bottom1', 'shoe1']) {
        expect(after[id]!.wearCount, 1);
        expect(after[id]!.lastWearEntryId, 'w1');
        expect(after[id]!.lastWornAt, entry.wornAt);
      }
      expect(after['top1']!.laundryMutationId, 'w1');
      expect(after['shoe1']!.laundryMutationId, isNull);
      // Garments not in the record are untouched.
      expect(after['coat1']!.wearCount, 0);
      expect(await repository.countWearEntries('demo'), 1);
    });

    test('records a single garment', () async {
      final coat = await pick(['coat1']);
      await repository.recordWear(wearEntry('w1', coat), requireClean: true);
      expect((await garments())['coat1']!.wearCount, 1);
      expect((await garments())['coat1']!.laundryStatus, LaundryStatus.clean);
    });

    test('a dirty garment blocks today; nothing is written', () async {
      final outfit = await pick(['top1', 'bottom1', 'shoe1']);
      await wardrobe
          .saveItem(outfit.first.copyWith(laundryStatus: LaundryStatus.dirty));
      await expectLater(
        repository.recordWear(wearEntry('w1', outfit), requireClean: true),
        throwsA(isA<WearBlockedException>()
            .having((e) => e.reason, 'reason', WearBlockReason.dirty)),
      );
      expect(await repository.getWearEntry('demo', 'w1'), isNull);
      expect((await garments())['bottom1']!.wearCount, 0);
      expect(await repository.countWearEntries('demo'), 0);
    });

    test('a past-dated record ignores current dirt and keeps laundry',
        () async {
      final outfit = await pick(['top1', 'bottom1', 'shoe1']);
      await wardrobe
          .saveItem(outfit.first.copyWith(laundryStatus: LaundryStatus.dirty));
      final entry = wearEntry('w1', outfit,
          day: DateTime(2026, 12, 10), dirty: {'bottom1'});
      await repository.recordWear(entry, requireClean: false);
      final after = await garments();
      expect(after['top1']!.laundryStatus, LaundryStatus.dirty);
      expect(after['bottom1']!.laundryStatus, LaundryStatus.clean);
      expect(after['bottom1']!.wearCount, 1);
    });

    test('a missing garment is rejected', () async {
      final outfit = await pick(['top1', 'bottom1', 'shoe1']);
      await wardrobe.deleteItem('demo', 'shoe1');
      await expectLater(
        repository.recordWear(wearEntry('w1', outfit), requireClean: true),
        throwsA(isA<WearBlockedException>()
            .having((e) => e.reason, 'reason', WearBlockReason.missing)),
      );
      expect((await garments())['top1']!.wearCount, 0);
    });

    test('same garments the same day: once, regardless of order', () async {
      final outfit = await pick(['top1', 'bottom1', 'shoe1']);
      await repository.recordWear(wearEntry('w1', outfit), requireClean: false);
      await expectLater(
        repository.recordWear(wearEntry('w2', outfit.reversed.toList()),
            requireClean: false),
        throwsA(isA<DuplicateWearException>()
            .having((e) => e.existing?.id, 'existing', 'w1')),
      );
      // A different outfit the same day is fine…
      await repository.recordWear(
          wearEntry('w3', await pick(['dress1', 'shoe1'])),
          requireClean: false);
      // …and the same outfit on another day too.
      await repository.recordWear(
          wearEntry('w4', outfit, day: DateTime(2026, 12, 12)),
          requireClean: false);
      expect(await repository.countWearEntries('demo'), 3);
      expect((await garments())['shoe1']!.wearCount, 3);
    });

    test('retrying the same record is idempotent', () async {
      final outfit = await pick(['top1', 'bottom1', 'shoe1']);
      final entry = wearEntry('w1', outfit, dirty: {'top1'});
      await repository.recordWear(entry, requireClean: true);
      final again = await repository.recordWear(entry, requireClean: true);
      expect(again.alreadyRecorded, isTrue);
      expect((await garments())['top1']!.wearCount, 1);
      expect(await repository.countWearEntries('demo'), 1);
    });

    test('undo removes the record and reverts only its own laundry', () async {
      final outfit = await pick(['top1', 'bottom1', 'shoe1']);
      final entry = wearEntry('w1', outfit, dirty: {'top1', 'bottom1'});
      await repository.recordWear(entry, requireClean: true);

      // Later (e.g. another device): top1 washed, then worn dirty by hand.
      var top = (await garments())['top1']!;
      await wardrobe.saveItem(top.copyWith(laundryStatus: LaundryStatus.clean));
      top = (await garments())['top1']!;
      await wardrobe.saveItem(top.copyWith(laundryStatus: LaundryStatus.dirty));

      final undone = await repository.undoWear('demo', 'w1');
      expect(undone.wasPresent, isTrue);
      expect(undone.restoredCleanIds, ['bottom1']);
      final after = await garments();
      expect(after['top1']!.laundryStatus, LaundryStatus.dirty);
      expect(after['bottom1']!.laundryStatus, LaundryStatus.clean);
      for (final id in ['top1', 'bottom1', 'shoe1']) {
        expect(after[id]!.wearCount, 0);
        expect(after[id]!.lastWornAt, isNull);
      }
      expect(await repository.getWearEntry('demo', 'w1'), isNull);
      expect(await repository.countWearEntries('demo'), 0);

      // A second undo (double tap / retry) changes nothing.
      final repeat = await repository.undoWear('demo', 'w1');
      expect(repeat.wasPresent, isFalse);
      expect((await garments())['shoe1']!.wearCount, 0);

      // The garments can be recorded again the same day.
      await repository.recordWear(
          wearEntry('w2', await pick(['shoe1', 'coat1'])),
          requireClean: false);
    });

    test('delete keeps laundry; counters and last date follow', () async {
      final outfit = await pick(['top1', 'bottom1', 'shoe1']);
      final older = wearEntry('w0', outfit, day: DateTime(2026, 12, 1));
      await repository.recordWear(older, requireClean: false);
      final today = wearEntry('w1', await pick(['top1', 'bottom1', 'shoe1']),
          dirty: {'top1'});
      await repository.recordWear(today, requireClean: true);

      await repository.deleteWearEntry('demo', 'w1');
      final after = await garments();
      expect(after['top1']!.laundryStatus, LaundryStatus.dirty);
      expect(after['top1']!.wearCount, 1);
      expect(after['top1']!.lastWornAt, older.wornAt);
      expect(await repository.getWearEntry('demo', 'w1'), isNull);
      // Garments and other records stay.
      expect(after.length, basicWardrobe().length);
      expect(await repository.getWearEntry('demo', 'w0'), isNotNull);
    });

    test('history survives a deleted garment', () async {
      final outfit = await pick(['top1', 'bottom1', 'shoe1']);
      await repository.recordWear(wearEntry('w1', outfit), requireClean: false);
      await wardrobe.deleteItem('demo', 'shoe1');
      final entry = await repository.getWearEntry('demo', 'w1');
      expect(entry!.garmentSnapshots.map((s) => s.name), contains('Siyah bot'));
      await repository.deleteWearEntry('demo', 'w1');
      expect((await garments())['top1']!.wearCount, 0);
    });

    test('notes can be edited, nothing else', () async {
      final outfit = await pick(['top1', 'bottom1', 'shoe1']);
      final entry = wearEntry('w1', outfit);
      await repository.recordWear(entry, requireClean: false);
      final edited = await repository.updateWearNotes('demo', 'w1', ' Düğün ');
      expect(edited.notes, 'Düğün');
      expect(edited.clothingItemIds, entry.clothingItemIds);
      expect(edited.localDate, entry.localDate);
      expect(
          (await repository.updateWearNotes('demo', 'w1', '')).notes, isNull);
      await expectLater(repository.updateWearNotes('demo', 'nope', 'x'),
          throwsA(isA<WearEntryNotFoundException>()));
    });

    test('lists newest first with pages, by date, garment and outfit',
        () async {
      for (var day = 1; day <= 5; day++) {
        await repository.recordWear(
          wearEntry('w$day', await pick(['top1', 'bottom1', 'shoe1']),
              day: DateTime(2026, 12, day), outfitId: day.isEven ? 'o2' : null),
          requireClean: false,
        );
      }
      await repository.recordWear(
          wearEntry('wc', await pick(['coat1']), day: DateTime(2026, 12, 3)),
          requireClean: false);

      final first = await repository.listWearHistory('demo', limit: 4);
      expect(first.entries.map((e) => e.id), ['w5', 'w4', 'wc', 'w3']);
      expect(first.next, isNotNull);
      final second =
          await repository.listWearHistory('demo', limit: 4, after: first.next);
      expect(second.entries.map((e) => e.id), ['w2', 'w1']);
      expect(second.next, isNull);

      final range = await repository.getWearHistoryByDate('demo',
          fromLocalDate: '2026-12-02', toLocalDate: '2026-12-03');
      expect(range.map((e) => e.id).toSet(), {'w2', 'w3', 'wc'});

      final coat = await repository.getWearHistoryByGarment('demo', 'coat1');
      expect(coat.map((e) => e.id), ['wc']);
      final outfits = await repository.getWearHistoryByOutfit('demo', 'o2');
      expect(outfits.map((e) => e.id), ['w4', 'w2']);
    });

    test('last worn date survives 50+ newer records of a sibling garment',
        () async {
      // Regression: removal used to look at the 50 newest records of *any*
      // garment of the outfit, so a rarely worn pair of jeans lost its
      // previous date when its shoes were worn often.
      final jeansDay = DateTime(2026, 9, 1);
      await repository.recordWear(
          wearEntry('jeans-old', await pick(['top2', 'bottom1', 'shoe1']),
              day: jeansDay),
          requireClean: false);
      for (var i = 0; i < 60; i++) {
        final day = DateTime(2026, 10, 1).add(Duration(days: i));
        await repository.recordWear(
            wearEntry('shoe-$i', await pick(['dress1', 'shoe1']), day: day),
            requireClean: false);
      }
      final latest = wearEntry(
          'jeans-new', await pick(['top1', 'bottom1', 'shoe1']),
          day: DateTime(2026, 12, 12));
      await repository.recordWear(latest, requireClean: false);
      expect((await garments())['bottom1']!.wearCount, 2);

      await repository.deleteWearEntry('demo', 'jeans-new');
      final after = await garments();
      expect(after['bottom1']!.wearCount, 1);
      expect(
          after['bottom1']!.lastWornAt,
          wearEntry('x', await pick(['top2', 'bottom1']), day: jeansDay)
              .wornAt);
      expect(after['shoe1']!.lastWornAt,
          DateTime(2026, 11, 29, 12).toUtc()); // shoe-59
      expect(after['top1']!.lastWornAt, isNull);
      expect(after['top1']!.wearCount, 0);
    });

    test('garment and outfit filters page without gaps or repeats', () async {
      for (var i = 0; i < 25; i++) {
        final day = DateTime(2026, 11, 1).add(Duration(days: i));
        await repository.recordWear(
          wearEntry('g$i', await pick(['top1', 'bottom1', 'shoe1']),
              day: day, outfitId: i.isEven ? 'o-even' : null),
          requireClean: false,
        );
        // Same day, same timestamp, other outfit: exercises the id tie-break.
        await repository.recordWear(
            wearEntry('h$i', await pick(['dress1', 'shoe1']), day: day),
            requireClean: false);
      }
      Future<List<String>> all({String? garment, String? outfit}) async {
        final ids = <String>[];
        WearPageCursor? cursor;
        do {
          final page = await repository.listWearHistory('demo',
              limit: 4,
              after: cursor,
              clothingItemId: garment,
              outfitId: outfit);
          ids.addAll(page.entries.map((e) => e.id));
          cursor = page.next;
        } while (cursor != null);
        return ids;
      }

      final jeans = await all(garment: 'bottom1');
      expect(jeans.length, 25);
      expect(jeans.toSet().length, 25);
      expect(jeans.first, 'g24');
      final shoes = await all(garment: 'shoe1');
      expect(shoes.length, 50);
      expect(shoes.toSet().length, 50);
      expect(shoes.take(2), ['h24', 'g24']);
      final even = await all(outfit: 'o-even');
      expect(even, [for (var i = 24; i >= 0; i -= 2) 'g$i']);
    });

    test('accounts are isolated', () async {
      for (final item in basicWardrobe('other')) {
        await wardrobe.saveItem(item);
      }
      await repository.recordWear(
          wearEntry('w1', await pick(['top1', 'bottom1', 'shoe1'])),
          requireClean: false);
      expect((await repository.listWearHistory('other')).entries, isEmpty);
      expect(await repository.getWearEntry('other', 'w1'), isNull);
      expect(await repository.countWearEntries('other'), 0);
      expect((await garments('other'))['top1']!.wearCount, 0);
      // A garment that only exists in another account cannot be recorded.
      await wardrobe.saveItem(
          garment('otheronly', ClothingCategory.tops, owner: 'other'));
      final foreign = [
        (await garments('other'))['otheronly']!,
        (await garments())['shoe1']!,
      ];
      await expectLater(
        repository.recordWear(wearEntry('w2', foreign), requireClean: false),
        throwsA(isA<WearBlockedException>()),
      );
      expect((await garments())['shoe1']!.wearCount, 1);
    });
  });
}

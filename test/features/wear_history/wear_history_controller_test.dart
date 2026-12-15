import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/repositories/local_wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';

import '../saved_outfits/saved_outfit_fakes.dart';
import 'wear_fakes.dart';

/// Delegates to the local repository; can hold a record write open and
/// counts calls.
class GatedWearRepository implements WearHistoryRepository {
  final LocalWearHistoryRepository inner =
      LocalWearHistoryRepository(clock: () => wearNow);
  Completer<void>? gate;
  int recordCalls = 0;
  int rangeCalls = 0;

  @override
  Future<RecordWearResult> recordWear(WearHistoryEntry entry,
      {required bool requireClean}) async {
    recordCalls++;
    await gate?.future;
    return inner.recordWear(entry, requireClean: requireClean);
  }

  @override
  Future<List<WearHistoryEntry>> getWearHistoryByDate(String ownerId,
      {required String fromLocalDate, required String toLocalDate}) {
    rangeCalls++;
    return inner.getWearHistoryByDate(ownerId,
        fromLocalDate: fromLocalDate, toLocalDate: toLocalDate);
  }

  @override
  Future<int> countWearEntries(String ownerId) =>
      inner.countWearEntries(ownerId);
  @override
  Future<RemoveWearResult> deleteWearEntry(String o, String id) =>
      inner.deleteWearEntry(o, id);
  @override
  Future<WearHistoryEntry?> getWearEntry(String o, String id) =>
      inner.getWearEntry(o, id);
  @override
  Future<List<WearHistoryEntry>> getWearHistoryByGarment(String o, String id,
          {int limit = 20}) =>
      inner.getWearHistoryByGarment(o, id, limit: limit);
  @override
  Future<List<WearHistoryEntry>> getWearHistoryByOutfit(String o, String id,
          {int limit = 20}) =>
      inner.getWearHistoryByOutfit(o, id, limit: limit);
  @override
  Future<WearPage> listWearHistory(String o,
          {int limit = 20,
          WearPageCursor? after,
          String? clothingItemId,
          String? outfitId}) =>
      inner.listWearHistory(o,
          limit: limit,
          after: after,
          clothingItemId: clothingItemId,
          outfitId: outfitId);
  @override
  Future<RemoveWearResult> undoWear(String o, String id) =>
      inner.undoWear(o, id);
  @override
  Future<WearHistoryEntry> updateWearNotes(String o, String id, String? n) =>
      inner.updateWearNotes(o, id, n);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late GatedWearRepository repository;
  late WearHistoryController controller;

  WearDraft draftOf(List<String> ids, Map<String, ClothingItem> wardrobe) =>
      WearDraft(
        items: [for (final id in ids) wardrobe[id]!],
        outfitName: 'Ofis',
        source: WearSource.saved,
        outfitId: 'o1',
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await seedWardrobe(basicWardrobe());
    await seedWardrobe(basicWardrobe('other'));
    repository = GatedWearRepository();
    controller = WearHistoryController(
      repositoryResolver: () => repository,
      wardrobeResolver: () => const LocalWardrobeRepository(),
      clock: () => wearNow,
    );
  });

  tearDown(() => controller.dispose());

  test('loads a bounded window once per account', () async {
    await controller.initialize('demo');
    await controller.initialize('demo');
    expect(controller.isReady, isTrue);
    expect(repository.rangeCalls, 1);
    expect(controller.statistics.totalEntries, 0);
    expect(controller.usageContext, isNull); // no history yet
  });

  test('record → counters, laundry and statistics; garment listeners',
      () async {
    await controller.initialize('demo');
    final changed = <ClothingItem>[];
    controller.addGarmentListener(changed.addAll);
    final result = await controller.recordWear(
      draft: draftOf(['top1', 'bottom1', 'shoe1'], controller.wardrobeById!),
      entryId: 'w1',
      dirtyItemIds: {'top1'},
    );
    expect(result.entry.localDate, '2026-12-13');
    expect(controller.todaysEntries.single.id, 'w1');
    expect(controller.totalEntries, 1);
    expect(
        controller.wardrobeById!['top1']!.laundryStatus, LaundryStatus.dirty);
    expect(controller.statistics.garments['shoe1']!.wearCount, 1);
    expect(changed.map((i) => i.id).toSet(), {'top1', 'bottom1', 'shoe1'});
    expect(controller.usageContext, isNotNull);
  });

  test('double tap shares one write; duplicates are refused', () async {
    await controller.initialize('demo');
    final draft =
        draftOf(['top1', 'bottom1', 'shoe1'], controller.wardrobeById!);
    repository.gate = Completer<void>();
    final first = controller.recordWear(draft: draft, entryId: 'w1');
    final second = controller.recordWear(draft: draft, entryId: 'w2');
    expect(identical(first, second), isTrue);
    expect(
        controller.isRecording(WearHistoryEntry.dedupeKeyOf(
            '2026-12-13', ['top1', 'bottom1', 'shoe1'])),
        isTrue);
    repository.gate!.complete();
    await first;
    expect(repository.recordCalls, 1);

    await expectLater(
      controller.recordWear(
          draft:
              draftOf(['shoe1', 'top1', 'bottom1'], controller.wardrobeById!),
          entryId: 'w3'),
      throwsA(isA<DuplicateWearException>()),
    );
    expect(controller.totalEntries, 1);
  });

  test('undo restores laundry and statistics; delete keeps laundry', () async {
    await controller.initialize('demo');
    final wardrobe = controller.wardrobeById!;
    await controller.recordWear(
        draft: draftOf(['top1', 'bottom1', 'shoe1'], wardrobe),
        entryId: 'w1',
        dirtyItemIds: {'top1'});
    await controller.undoWear('w1');
    expect(controller.totalEntries, 0);
    expect(controller.todaysEntries, isEmpty);
    expect(
        controller.wardrobeById!['top1']!.laundryStatus, LaundryStatus.clean);
    expect(controller.statistics.garments['top1']!.wearCount, 0);

    await controller.recordWear(
        draft: draftOf(['top1', 'bottom1', 'shoe1'], controller.wardrobeById!),
        entryId: 'w2',
        dirtyItemIds: {'top1'});
    await controller.deleteEntry('w2');
    expect(
        controller.wardrobeById!['top1']!.laundryStatus, LaundryStatus.dirty);
    expect(controller.wardrobeById!['top1']!.wearCount, 0);
  });

  test('a future day is refused before any write', () async {
    await controller.initialize('demo');
    await expectLater(
      controller.recordWear(
          draft: draftOf(['top1', 'bottom1'], controller.wardrobeById!),
          entryId: 'w1',
          day: DateTime(2026, 12, 14)),
      throwsA(isA<WearValidationException>()),
    );
    expect(repository.recordCalls, 0);
  });

  test('switching accounts resets and ignores late results', () async {
    await controller.initialize('demo');
    final draft =
        draftOf(['top1', 'bottom1', 'shoe1'], controller.wardrobeById!);
    repository.gate = Completer<void>();
    final pending = controller.recordWear(draft: draft, entryId: 'w1');
    await controller.initialize('other');
    repository.gate!.complete();
    await pending;
    expect(controller.ownerId, 'other');
    expect(controller.totalEntries, 0);
    expect(controller.todaysEntries, isEmpty);
    expect(controller.wardrobeById!.values.every((i) => i.ownerId == 'other'),
        isTrue);
    await controller.initialize(null);
    expect(controller.status, WearHistoryStatus.unavailable);
  });

  test('error messages are Turkish and explain offline writes', () {
    expect(wearErrorMessage(const DuplicateWearException(null)),
        contains('zaten'));
    expect(wearErrorMessage(StateError('x')), contains('hiçbir değişiklik'));
  });

  // Commit #21: a retry or a double tap never leaves a partial or a second
  // record behind.
  test('a retry after the first write finished stores nothing twice',
      () async {
    await controller.initialize('demo');
    final draft =
        draftOf(['top1', 'bottom1', 'shoe1'], controller.wardrobeById!);
    final first = await controller.recordWear(
        draft: draft, entryId: 'w1', dirtyItemIds: {'top1'});
    expect(first.alreadyRecorded, isFalse);
    final retry = await controller.recordWear(
        draft: draftOf(['top1', 'bottom1', 'shoe1'], controller.wardrobeById!),
        entryId: 'w1',
        dirtyItemIds: {'top1'});
    expect(retry.alreadyRecorded, isTrue);
    expect(controller.totalEntries, 1);
    expect(controller.todaysEntries.map((e) => e.id), ['w1']);
    expect(controller.statistics.garments['top1']!.wearCount, 1);
    final stored = await repository.inner.listWearHistory('demo');
    expect(stored.entries.map((e) => e.id), ['w1']);
  });

  test('"Geri Al" tapped twice removes the record once', () async {
    await controller.initialize('demo');
    await controller.recordWear(
        draft: draftOf(['top1', 'bottom1', 'shoe1'], controller.wardrobeById!),
        entryId: 'w1',
        dirtyItemIds: {'top1'});
    final results = await Future.wait(
        [controller.undoWear('w1'), controller.undoWear('w1')]);
    expect(results.where((r) => r.wasPresent), hasLength(1));
    expect(controller.totalEntries, 0);
    expect(controller.todaysEntries, isEmpty);
    expect(
        controller.wardrobeById!['top1']!.laundryStatus, LaundryStatus.clean);
    expect(controller.wardrobeById!['top1']!.wearCount, 0);
    expect(controller.statistics.garments['top1']!.wearCount, 0);
    expect((await repository.inner.listWearHistory('demo')).entries, isEmpty);
    // The same day can be recorded again afterwards.
    await controller.recordWear(
        draft: draftOf(['top1', 'bottom1', 'shoe1'], controller.wardrobeById!),
        entryId: 'w2');
    expect(controller.totalEntries, 1);
  });
}

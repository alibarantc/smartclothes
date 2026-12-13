import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';

import '../saved_outfits/saved_outfit_fakes.dart';
import 'wear_fakes.dart';

void main() {
  final items = basicWardrobe();
  ClothingItem byId(String id) => items.firstWhere((item) => item.id == id);
  final outfit = [byId('top1'), byId('bottom1'), byId('shoe1')];

  group('WearHistoryEntry', () {
    test('round-trips through JSON with garment snapshots', () {
      final entry = wearEntry('w1', outfit,
          dirty: {'top1'}, notes: ' Toplantı ', outfitId: 'o1');
      final copy = WearHistoryEntry.fromJson(entry.toJson());
      expect(copy, entry);
      expect(copy.notes, 'Toplantı');
      expect(copy.clothingItemIds, ['top1', 'bottom1', 'shoe1']);
      expect(copy.garmentSnapshots.first.name, 'Beyaz gömlek');
      expect(copy.garmentSnapshots.first.category, ClothingCategory.tops);
      expect(copy.toJson()['fingerprint'], 'bottom1.shoe1.top1');
    });

    test('stores no image bytes and drops URL-like photo references', () {
      final withPhoto =
          outfit.first.copyWith(photoPath: 'users/demo/wardrobe/top1.jpg');
      final entry = wearEntry('w1', [withPhoto, ...outfit.skip(1)]);
      final json = entry.toJson();
      expect(json.toString(), isNot(contains('base64')));
      expect(entry.garmentSnapshots.first.photoReference,
          'users/demo/wardrobe/top1.jpg');

      final tampered = Map<String, dynamic>.from(json);
      tampered['garmentSnapshots'] = [
        {
          ...(json['garmentSnapshots'] as List).first as Map,
          'photoReference': 'https://x.test/a.jpg?token=secret',
        },
        ...(json['garmentSnapshots'] as List).skip(1),
      ];
      expect(
          WearHistoryEntry.fromJson(tampered)
              .garmentSnapshots
              .first
              .photoReference,
          isNull);
    });

    test('copyWith changes only notes and updatedAt', () {
      final entry = wearEntry('w1', outfit);
      final later = entry.updatedAt.add(const Duration(minutes: 1));
      final edited = entry.copyWith(notes: 'Yeni', updatedAt: later);
      expect(edited.notes, 'Yeni');
      expect(edited.updatedAt, later);
      expect(edited.clothingItemIds, entry.clothingItemIds);
      expect(edited.copyWith(clearNotes: true).notes, isNull);
    });

    test('dedupe key ignores garment order and depends on the day', () {
      final a = wearEntry('w1', outfit);
      final b = wearEntry('w2', outfit.reversed.toList());
      expect(a.dedupeKey, b.dedupeKey);
      final yesterday = wearEntry('w3', outfit,
          day: wearNow.subtract(const Duration(days: 1)));
      expect(yesterday.dedupeKey, isNot(a.dedupeKey));
    });

    test('rejects invalid records', () {
      expect(
          () => wearEntry('w1', [outfit.first], source: WearSource.saved)
              .validate(),
          throwsA(isA<WearValidationException>()));
      expect(() => wearEntry('w1', outfit, notes: 'x' * 501).validate(),
          throwsA(isA<WearValidationException>()));
      final json = wearEntry('w1', outfit).toJson();
      for (final broken in [
        {...json, 'localDate': '13.12.2026'},
        {
          ...json,
          'clothingItemIds': ['top1']
        },
        {...json, 'source': 'magic'},
        {...json, 'wornAt': 'yesterday'},
        {...json, 'timeZoneOffsetMinutes': 5000},
      ]) {
        expect(() => WearHistoryEntry.fromJson(broken), throwsFormatException,
            reason: broken.toString());
      }
    });

    test('dirty selection keeps only garments of the record', () {
      final entry = wearEntry('w1', outfit, dirty: {'top1', 'coat1'});
      expect(entry.dirtyItemIds, ['top1']);
    });
  });

  group('local dates and time zones', () {
    test('a record keeps the local day it was made on', () {
      final lateNight =
          wearEntry('w1', outfit, now: DateTime(2026, 12, 13, 23, 59));
      final afterMidnight =
          wearEntry('w2', outfit, now: DateTime(2026, 12, 14, 0, 1));
      expect(lateNight.localDate, '2026-12-13');
      expect(afterMidnight.localDate, '2026-12-14');
      expect(lateNight.dedupeKey, isNot(afterMidnight.dedupeKey));
      expect(lateNight.timeZoneOffsetMinutes,
          DateTime(2026, 12, 13, 23, 59).timeZoneOffset.inMinutes);
    });

    test('the stored local date survives a read in another zone', () {
      final entry = wearEntry('w1', outfit);
      final json = entry.toJson()..['timeZoneOffsetMinutes'] = 540;
      final read = WearHistoryEntry.fromJson(json);
      expect(read.localDate, entry.localDate);
      expect(read.timeZoneOffsetMinutes, 540);
    });

    test('future days are rejected', () {
      expect(
          () => wearEntry('w1', outfit,
              day: wearNow.add(const Duration(days: 1))),
          throwsA(isA<WearValidationException>()));
    });

    test('a past day is recorded at noon and never moves laundry', () {
      final entry =
          wearEntry('w1', outfit, day: DateTime(2026, 12, 10), dirty: {'top1'});
      expect(entry.localDate, '2026-12-10');
      expect(entry.wornAt.toLocal().hour, 12);
      expect(entry.dirtyItemIds, isEmpty);
    });

    test('localDateOf / parseLocalDate', () {
      expect(localDateOf(DateTime(2026, 1, 5, 23)), '2026-01-05');
      expect(parseLocalDate('2026-02-30'), isNull);
      expect(parseLocalDate('2026-02-28'), DateTime(2026, 2, 28));
    });
  });

  group('WearTrackingService', () {
    test('default laundry selection: tops, bottoms, dresses', () {
      expect(
        WearTrackingService.defaultDirtySelection(items),
        {'top1', 'top2', 'bottom1', 'dress1'},
      );
    });

    test('explains missing, foreign and (today) dirty garments', () {
      final wardrobe = {for (final item in items) item.id: item};
      WearDraft draft(List<ClothingItem> garments) =>
          WearDraft(items: garments, outfitName: 'K', source: WearSource.saved);
      expect(
          tracking.blocker(draft(outfit),
              ownerId: 'demo', wardrobe: wardrobe, isToday: true),
          isNull);
      expect(
          tracking.blocker(draft(outfit),
              ownerId: 'demo', wardrobe: null, isToday: true),
          contains('doğrulanamadı'));
      expect(
          tracking.blocker(
              draft([...outfit, garment('ghost', ClothingCategory.tops)]),
              ownerId: 'demo',
              wardrobe: wardrobe,
              isToday: true),
          contains('dolabında yok'));
      expect(
          tracking.blocker(draft(outfit),
              ownerId: 'other', wardrobe: wardrobe, isToday: true),
          contains('sahipliği'));
      final dirty = {
        ...wardrobe,
        'top1': byId('top1').copyWith(laundryStatus: LaundryStatus.dirty),
      };
      expect(
          tracking.blocker(draft(outfit),
              ownerId: 'demo', wardrobe: dirty, isToday: true),
          contains('Kirli parça'));
      // An earlier day is still allowed.
      expect(
          tracking.blocker(draft(outfit),
              ownerId: 'demo', wardrobe: dirty, isToday: false),
          isNull);
    });

    test('a single garment is its own record', () {
      final entry = wearEntry('w1', [byId('coat1')]);
      expect(entry.source, WearSource.singleItem);
      expect(entry.clothingItemIds, ['coat1']);
      expect(() => entry.validate(), returnsNormally);
    });
  });
}

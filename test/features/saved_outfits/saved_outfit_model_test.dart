import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/services/outfit_composition.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

import 'saved_outfit_fakes.dart';

void main() {
  group('SavedOutfit', () {
    test('serialises and restores every field', () {
      final outfit = SavedOutfit(
        id: 'o1',
        ownerId: 'u1',
        name: '  Ofis kombini ',
        clothingItemIds: const ['top1', 'bottom1', 'shoe1'],
        isFavorite: true,
        source: SavedOutfitSource.recommended,
        createdAt: testNow,
        updatedAt: testNow.add(const Duration(minutes: 5)),
        notes: ' Toplantı günü ',
        occasion: ClothingOccasion.work,
        season: ClothingSeason.autumn,
      );
      expect(outfit.name, 'Ofis kombini');
      expect(outfit.notes, 'Toplantı günü');
      final json = outfit.toJson();
      expect(json['fingerprint'], 'bottom1.shoe1.top1');
      final restored = SavedOutfit.fromJson(json);
      expect(restored, outfit);
      expect(restored.clothingItemIds, ['top1', 'bottom1', 'shoe1']);
    });

    test('keeps garment order but drops repeated IDs', () {
      final outfit = savedOutfit('o1', ['shoe1', 'top1', 'shoe1', 'bottom1']);
      expect(outfit.clothingItemIds, ['shoe1', 'top1', 'bottom1']);
    });

    test('fingerprint ignores order', () {
      final a = savedOutfit('a', ['top1', 'bottom1', 'shoe1']);
      final b = savedOutfit('b', ['shoe1', 'top1', 'bottom1']);
      expect(a.fingerprint, b.fingerprint);
      expect(SavedOutfit.fingerprintOf(['b', 'a', 'a']), 'a.b');
    });

    test('rejects invalid names, notes and garment counts', () {
      SavedOutfit build({
        String name = 'Kombin',
        String? notes,
        List<String> ids = const ['top1', 'shoe1'],
        String id = 'o1',
      }) =>
          SavedOutfit(
            id: id,
            ownerId: 'u1',
            name: name,
            clothingItemIds: ids,
            createdAt: testNow,
            updatedAt: testNow,
            notes: notes,
          );

      expect(() => build(name: '   '),
          throwsA(isA<SavedOutfitValidationException>()));
      expect(() => build(name: 'a' * 61),
          throwsA(isA<SavedOutfitValidationException>()));
      expect(build(name: 'a' * 60).name.length, 60);
      expect(() => build(notes: 'a' * 501),
          throwsA(isA<SavedOutfitValidationException>()));
      expect(build(notes: 'a' * 500).notes!.length, 500);
      expect(() => build(ids: const ['top1']),
          throwsA(isA<SavedOutfitValidationException>()));
      expect(() => build(ids: const ['top1', 'top1']),
          throwsA(isA<SavedOutfitValidationException>()));
      expect(() => build(ids: List<String>.generate(9, (i) => 'g$i')),
          throwsA(isA<SavedOutfitValidationException>()));
      expect(() => build(ids: const ['top1', 'bad/id']),
          throwsA(isA<SavedOutfitValidationException>()));
      expect(
          () => build(id: ''), throwsA(isA<SavedOutfitValidationException>()));
    });

    test('blank notes become null and copyWith can clear them', () {
      final outfit = SavedOutfit(
        id: 'o1',
        ownerId: 'u1',
        name: 'Kombin',
        clothingItemIds: const ['dress1', 'shoe1'],
        createdAt: testNow,
        updatedAt: testNow,
        notes: '   ',
      );
      expect(outfit.notes, isNull);
      final withNotes = outfit.copyWith(notes: 'Not');
      expect(withNotes.notes, 'Not');
      expect(withNotes.copyWith(clearNotes: true).notes, isNull);
      expect(withNotes.copyWith(isFavorite: true).notes, 'Not');
    });

    test('records without revision (before #16) read as revision 0', () {
      final json = savedOutfit('o1', ['top1', 'shoe1']).toJson()
        ..remove('revision');
      expect(SavedOutfit.fromJson(json).revision, 0);
      final withRevision =
          savedOutfit('o1', ['top1', 'shoe1']).copyWith(revision: 3).toJson();
      expect(SavedOutfit.fromJson(withRevision).revision, 3);
      expect(() => SavedOutfit.fromJson({...withRevision, 'revision': -1}),
          throwsFormatException);
      expect(() => SavedOutfit.fromJson({...withRevision, 'revision': 'x'}),
          throwsFormatException);
    });

    test('malformed records throw FormatException', () {
      final valid = savedOutfit('o1', ['top1', 'shoe1']).toJson();
      expect(() => SavedOutfit.fromJson({...valid}..remove('name')),
          throwsFormatException);
      expect(() => SavedOutfit.fromJson({...valid, 'clothingItemIds': 'x'}),
          throwsFormatException);
      expect(() => SavedOutfit.fromJson({...valid, 'name': ''}),
          throwsFormatException);
      expect(() => SavedOutfit.fromJson({...valid, 'createdAt': 'today'}),
          throwsFormatException);
      // Unknown enum values fall back safely instead of failing.
      final lenient = SavedOutfit.fromJson(
          {...valid, 'source': 'ai', 'season': 'monsoon', 'isFavorite': 'y'});
      expect(lenient.source, SavedOutfitSource.manual);
      expect(lenient.season, isNull);
      expect(lenient.isFavorite, isFalse);
    });
  });

  group('OutfitComposition', () {
    const composition = OutfitComposition();
    final top = garment('top1', ClothingCategory.tops);
    final top2 = garment('top2', ClothingCategory.tops);
    final bottom = garment('bottom1', ClothingCategory.bottoms);
    final shoe = garment('shoe1', ClothingCategory.shoes);
    final dress = garment('dress1', ClothingCategory.dresses);
    final coat = garment('coat1', ClothingCategory.outerwear);
    final belt = garment('acc1', ClothingCategory.accessories);

    test('top + bottom + shoes and dress + shoes are valid', () {
      expect(composition.check([top, bottom, shoe]).isValid, isTrue);
      expect(composition.check([dress, shoe]).isValid, isTrue);
      expect(composition.check([dress, shoe, coat, belt]).isValid, isTrue);
    });

    test('incomplete bases are rejected with a Turkish message', () {
      final result = composition.check([top, bottom]);
      expect(result.issues, contains(OutfitCompositionIssue.incompleteBase));
      expect(result.message, contains('ayakkabı'));
      expect(composition.check([dress]).isValid, isFalse);
      expect(composition.check([coat, belt, shoe]).isValid, isFalse);
    });

    test('dress cannot be combined with a top or bottom', () {
      final result = composition.check([dress, top, shoe]);
      expect(result.issues, contains(OutfitCompositionIssue.conflictingBase));
      expect(result.message, contains('Elbise'));
    });

    test('two pieces of a single-slot category are rejected', () {
      expect(composition.check([top, top2, bottom, shoe]).issues,
          contains(OutfitCompositionIssue.duplicateSlot));
    });

    test('select replaces conflicting pieces and never duplicates', () {
      var selection = composition.select([], top);
      selection = composition.select(selection, bottom);
      selection = composition.select(selection, top2);
      expect(selection.map((e) => e.id), ['bottom1', 'top2']);
      selection = composition.select(selection, dress);
      expect(selection.map((e) => e.id), ['dress1']);
      selection = composition.select(selection, dress);
      expect(selection, hasLength(1));
    });
  });
}

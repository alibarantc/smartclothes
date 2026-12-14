import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/style_box/services/outfit_potential_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

import 'style_box_fakes.dart';

/// Reference: enumerate every base outfit with and without the candidate.
({int added, int today, int completable}) bruteForce(
    ClothingItem candidate, List<ClothingItem> wardrobe) {
  List<List<ClothingItem>> outfits(List<ClothingItem> items) {
    List<ClothingItem> of(ClothingCategory c) =>
        items.where((i) => i.category == c).toList();
    return [
      for (final t in of(ClothingCategory.tops))
        for (final b in of(ClothingCategory.bottoms))
          for (final s in of(ClothingCategory.shoes)) [t, b, s],
      for (final d in of(ClothingCategory.dresses))
        for (final s in of(ClothingCategory.shoes)) [d, s],
    ];
  }

  Set<String> keys(List<List<ClothingItem>> list) =>
      {for (final o in list) OutfitPotentialService.outfitIdOf(o)};
  final unique = {for (final i in wardrobe) i.id: i}.values.toList();
  final before = keys(outfits(unique));
  final after = keys(outfits([...unique, candidate]));
  final clean =
      unique.where((i) => i.laundryStatus == LaundryStatus.clean).toList();
  final todayAdded = keys(outfits([...clean, candidate]))
      .difference(keys(outfits(clean)))
      .length;
  final completable = outfits(unique)
      .where((o) =>
          o.every(
              (g) => OutfitPotentialService.seasonCompatible(candidate, g)) &&
          OutfitPotentialService.harmonious([...o, candidate]))
      .length;
  return (
    added: after.difference(before).length,
    today: todayAdded,
    completable: completable,
  );
}

void main() {
  const service = OutfitPotentialService();
  ClothingTemplate t(String id) => clothingTemplatesById[id]!;

  test('adding a top, bottom, shoe, dress', () {
    final index = WardrobeIndex.build('demo', fullWardrobe());
    // 4 tops, 3 bottoms, 2 shoes.
    expect(service.potentialOf(t('top-polo'), index).newOutfits, 3 * 2);
    expect(service.potentialOf(t('bottom-shorts'), index).newOutfits, 4 * 2);
    expect(service.potentialOf(t('shoe-loafer'), index).newOutfits, 4 * 3);
    expect(service.potentialOf(t('dress-black'), index).newOutfits, 2);
  });

  test('more than 5 outfits are counted (no engine limit)', () {
    final index = WardrobeIndex.build('demo', fullWardrobe());
    final p = service.potentialOf(t('shoe-loafer'), index);
    expect(p.newOutfits, 12);
    expect(p.previews.length, 3);
  });

  test('outerwear and accessories complete existing outfits only', () {
    final index = WardrobeIndex.build('demo', fullWardrobe());
    final coat = service.potentialOf(t('outer-trench'), index);
    final belt = service.potentialOf(t('acc-belt'), index);
    expect(coat.newOutfits, 0);
    expect(belt.newOutfits, 0);
    expect(coat.completableOutfits, greaterThan(0));
    expect(belt.completableOutfits, lessThanOrEqualTo(index.baseOutfits()));
  });

  test('dirty garments count long term, not today', () {
    final wardrobe = fullWardrobe()
        .map((i) =>
            i.id == 'b1' ? i.copyWith(laundryStatus: LaundryStatus.dirty) : i)
        .toList();
    final index = WardrobeIndex.build('demo', wardrobe);
    final p = service.potentialOf(t('top-polo'), index);
    expect(p.newOutfits, 6);
    expect(p.newOutfitsToday, 4);
  });

  test('duplicate garments and foreign owners are not counted twice', () {
    final wardrobe = [
      ...fullWardrobe(),
      fullWardrobe().first, // duplicate ID
      item('alien', ClothingCategory.bottoms, owner: 'other'),
    ];
    final index = WardrobeIndex.build('demo', wardrobe);
    expect(index.items.length, fullWardrobe().length);
    expect(service.potentialOf(t('top-polo'), index).newOutfits, 6);
  });

  test('existing outfits are never counted as new', () {
    final wardrobe = fullWardrobe();
    final index = WardrobeIndex.build('demo', wardrobe);
    final before = index.baseOutfits();
    final p = service.potentialOf(t('top-polo'), index);
    // The same garment as a real one (virtual IDs are ignored by the index).
    final after = WardrobeIndex.build(
            'demo', [...wardrobe, item('polo', ClothingCategory.tops)])
        .baseOutfits();
    expect(after - before, p.newOutfits);
  });

  test('previews are valid, unique and contain the marked candidate', () {
    final index = WardrobeIndex.build('demo', fullWardrobe());
    for (final id in [
      'top-polo',
      'bottom-shorts',
      'shoe-loafer',
      'outer-trench',
      'acc-belt'
    ]) {
      final p = service.potentialOf(t(id), index);
      expect(p.previews.map((x) => x.id).toSet().length, p.previews.length);
      for (final preview in p.previews) {
        final virtual = preview.garments
            .where((g) => ClothingTemplate.isVirtualId(g.id))
            .toList();
        expect(virtual.length, 1, reason: id);
        final real =
            preview.garments.where((g) => !ClothingTemplate.isVirtualId(g.id));
        expect(real.every((g) => index.items.contains(g)), isTrue);
        final categories = preview.garments.map((g) => g.category).toSet();
        final base = categories.contains(ClothingCategory.dresses)
            ? {ClothingCategory.dresses, ClothingCategory.shoes}
            : {
                ClothingCategory.tops,
                ClothingCategory.bottoms,
                ClothingCategory.shoes
              };
        expect(categories.containsAll(base), isTrue, reason: id);
        expect(preview.id, OutfitPotentialService.outfitIdOf(preview.garments));
      }
    }
  });

  test('optimized counts equal the brute-force reference', () {
    final random = Random(17);
    const colors = ['siyah', 'beyaz', 'mavi', 'kırmızı', 'bej', 'yeşil', ''];
    final categories = [
      ClothingCategory.tops,
      ClothingCategory.bottoms,
      ClothingCategory.shoes,
      ClothingCategory.dresses,
      ClothingCategory.outerwear,
      ClothingCategory.accessories,
    ];
    for (var round = 0; round < 40; round++) {
      final wardrobe = [
        for (var i = 0; i < 4 + random.nextInt(14); i++)
          item('g$i', categories[random.nextInt(categories.length)],
              color: colors[random.nextInt(colors.length)],
              status: random.nextInt(4) == 0
                  ? LaundryStatus.dirty
                  : LaundryStatus.clean,
              seasons: {
                for (final s in ClothingSeason.values)
                  if (random.nextInt(3) == 0) s,
              }),
      ];
      final index = WardrobeIndex.build('demo', wardrobe);
      for (final template in clothingTemplateCatalog) {
        final p = service.potentialOf(template, index, withPreviews: false);
        final ref = bruteForce(template.asVirtualItem('demo'), wardrobe);
        expect(p.newOutfits, ref.added, reason: '${template.id} r$round');
        expect(p.newOutfitsToday, ref.today, reason: '${template.id} r$round');
        final layer = template.category == ClothingCategory.outerwear ||
            template.category == ClothingCategory.accessories;
        expect(p.completableOutfits, layer ? ref.completable : 0,
            reason: '${template.id} r$round');
      }
    }
  });

  test('nothing is written: candidates stay in memory', () {
    final wardrobe = List<ClothingItem>.unmodifiable(fullWardrobe());
    final index = WardrobeIndex.build('demo', wardrobe);
    for (final template in clothingTemplateCatalog) {
      service.potentialOf(template, index);
    }
    expect(index.items.any((i) => ClothingTemplate.isVirtualId(i.id)), isFalse);
    // A virtual item handed back in is ignored by the index.
    final polluted = WardrobeIndex.build(
        'demo', [...wardrobe, t('top-polo').asVirtualItem('demo')]);
    expect(polluted.items.length, wardrobe.length);
  });
}

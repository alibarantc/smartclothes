import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

void main() {
  test('at least 40 templates with unique, stable IDs', () {
    expect(clothingTemplateCatalog.length, greaterThanOrEqualTo(40));
    final ids = clothingTemplateCatalog.map((t) => t.id).toList();
    expect(ids.toSet().length, ids.length);
    for (final id in ids) {
      expect(RegExp(r'^[a-z0-9-]{1,64}$').hasMatch(id), isTrue, reason: id);
    }
    expect(clothingTemplatesById.length, ids.length);
  });

  test('every category the analysis needs is covered', () {
    for (final category
        in ClothingCategory.values.where((c) => c != ClothingCategory.other)) {
      expect(clothingTemplateCatalog.where((t) => t.category == category),
          isNotEmpty,
          reason: category.name);
    }
    final names = clothingTemplateCatalog.map((t) => t.name).toSet();
    for (final expected in [
      'Beyaz basic tişört',
      'Mavi jean',
      'Bej trençkot',
      'Beyaz sneaker',
      'Siyah elbise',
      'Kahverengi kemer',
      'Yağmurluk',
    ]) {
      expect(names, contains(expected));
    }
  });

  test('fields are consistent and use the app enums', () {
    for (final t in clothingTemplateCatalog) {
      expect(t.name.trim(), isNotEmpty);
      expect(t.description.trim(), isNotEmpty);
      expect(t.seasons, isNotEmpty, reason: t.id);
      expect(t.occasions, isNotEmpty, reason: t.id);
      expect(t.styles, isNotEmpty, reason: t.id);
      if (t.subtype != null) expect(t.subtype!.category, t.category);
      expect(colorFamilyOf(t.color), t.colorFamily, reason: t.id);
      if (t.warmthLevel != null) {
        expect(t.warmthLevel, inInclusiveRange(minWarmthLevel, maxWarmthLevel));
      }
      // Generic ideas only: no brand or price anywhere in the text.
      expect('${t.name} ${t.description}'.toLowerCase(),
          isNot(matches(RegExp(r'₺|\btl\b|fiyat|marka'))));
    }
  });

  test('virtual candidates are marked and never look like real garments', () {
    final t = clothingTemplatesById['top-white-basic-tee']!;
    final virtual = t.asVirtualItem('demo');
    expect(ClothingTemplate.isVirtualId(virtual.id), isTrue);
    expect(virtual.photoPath, isNull);
    final prefill = t.asPrefill('demo');
    expect(prefill.name, t.name);
    expect(prefill.category, t.category);
  });

  test('color families and garment kinds from Turkish text', () {
    expect(colorFamilyOf('Açık Mavi'), ColorFamily.blue);
    expect(colorFamilyOf('KIRIK BEYAZ'), ColorFamily.lightNeutral);
    expect(colorFamilyOf('desenli'), isNull);
    ClothingItem named(String name, ClothingCategory c) => ClothingItem(
        id: 'x',
        ownerId: 'demo',
        name: name,
        category: c,
        color: 'siyah',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026));
    expect(kindOf(named('Siyah Kazak', ClothingCategory.tops)),
        GarmentKind.sweater);
    expect(kindOf(named('Midi etek', ClothingCategory.bottoms)),
        GarmentKind.skirt);
    expect(kindOf(named('Bir şey', ClothingCategory.tops)), isNull);
  });
}

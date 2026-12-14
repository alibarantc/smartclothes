import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/repositories/firestore_wardrobe_repository.dart';

void main() {
  final created = DateTime.utc(2026, 12, 13);

  ClothingItem raincoat() => ClothingItem(
        id: 'rain-1',
        ownerId: 'user1',
        name: 'Sarı yağmurluk',
        category: ClothingCategory.outerwear,
        color: 'sarı',
        subtype: ClothingSubtype.raincoat,
        warmthLevel: 2,
        isWaterproof: true,
        isWindproof: true,
        createdAt: created,
        updatedAt: created,
      );

  test('legacy records without weather fields open with unknown values', () {
    final legacy = <String, dynamic>{
      'id': 'old',
      'ownerId': 'user1',
      'name': 'Eski mont',
      'category': 'outerwear',
      'color': 'siyah',
      'seasons': ['winter'],
      'occasions': <String>[],
      'brand': null,
      'notes': null,
      'photoPath': null,
      'isFavorite': false,
      'laundryStatus': 'clean',
      'createdAt': created.millisecondsSinceEpoch,
      'updatedAt': created.millisecondsSinceEpoch,
    };
    final item = ClothingItem.fromJson(legacy);
    expect(item.subtype, isNull);
    expect(item.warmthLevel, isNull);
    expect(item.isWaterproof, isNull);
    expect(item.isWindproof, isNull);
    expect(item.isBreathable, isNull);
    // Writing it back does not add keys the user never set.
    final json = item.toJson();
    for (final key in [
      'subtype',
      'warmthLevel',
      'isWaterproof',
      'isWindproof',
      'isBreathable',
    ]) {
      expect(json.containsKey(key), isFalse, reason: key);
    }
  });

  test('weather metadata round-trips through JSON', () {
    final restored = ClothingItem.fromJson(raincoat().toJson());
    expect(restored.subtype, ClothingSubtype.raincoat);
    expect(restored.validSubtype, ClothingSubtype.raincoat);
    expect(restored.warmthLevel, 2);
    expect(restored.isWaterproof, isTrue);
    expect(restored.isWindproof, isTrue);
    expect(restored.isBreathable, isNull);
  });

  test('invalid values are ignored instead of trusted', () {
    final json = raincoat().toJson()
      ..['warmthLevel'] = 9
      ..['isWaterproof'] = 'yes'
      ..['subtype'] = 'boots'; // a shoe subtype on outerwear
    final item = ClothingItem.fromJson(json);
    expect(item.warmthLevel, isNull);
    expect(item.isWaterproof, isNull);
    expect(item.subtype, isNull);

    final fractional = raincoat().toJson()..['warmthLevel'] = 2.5;
    expect(ClothingItem.fromJson(fractional).warmthLevel, isNull);
    final unknownSubtype = raincoat().toJson()..['subtype'] = 'cape';
    expect(ClothingItem.fromJson(unknownSubtype).subtype, isNull);
  });

  test('copyWith keeps weather metadata (e.g. laundry toggle)', () {
    final dirty = raincoat().copyWith(laundryStatus: LaundryStatus.dirty);
    expect(dirty.subtype, ClothingSubtype.raincoat);
    expect(dirty.warmthLevel, 2);
    expect(dirty.isWaterproof, isTrue);
  });

  test('subtypes are grouped by category with Turkish labels', () {
    expect(ClothingSubtype.forCategory(ClothingCategory.shoes),
        containsAll([ClothingSubtype.boots, ClothingSubtype.sandals]));
    expect(ClothingSubtype.forCategory(ClothingCategory.bottoms), isEmpty);
    expect(ClothingSubtype.raincoat.label, 'Yağmurluk');
    expect(warmthLevelLabel(5), 'Çok kalın');
  });

  test('Firestore stores and reads the new fields; old documents still load',
      () async {
    final fake = FakeFirebaseFirestore();
    final repo = FirestoreWardrobeRepository(firestore: fake);
    await repo.saveItem(raincoat());

    final raw = await fake
        .collection('users')
        .doc('user1')
        .collection('wardrobeItems')
        .doc('rain-1')
        .get();
    expect(raw.data()?['subtype'], 'raincoat');
    expect(raw.data()?['warmthLevel'], 2);
    expect(raw.data()?['isWaterproof'], isTrue);
    expect(raw.data()?.containsKey('isBreathable'), isFalse);

    await fake
        .collection('users')
        .doc('user1')
        .collection('wardrobeItems')
        .doc('legacy')
        .set({
      'id': 'legacy',
      'ownerId': 'user1',
      'name': 'Kazak',
      'category': 'tops',
      'color': 'gri',
      'seasons': <String>[],
      'occasions': <String>[],
      'brand': null,
      'notes': null,
      'photoPath': null,
      'isFavorite': false,
      'laundryStatus': 'clean',
      'createdAt': created.millisecondsSinceEpoch,
      'updatedAt': created.millisecondsSinceEpoch,
    });

    final loaded = await repo.listItems('user1');
    final byId = {for (final item in loaded) item.id: item};
    expect(byId['rain-1']!.isWaterproof, isTrue);
    expect(byId['rain-1']!.subtype, ClothingSubtype.raincoat);
    expect(byId['legacy']!.warmthLevel, isNull);
    expect(byId['legacy']!.subtype, isNull);
  });
}

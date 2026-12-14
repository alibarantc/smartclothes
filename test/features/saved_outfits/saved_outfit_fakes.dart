import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/saved_outfits/repositories/saved_outfit_repository.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

final testNow = DateTime.utc(2026, 12, 13, 10);

ClothingItem garment(
  String id,
  ClothingCategory category, {
  String owner = 'demo',
  String? name,
  String color = 'siyah',
  LaundryStatus status = LaundryStatus.clean,
  DateTime? updatedAt,
}) =>
    ClothingItem(
      id: id,
      ownerId: owner,
      name: name ?? id,
      category: category,
      color: color,
      laundryStatus: status,
      createdAt: testNow,
      updatedAt: updatedAt ?? testNow,
    );

/// top1, top2, bottom1, shoe1, dress1, coat1, acc1 for [owner].
List<ClothingItem> basicWardrobe([String owner = 'demo']) => [
      garment('top1', ClothingCategory.tops,
          owner: owner, name: 'Beyaz gömlek'),
      garment('top2', ClothingCategory.tops, owner: owner, name: 'Gri kazak'),
      garment('bottom1', ClothingCategory.bottoms,
          owner: owner, name: 'Lacivert jean'),
      garment('shoe1', ClothingCategory.shoes, owner: owner, name: 'Siyah bot'),
      garment('dress1', ClothingCategory.dresses,
          owner: owner, name: 'Yazlık elbise'),
      garment('coat1', ClothingCategory.outerwear,
          owner: owner, name: 'Bej trençkot'),
      garment('acc1', ClothingCategory.accessories,
          owner: owner, name: 'Deri kemer'),
    ];

Future<void> seedWardrobe(List<ClothingItem> items) async {
  for (final item in items) {
    await const LocalWardrobeRepository().saveItem(item);
  }
}

SavedOutfit savedOutfit(
  String id,
  List<String> ids, {
  String owner = 'demo',
  String name = 'Kombin',
  bool favorite = false,
  DateTime? createdAt,
  SavedOutfitSource source = SavedOutfitSource.manual,
}) =>
    SavedOutfit(
      id: id,
      ownerId: owner,
      name: name,
      clothingItemIds: ids,
      isFavorite: favorite,
      source: source,
      createdAt: createdAt ?? testNow,
      updatedAt: createdAt ?? testNow,
    );

/// Wraps the local repository to count calls and inject failures.
class CountingSavedOutfitRepository implements SavedOutfitRepository {
  CountingSavedOutfitRepository({WardrobeRepository? wardrobe})
      : inner = LocalSavedOutfitRepository(
            wardrobe: wardrobe ?? const LocalWardrobeRepository());

  final LocalSavedOutfitRepository inner;
  int listCalls = 0;
  int createCalls = 0;
  bool failList = false;
  bool failFavorite = false;
  Duration createDelay = Duration.zero;

  @override
  Future<SavedOutfit> createOutfit(SavedOutfit outfit) async {
    createCalls++;
    if (createDelay > Duration.zero) await Future<void>.delayed(createDelay);
    return inner.createOutfit(outfit);
  }

  @override
  Future<void> deleteOutfit(String ownerId, String outfitId) =>
      inner.deleteOutfit(ownerId, outfitId);

  @override
  Future<SavedOutfit?> findDuplicateOutfit(
    String ownerId,
    Iterable<String> clothingItemIds, {
    String? excludeOutfitId,
  }) =>
      inner.findDuplicateOutfit(ownerId, clothingItemIds,
          excludeOutfitId: excludeOutfitId);

  @override
  Future<SavedOutfit?> getOutfit(String ownerId, String outfitId) =>
      inner.getOutfit(ownerId, outfitId);

  @override
  Future<List<SavedOutfit>> listFavorites(String ownerId) =>
      inner.listFavorites(ownerId);

  @override
  Future<List<SavedOutfit>> listOutfits(String ownerId) async {
    listCalls++;
    if (failList) throw StateError('network down');
    return inner.listOutfits(ownerId);
  }

  @override
  Future<SavedOutfit> setFavorite(
    String ownerId,
    String outfitId, {
    required bool isFavorite,
  }) async {
    if (failFavorite) throw StateError('network down');
    return inner.setFavorite(ownerId, outfitId, isFavorite: isFavorite);
  }

  @override
  Future<SavedOutfit> updateOutfit(SavedOutfit outfit) =>
      inner.updateOutfit(outfit);
}

/// A wardrobe repository whose reads can fail on demand.
class FlakyWardrobeRepository implements WardrobeRepository {
  FlakyWardrobeRepository();

  final LocalWardrobeRepository inner = const LocalWardrobeRepository();
  bool fail = false;
  int listCalls = 0;

  @override
  Future<void> deleteItem(String ownerId, String itemId) =>
      inner.deleteItem(ownerId, itemId);

  @override
  Future<List<ClothingItem>> listItems(String ownerId) async {
    listCalls++;
    if (fail) throw StateError('read failed');
    return inner.listItems(ownerId);
  }

  @override
  Future<void> saveItem(ClothingItem item) => inner.saveItem(item);
}

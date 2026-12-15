// Shared helpers for read-count regression tests and the performance
// measurement run (synthetic wardrobes, counting repositories).
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';

/// Deterministic synthetic wardrobe of [size] garments for [owner].
List<ClothingItem> syntheticWardrobe(int size, {String owner = 'demo'}) {
  const colors = [
    'siyah',
    'beyaz',
    'lacivert',
    'gri',
    'bej',
    'kahverengi',
    'yeşil',
    'kırmızı',
    'mavi',
    'haki'
  ];
  const plan = [
    (ClothingCategory.tops, 0.35),
    (ClothingCategory.bottoms, 0.2),
    (ClothingCategory.shoes, 0.15),
    (ClothingCategory.outerwear, 0.15),
    (ClothingCategory.dresses, 0.05),
    (ClothingCategory.accessories, 0.1),
  ];
  final items = <ClothingItem>[];
  var i = 0;
  for (final (category, share) in plan) {
    final count = (size * share).round();
    for (var n = 0; n < count && items.length < size; n++, i++) {
      final at = DateTime.utc(2026, 1, 1).add(Duration(hours: i));
      items.add(ClothingItem(
        id: 'g$i',
        ownerId: owner,
        name: '${category.name} $n',
        category: category,
        color: colors[i % colors.length],
        seasons: {
          ClothingSeason.values[i % 4],
          ClothingSeason.values[(i + 1) % 4]
        },
        occasions: {
          ClothingOccasion.values[i % ClothingOccasion.values.length]
        },
        laundryStatus: i % 7 == 0 ? LaundryStatus.dirty : LaundryStatus.clean,
        warmthLevel: 1 + i % 5,
        createdAt: at,
        updatedAt: at,
      ));
    }
  }
  while (items.length < size) {
    final at = DateTime.utc(2026, 1, 1).add(Duration(hours: i));
    items.add(ClothingItem(
      id: 'g$i',
      ownerId: owner,
      name: 'tops extra $i',
      category: ClothingCategory.tops,
      color: colors[i % colors.length],
      createdAt: at,
      updatedAt: at,
    ));
    i++;
  }
  return items;
}

/// Counts wardrobe reads (calls and garment documents returned).
class CountingWardrobeRepository implements WardrobeRepository {
  CountingWardrobeRepository(this.inner);

  final WardrobeRepository inner;
  int listCalls = 0;
  int documentsRead = 0;

  void reset() {
    listCalls = 0;
    documentsRead = 0;
  }

  @override
  Future<List<ClothingItem>> listItems(String ownerId) async {
    listCalls++;
    final items = await inner.listItems(ownerId);
    documentsRead += items.length;
    return items;
  }

  @override
  Future<void> saveItem(ClothingItem item) => inner.saveItem(item);

  @override
  Future<void> deleteItem(String ownerId, String itemId) =>
      inner.deleteItem(ownerId, itemId);
}

/// Counts wear-history reads by method.
class CountingWearHistoryRepository implements WearHistoryRepository {
  CountingWearHistoryRepository(this.inner);

  final WearHistoryRepository inner;
  final Map<String, int> calls = {};

  int get total => calls.values.fold(0, (a, b) => a + b);

  void reset() => calls.clear();

  T _count<T>(String name, T value) {
    calls[name] = (calls[name] ?? 0) + 1;
    return value;
  }

  @override
  Future<WearPage> listWearHistory(String ownerId,
          {int limit = 20,
          WearPageCursor? after,
          String? clothingItemId,
          String? outfitId}) =>
      _count(
          'listWearHistory',
          inner.listWearHistory(ownerId,
              limit: limit,
              after: after,
              clothingItemId: clothingItemId,
              outfitId: outfitId));

  @override
  Future<List<WearHistoryEntry>> getWearHistoryByDate(String ownerId,
          {required String fromLocalDate, required String toLocalDate}) =>
      _count(
          'getWearHistoryByDate',
          inner.getWearHistoryByDate(ownerId,
              fromLocalDate: fromLocalDate, toLocalDate: toLocalDate));

  @override
  Future<List<WearHistoryEntry>> getWearHistoryByGarment(
          String ownerId, String clothingItemId, {int limit = 20}) =>
      _count('getWearHistoryByGarment',
          inner.getWearHistoryByGarment(ownerId, clothingItemId, limit: limit));

  @override
  Future<List<WearHistoryEntry>> getWearHistoryByOutfit(
          String ownerId, String outfitId, {int limit = 20}) =>
      _count('getWearHistoryByOutfit',
          inner.getWearHistoryByOutfit(ownerId, outfitId, limit: limit));

  @override
  Future<int> countWearEntries(String ownerId) =>
      _count('countWearEntries', inner.countWearEntries(ownerId));

  @override
  Future<WearHistoryEntry?> getWearEntry(String ownerId, String entryId) =>
      _count('getWearEntry', inner.getWearEntry(ownerId, entryId));

  @override
  Future<RecordWearResult> recordWear(WearHistoryEntry entry,
          {required bool requireClean}) =>
      inner.recordWear(entry, requireClean: requireClean);

  @override
  Future<WearHistoryEntry> updateWearNotes(
          String ownerId, String entryId, String? notes) =>
      inner.updateWearNotes(ownerId, entryId, notes);

  @override
  Future<RemoveWearResult> deleteWearEntry(String ownerId, String entryId) =>
      inner.deleteWearEntry(ownerId, entryId);

  @override
  Future<RemoveWearResult> undoWear(String ownerId, String entryId) =>
      inner.undoWear(ownerId, entryId);
}

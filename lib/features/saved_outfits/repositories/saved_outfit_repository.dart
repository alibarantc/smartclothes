import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// The same set of garments is already saved (order does not matter).
class DuplicateOutfitException implements Exception {
  const DuplicateOutfitException(this.existing);

  /// The saved outfit that already holds these garments.
  final SavedOutfit existing;

  String get message => 'Bu kombin zaten "${existing.name}" adıyla kayıtlı.';

  @override
  String toString() => 'DuplicateOutfitException(${existing.id})';
}

/// The outfit changed since the caller read it (another device or tab).
class SavedOutfitConflictException implements Exception {
  const SavedOutfitConflictException(this.current);

  /// The newest stored version.
  final SavedOutfit current;

  String get message => 'Bu kombin başka bir yerde değiştirildi. Güncel '
      'hali yüklendi; değişikliğini tekrar uygula.';

  @override
  String toString() => 'SavedOutfitConflictException(${current.id}, '
      'revision ${current.revision})';
}

class SavedOutfitNotFoundException implements Exception {
  const SavedOutfitNotFoundException(this.outfitId);

  final String outfitId;

  String get message => 'Kombin bulunamadı. Silinmiş olabilir.';

  @override
  String toString() => 'SavedOutfitNotFoundException($outfitId)';
}

/// The outfit references garments that are not in the owner's wardrobe.
class ForeignGarmentException implements Exception {
  const ForeignGarmentException(this.itemIds);

  final List<String> itemIds;

  String get message =>
      'Kombindeki bazı parçalar dolabında bulunamadı. Lütfen onları çıkar '
      'veya değiştir.';

  @override
  String toString() => 'ForeignGarmentException($itemIds)';
}

/// Saved outfit persistence. Every method is scoped to one owner; an outfit
/// may only reference garments from that owner's wardrobe.
///
/// Implementations must guarantee that two outfits of one owner never hold
/// the same garment set (see [SavedOutfit.fingerprint]), also under
/// concurrent writes.
abstract class SavedOutfitRepository {
  /// Throws [DuplicateOutfitException] or [ForeignGarmentException].
  Future<SavedOutfit> createOutfit(SavedOutfit outfit);

  Future<SavedOutfit?> getOutfit(String ownerId, String outfitId);

  /// Newest first.
  Future<List<SavedOutfit>> listOutfits(String ownerId);

  /// [outfit] must carry the revision it was read with. Throws
  /// [SavedOutfitConflictException] when the stored revision is newer,
  /// [SavedOutfitNotFoundException], [DuplicateOutfitException] or
  /// [ForeignGarmentException] (only when the garment list changed).
  /// The stored revision is incremented.
  Future<SavedOutfit> updateOutfit(SavedOutfit outfit);

  /// Deletes the outfit record only. Garments and photos are untouched.
  Future<void> deleteOutfit(String ownerId, String outfitId);

  Future<SavedOutfit> setFavorite(
    String ownerId,
    String outfitId, {
    required bool isFavorite,
  });

  /// Favourites, newest change first.
  Future<List<SavedOutfit>> listFavorites(String ownerId);

  Future<SavedOutfit?> findDuplicateOutfit(
    String ownerId,
    Iterable<String> clothingItemIds, {
    String? excludeOutfitId,
  });
}

/// Garment IDs of [outfit] that are not in [wardrobe] for its owner.
List<String> foreignGarmentIds(
  SavedOutfit outfit,
  Iterable<ClothingItem> wardrobe,
) {
  final owned = {
    for (final item in wardrobe)
      if (item.ownerId == outfit.ownerId) item.id,
  };
  return outfit.clothingItemIds.where((id) => !owned.contains(id)).toList();
}

/// Newest first, then ID for a stable order.
int compareNewestFirst(SavedOutfit a, SavedOutfit b) {
  final byCreated = b.createdAt.compareTo(a.createdAt);
  return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
}

/// Most recently changed first, then ID.
int compareRecentlyUpdated(SavedOutfit a, SavedOutfit b) {
  final byUpdated = b.updatedAt.compareTo(a.updatedAt);
  return byUpdated != 0 ? byUpdated : a.id.compareTo(b.id);
}

/// IDs for new outfits: time-based and unique within a process.
String newSavedOutfitId(DateTime now) {
  _idCounter = (_idCounter + 1) % 1000000;
  return 'outfit_${now.microsecondsSinceEpoch}_$_idCounter';
}

int _idCounter = 0;

import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';

/// The same garments were already recorded for that local day.
class DuplicateWearException implements Exception {
  const DuplicateWearException(this.existing);

  /// The existing record, when it could be read.
  final WearHistoryEntry? existing;

  String get message => existing == null
      ? 'Bu kombin o gün için zaten kaydedilmiş.'
      : '"${existing!.outfitName}" o gün için zaten kaydedilmiş.';

  @override
  String toString() => 'DuplicateWearException(${existing?.id})';
}

enum WearBlockReason { missing, foreign, dirty }

/// The wear cannot be recorded as is (checked against the current wardrobe
/// inside the same transaction that writes it).
class WearBlockedException implements Exception {
  const WearBlockedException(this.reason, this.itemIds,
      {this.names = const []});

  final WearBlockReason reason;
  final List<String> itemIds;

  /// Names of the affected garments, when known.
  final List<String> names;

  String get message => switch (reason) {
        WearBlockReason.missing =>
          'Kombindeki bazı parçalar dolabında yok. Kayıt yapılmadı.',
        WearBlockReason.foreign =>
          'Kombindeki bazı parçaların sahipliği doğrulanamadı. Kayıt yapılmadı.',
        WearBlockReason.dirty => names.isEmpty
            ? 'Kombinde kirli parça var. Bugün için kayıt yapılmadı.'
            : 'Kirli parça var: ${names.join(', ')}. Bugün için kayıt '
                'yapılmadı.',
      };

  @override
  String toString() => 'WearBlockedException($reason, $itemIds)';
}

class WearEntryNotFoundException implements Exception {
  const WearEntryNotFoundException(this.entryId);

  final String entryId;

  String get message => 'Kullanım kaydı bulunamadı. Silinmiş olabilir.';

  @override
  String toString() => 'WearEntryNotFoundException($entryId)';
}

/// Cursor for [WearHistoryRepository.listWearHistory] (newest first).
class WearPageCursor {
  const WearPageCursor({required this.wornAtMs, required this.entryId});

  final int wornAtMs;
  final String entryId;
}

class WearPage {
  const WearPage({required this.entries, this.next});

  final List<WearHistoryEntry> entries;

  /// `null` when there are no more entries.
  final WearPageCursor? next;
}

class RecordWearResult {
  const RecordWearResult({
    required this.entry,
    required this.garments,
    this.alreadyRecorded = false,
  });

  final WearHistoryEntry entry;

  /// The entry's garments after the write (counters, laundry).
  final List<ClothingItem> garments;

  /// The same request (same entry ID) had already been stored: a safe
  /// retry, nothing was written twice.
  final bool alreadyRecorded;
}

class RemoveWearResult {
  const RemoveWearResult({
    required this.entryId,
    required this.garments,
    this.restoredCleanIds = const <String>[],
    this.wasPresent = true,
  });

  final String entryId;

  /// Updated garments (counters; laundry for undo).
  final List<ClothingItem> garments;

  /// Garments put back to clean by an undo.
  final List<String> restoredCleanIds;

  /// `false` when the entry was already gone (idempotent repeat).
  final bool wasPresent;
}

/// Wear history persistence, scoped per owner.
///
/// Recording, undoing and deleting change the history entry, its
/// duplicate-guard key and the garments' counters/laundry together:
/// either everything is written or nothing is.
abstract class WearHistoryRepository {
  /// Writes [entry] and updates its garments. With [requireClean], every
  /// garment must be clean (today's wear); [WearHistoryEntry.dirtyItemIds]
  /// are moved to the laundry. Repeating the same entry ID is a no-op that
  /// returns the stored record.
  Future<RecordWearResult> recordWear(
    WearHistoryEntry entry, {
    required bool requireClean,
  });

  Future<WearHistoryEntry?> getWearEntry(String ownerId, String entryId);

  /// Newest first, [limit] per page.
  /// Newest first, paged with [after]. With [clothingItemId] or [outfitId]
  /// only that garment's / outfit's records are listed (cursor paging, no
  /// upper limit for the user).
  Future<WearPage> listWearHistory(
    String ownerId, {
    int limit = 20,
    WearPageCursor? after,
    String? clothingItemId,
    String? outfitId,
  });

  /// Entries whose local date is in [fromLocalDate]..[toLocalDate]
  /// (inclusive, `yyyy-MM-dd`), newest first.
  Future<List<WearHistoryEntry>> getWearHistoryByDate(
    String ownerId, {
    required String fromLocalDate,
    required String toLocalDate,
  });

  Future<List<WearHistoryEntry>> getWearHistoryByGarment(
    String ownerId,
    String clothingItemId, {
    int limit = 20,
  });

  Future<List<WearHistoryEntry>> getWearHistoryByOutfit(
    String ownerId,
    String outfitId, {
    int limit = 20,
  });

  Future<WearHistoryEntry> updateWearNotes(
    String ownerId,
    String entryId,
    String? notes,
  );

  /// Removes a record from history; counters follow, laundry stays as is.
  Future<RemoveWearResult> deleteWearEntry(String ownerId, String entryId);

  /// Reverts a just-made record: removes it and puts back to clean only the
  /// garments this record dirtied and nothing changed since.
  Future<RemoveWearResult> undoWear(String ownerId, String entryId);

  Future<int> countWearEntries(String ownerId);
}

/// Shared garment arithmetic so both implementations behave identically.
abstract final class WearGarmentUpdates {
  /// Counters (+1, latest date) and, for [WearHistoryEntry.dirtyItemIds],
  /// laundry → dirty tagged with the entry ID.
  static ClothingItem applyWear(
    ClothingItem item,
    WearHistoryEntry entry,
    DateTime now,
  ) {
    final last = item.lastWornAt;
    final dirty = entry.dirtyItemIds.contains(item.id);
    return item.copyWith(
      wearCount: item.wearCount + 1,
      lastWornAt:
          last == null || entry.wornAt.isAfter(last) ? entry.wornAt : last,
      lastWearEntryId: entry.id,
      laundryStatus: dirty ? LaundryStatus.dirty : null,
      laundryMutationId: dirty ? entry.id : null,
      updatedAt: _notBefore(now, item.createdAt),
    );
  }

  /// Counters −1; [fallbackLastWornAt] is the latest *other* wear of the
  /// garment. With [revertLaundry] (undo), a garment goes back to clean only
  /// if it is still dirty because of this very entry.
  static ClothingItem applyRemoval(
    ClothingItem item,
    WearHistoryEntry entry, {
    required DateTime? fallbackLastWornAt,
    required bool revertLaundry,
    required DateTime now,
  }) {
    final last = item.lastWornAt;
    final lastWasThis = last == null || !last.isAfter(entry.wornAt);
    final revert = revertLaundry && shouldRevertLaundry(item, entry);
    return item.copyWith(
      wearCount: item.wearCount > 0 ? item.wearCount - 1 : 0,
      lastWornAt: lastWasThis ? fallbackLastWornAt : last,
      clearLastWornAt: lastWasThis && fallbackLastWornAt == null,
      lastWearEntryId: entry.id,
      laundryStatus: revert ? LaundryStatus.clean : null,
      clearLaundryMutationId: revert,
      updatedAt: _notBefore(now, item.createdAt),
    );
  }

  static bool shouldRevertLaundry(ClothingItem item, WearHistoryEntry entry) =>
      entry.dirtyItemIds.contains(item.id) &&
      item.laundryStatus == LaundryStatus.dirty &&
      item.laundryMutationId == entry.id;

  /// Latest wear of each garment among [entries], excluding [excludeId].
  static Map<String, DateTime> latestWear(
    Iterable<WearHistoryEntry> entries, {
    required String excludeId,
  }) {
    final latest = <String, DateTime>{};
    for (final entry in entries) {
      if (entry.id == excludeId) continue;
      for (final id in entry.clothingItemIds) {
        final current = latest[id];
        if (current == null || entry.wornAt.isAfter(current)) {
          latest[id] = entry.wornAt;
        }
      }
    }
    return latest;
  }

  static DateTime _notBefore(DateTime value, DateTime floor) =>
      value.isBefore(floor) ? floor : value;
}

/// Newest first, then ID.
int compareWearNewestFirst(WearHistoryEntry a, WearHistoryEntry b) {
  final byTime = b.wornAt.compareTo(a.wornAt);
  return byTime != 0 ? byTime : b.id.compareTo(a.id);
}

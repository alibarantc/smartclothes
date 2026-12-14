import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';

/// On-device wear history for demo mode, isolated per owner.
///
/// Writes of one owner run one after another. A record and its garment
/// changes are written together; if the garment write fails, the history
/// write is rolled back, so no partial state is left behind.
class LocalWearHistoryRepository implements WearHistoryRepository {
  const LocalWearHistoryRepository({
    this.wardrobe = const LocalWardrobeRepository(),
    this.clock = DateTime.now,
  });

  final LocalWardrobeRepository wardrobe;
  final DateTime Function() clock;

  static final Map<String, Future<void>> _queues = <String, Future<void>>{};

  String storageKey(String ownerId) {
    validateWardrobeId(ownerId);
    return 'smartclothes.wearHistory.v1.${Uri.encodeComponent(ownerId)}';
  }

  Future<T> _serialized<T>(String ownerId, Future<T> Function() action) {
    final previous = _queues[ownerId] ?? Future<void>.value();
    final result = previous.then((_) => action());
    final done = result.then<void>((_) {}, onError: (Object _) {});
    _queues[ownerId] = done;
    done.then((_) {
      if (identical(_queues[ownerId], done)) _queues.remove(ownerId);
    });
    return result;
  }

  Future<List<WearHistoryEntry>> _read(String ownerId) async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(storageKey(ownerId));
    if (raw == null) return <WearHistoryEntry>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <WearHistoryEntry>[];
      final entries = <WearHistoryEntry>[];
      for (final value in decoded) {
        if (value is! Map<String, dynamic>) continue;
        try {
          final entry = WearHistoryEntry.fromJson(value);
          if (entry.ownerId == ownerId) entries.add(entry);
        } on FormatException {
          // Skip one damaged record instead of hiding the whole history.
        }
      }
      return entries..sort(compareWearNewestFirst);
    } on FormatException {
      return <WearHistoryEntry>[];
    }
  }

  /// Writes history and garments together; restores history on failure.
  Future<void> _commit(
    String ownerId,
    List<WearHistoryEntry> entries,
    List<ClothingItem> changedGarments,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    final historyKey = storageKey(ownerId);
    final previousHistory = preferences.getString(historyKey);
    if (!await preferences.setString(historyKey,
        jsonEncode(entries.map((entry) => entry.toJson()).toList()))) {
      throw StateError('Kullanım geçmişi cihazda kaydedilemedi');
    }
    if (changedGarments.isEmpty) return;
    try {
      final items = await wardrobe.listItems(ownerId);
      final byId = {for (final item in changedGarments) item.id: item};
      final merged = [for (final item in items) byId[item.id] ?? item];
      final saved = await preferences.setString(
        wardrobe.storageKey(ownerId),
        jsonEncode(merged.map((item) => item.toJson()).toList()),
      );
      if (!saved) throw StateError('Kıyafetler cihazda güncellenemedi');
    } catch (_) {
      if (previousHistory == null) {
        await preferences.remove(historyKey);
      } else {
        await preferences.setString(historyKey, previousHistory);
      }
      rethrow;
    }
  }

  @override
  Future<RecordWearResult> recordWear(
    WearHistoryEntry entry, {
    required bool requireClean,
  }) {
    entry.validate();
    return _serialized(entry.ownerId, () async {
      final owner = entry.ownerId;
      final entries = await _read(owner);
      final items = await wardrobe.listItems(owner);
      final byId = {for (final item in items) item.id: item};

      for (final existing in entries) {
        if (existing.id == entry.id) {
          // Same request again (retry): nothing new is written.
          return RecordWearResult(
            entry: existing,
            garments: [
              for (final id in existing.clothingItemIds)
                if (byId[id] != null) byId[id]!,
            ],
            alreadyRecorded: true,
          );
        }
      }
      for (final existing in entries) {
        if (existing.dedupeKey == entry.dedupeKey) {
          throw DuplicateWearException(existing);
        }
      }
      final garments = _checkGarments(entry, byId, requireClean);
      final now = clock().toUtc();
      final updated = [
        for (final item in garments)
          WearGarmentUpdates.applyWear(item, entry, now),
      ];
      await _commit(owner, [...entries, entry], updated);
      return RecordWearResult(entry: entry, garments: updated);
    });
  }

  static List<ClothingItem> _checkGarments(
    WearHistoryEntry entry,
    Map<String, ClothingItem> byId,
    bool requireClean,
  ) {
    final missing = entry.clothingItemIds.where((id) => byId[id] == null);
    if (missing.isNotEmpty) {
      throw WearBlockedException(WearBlockReason.missing, missing.toList());
    }
    final garments = [for (final id in entry.clothingItemIds) byId[id]!];
    final foreign = garments.where((item) => item.ownerId != entry.ownerId);
    if (foreign.isNotEmpty) {
      throw WearBlockedException(
          WearBlockReason.foreign, foreign.map((item) => item.id).toList());
    }
    if (requireClean) {
      final dirty = garments
          .where((item) => item.laundryStatus == LaundryStatus.dirty)
          .toList();
      if (dirty.isNotEmpty) {
        throw WearBlockedException(
          WearBlockReason.dirty,
          dirty.map((item) => item.id).toList(),
          names: dirty.map((item) => item.name).toList(),
        );
      }
    }
    return garments;
  }

  @override
  Future<WearHistoryEntry?> getWearEntry(String ownerId, String entryId) async {
    for (final entry in await _read(ownerId)) {
      if (entry.id == entryId) return entry;
    }
    return null;
  }

  @override
  Future<WearPage> listWearHistory(
    String ownerId, {
    int limit = 20,
    WearPageCursor? after,
    String? clothingItemId,
    String? outfitId,
  }) async {
    var entries = await _read(ownerId);
    if (clothingItemId != null) {
      entries = entries
          .where((entry) => entry.clothingItemIds.contains(clothingItemId))
          .toList();
    }
    if (outfitId != null) {
      entries = entries.where((entry) => entry.outfitId == outfitId).toList();
    }
    if (after != null) {
      entries = entries.where((entry) {
        final ms = entry.wornAt.millisecondsSinceEpoch;
        return ms < after.wornAtMs ||
            (ms == after.wornAtMs && entry.id.compareTo(after.entryId) < 0);
      }).toList();
    }
    final page = entries.take(limit).toList();
    final hasMore = entries.length > limit;
    return WearPage(
      entries: page,
      next: hasMore
          ? WearPageCursor(
              wornAtMs: page.last.wornAt.millisecondsSinceEpoch,
              entryId: page.last.id)
          : null,
    );
  }

  @override
  Future<List<WearHistoryEntry>> getWearHistoryByDate(
    String ownerId, {
    required String fromLocalDate,
    required String toLocalDate,
  }) async =>
      (await _read(ownerId))
          .where((entry) =>
              entry.localDate.compareTo(fromLocalDate) >= 0 &&
              entry.localDate.compareTo(toLocalDate) <= 0)
          .toList();

  @override
  Future<List<WearHistoryEntry>> getWearHistoryByGarment(
    String ownerId,
    String clothingItemId, {
    int limit = 20,
  }) async =>
      (await _read(ownerId))
          .where((entry) => entry.clothingItemIds.contains(clothingItemId))
          .take(limit)
          .toList();

  @override
  Future<List<WearHistoryEntry>> getWearHistoryByOutfit(
    String ownerId,
    String outfitId, {
    int limit = 20,
  }) async =>
      (await _read(ownerId))
          .where((entry) => entry.outfitId == outfitId)
          .take(limit)
          .toList();

  @override
  Future<WearHistoryEntry> updateWearNotes(
    String ownerId,
    String entryId,
    String? notes,
  ) {
    return _serialized(ownerId, () async {
      final entries = await _read(ownerId);
      final index = entries.indexWhere((entry) => entry.id == entryId);
      if (index < 0) throw WearEntryNotFoundException(entryId);
      final now = clock().toUtc();
      final current = entries[index];
      final updated = current.copyWith(
        notes: notes,
        clearNotes: notes == null || notes.trim().isEmpty,
        updatedAt: now.isBefore(current.createdAt) ? current.createdAt : now,
      );
      entries[index] = updated;
      await _commit(ownerId, entries, const <ClothingItem>[]);
      return updated;
    });
  }

  @override
  Future<RemoveWearResult> deleteWearEntry(String ownerId, String entryId) =>
      _remove(ownerId, entryId, revertLaundry: false);

  @override
  Future<RemoveWearResult> undoWear(String ownerId, String entryId) =>
      _remove(ownerId, entryId, revertLaundry: true);

  Future<RemoveWearResult> _remove(
    String ownerId,
    String entryId, {
    required bool revertLaundry,
  }) {
    validateWardrobeId(ownerId);
    return _serialized(ownerId, () async {
      final entries = await _read(ownerId);
      final index = entries.indexWhere((entry) => entry.id == entryId);
      if (index < 0) {
        // Already removed (e.g. "Geri Al" tapped twice): nothing to do.
        return RemoveWearResult(
            entryId: entryId, garments: const [], wasPresent: false);
      }
      final entry = entries[index];
      final latest = WearGarmentUpdates.latestWear(entries, excludeId: entryId);
      final items = await wardrobe.listItems(ownerId);
      final now = clock().toUtc();
      final updated = <ClothingItem>[];
      final restored = <String>[];
      for (final item in items) {
        if (!entry.clothingItemIds.contains(item.id)) continue;
        if (revertLaundry &&
            WearGarmentUpdates.shouldRevertLaundry(item, entry)) {
          restored.add(item.id);
        }
        updated.add(WearGarmentUpdates.applyRemoval(
          item,
          entry,
          fallbackLastWornAt: latest[item.id],
          revertLaundry: revertLaundry,
          now: now,
        ));
      }
      await _commit(ownerId, [...entries]..removeAt(index), updated);
      return RemoveWearResult(
        entryId: entryId,
        garments: updated,
        restoredCleanIds: restored,
      );
    });
  }

  @override
  Future<int> countWearEntries(String ownerId) async =>
      (await _read(ownerId)).length;
}

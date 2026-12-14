import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:smartclothes/core/services/firebase/firestore_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';

/// Cloud wear history:
///
/// ```
/// users/{uid}/wearHistory/{entryId}     the record
/// users/{uid}/wearKeys/w-{date}-{fp}    { entryId }  one per garment set/day
/// users/{uid}/wardrobeItems/{itemId}    wearCount, lastWornAt, laundry…
/// ```
///
/// Record, undo and delete each run in one transaction that reads the
/// entry, its key and the garments and writes all of them, so the history
/// and the garments can never disagree. `firestore.rules` enforce the same
/// pairing (entry ↔ key, counter ↔ entry existence, garment ownership).
class FirestoreWearHistoryRepository implements WearHistoryRepository {
  const FirestoreWearHistoryRepository({
    FirebaseFirestore? firestore,
    DateTime Function()? clock,
  })  : _firestore = firestore,
        _clock = clock;

  final FirebaseFirestore? _firestore;
  final DateTime Function()? _clock;

  static const String historyCollection = 'wearHistory';
  static const String keysCollection = 'wearKeys';

  DateTime _now() => (_clock ?? DateTime.now)().toUtc();

  FirebaseFirestore get _db {
    final instance = _firestore ?? FirestoreService.instance;
    if (instance == null) {
      throw StateError(
          'Firebase bağlantısı yok; kullanım geçmişi kullanılamıyor.');
    }
    return instance;
  }

  DocumentReference<Map<String, dynamic>> _user(String ownerId) {
    validateWardrobeId(ownerId);
    return _db.collection('users').doc(ownerId);
  }

  CollectionReference<Map<String, dynamic>> _history(String ownerId) =>
      _user(ownerId).collection(historyCollection);

  DocumentReference<Map<String, dynamic>> _entry(String ownerId, String id) {
    validateWardrobeId(id);
    return _history(ownerId).doc(id);
  }

  DocumentReference<Map<String, dynamic>> _key(String ownerId, String key) =>
      _user(ownerId).collection(keysCollection).doc(key);

  DocumentReference<Map<String, dynamic>> _garment(String ownerId, String id) =>
      _user(ownerId).collection('wardrobeItems').doc(id);

  WearHistoryEntry? _parse(
      DocumentSnapshot<Map<String, dynamic>> snapshot, String ownerId) {
    final data = snapshot.data();
    if (data == null) return null;
    try {
      final entry = WearHistoryEntry.fromJson(data);
      if (entry.ownerId != ownerId || entry.id != snapshot.id) return null;
      return entry;
    } on FormatException {
      return null;
    }
  }

  List<WearHistoryEntry> _parseAll(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
    String ownerId,
  ) {
    final entries = <WearHistoryEntry>[];
    for (final document in documents) {
      final entry = _parse(document, ownerId);
      if (entry != null) entries.add(entry);
    }
    return entries;
  }

  ClothingItem? _garmentFrom(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();
    if (data == null) return null;
    try {
      return ClothingItem.fromJson(data);
    } on FormatException {
      return null;
    }
  }

  /// Only the fields a wear changes, so concurrent unrelated edits of the
  /// garment (name, photo…) are not overwritten.
  static Map<String, Object?> _usageFields(ClothingItem item) => {
        'wearCount': item.wearCount,
        'lastWornAt': item.lastWornAt == null
            ? FieldValue.delete()
            : item.lastWornAt!.millisecondsSinceEpoch,
        'lastWearEntryId': item.lastWearEntryId,
        'laundryStatus': item.laundryStatus.name,
        'laundryMutationId': item.laundryMutationId ?? FieldValue.delete(),
        'updatedAt': item.updatedAt.millisecondsSinceEpoch,
      };

  @override
  Future<RecordWearResult> recordWear(
    WearHistoryEntry entry, {
    required bool requireClean,
  }) async {
    entry.validate();
    final owner = entry.ownerId;
    final entryRef = _entry(owner, entry.id);
    final keyRef = _key(owner, entry.dedupeKey);
    final outcome = await _db.runTransaction<Object>((transaction) async {
      final stored = await transaction.get(entryRef);
      if (stored.exists) {
        // A retry of a write that already succeeded: idempotent.
        final existing = _parse(stored, owner);
        if (existing == null) {
          return StateError('Kullanım kaydı okunamadı.');
        }
        final garments = <ClothingItem>[];
        for (final id in existing.clothingItemIds) {
          final item = _garmentFrom(await transaction.get(_garment(owner, id)));
          if (item != null) garments.add(item);
        }
        return RecordWearResult(
            entry: existing, garments: garments, alreadyRecorded: true);
      }
      final key = await transaction.get(keyRef);
      final claimedBy = key.data()?['entryId'];
      if (key.exists && claimedBy is String) return _Duplicate(claimedBy);

      final garments = <ClothingItem>[];
      final missing = <String>[];
      for (final id in entry.clothingItemIds) {
        final item = _garmentFrom(await transaction.get(_garment(owner, id)));
        if (item == null) {
          missing.add(id);
        } else {
          garments.add(item);
        }
      }
      if (missing.isNotEmpty) {
        return WearBlockedException(WearBlockReason.missing, missing);
      }
      final foreign = garments.where((item) => item.ownerId != owner);
      if (foreign.isNotEmpty) {
        return WearBlockedException(
            WearBlockReason.foreign, foreign.map((e) => e.id).toList());
      }
      if (requireClean) {
        final dirty = garments
            .where((item) => item.laundryStatus == LaundryStatus.dirty)
            .toList();
        if (dirty.isNotEmpty) {
          return WearBlockedException(
            WearBlockReason.dirty,
            dirty.map((item) => item.id).toList(),
            names: dirty.map((item) => item.name).toList(),
          );
        }
      }

      final now = _now();
      final updated = [
        for (final item in garments)
          WearGarmentUpdates.applyWear(item, entry, now),
      ];
      transaction.set(entryRef, entry.toJson());
      transaction.set(keyRef, {'entryId': entry.id});
      for (final item in updated) {
        transaction.update(_garment(owner, item.id), _usageFields(item));
      }
      return RecordWearResult(entry: entry, garments: updated);
    });

    if (outcome is RecordWearResult) return outcome;
    if (outcome is _Duplicate) {
      throw DuplicateWearException(await getWearEntry(owner, outcome.entryId));
    }
    throw outcome;
  }

  @override
  Future<WearHistoryEntry?> getWearEntry(
          String ownerId, String entryId) async =>
      _parse(await _entry(ownerId, entryId).get(), ownerId);

  /// Uses the composite index `wornAt DESC, id DESC`.
  @override
  Future<WearPage> listWearHistory(
    String ownerId, {
    int limit = 20,
    WearPageCursor? after,
    String? clothingItemId,
    String? outfitId,
  }) async {
    Query<Map<String, dynamic>> filtered = _history(ownerId);
    if (clothingItemId != null) {
      filtered =
          filtered.where('clothingItemIds', arrayContains: clothingItemId);
    }
    if (outfitId != null) {
      filtered = filtered.where('outfitId', isEqualTo: outfitId);
    }
    final base = filtered
        .orderBy('wornAt', descending: true)
        .orderBy('id', descending: true);
    // The cursor is applied as `wornAt <= cursor` and records sharing the
    // cursor's timestamp are skipped by ID. (Equivalent to startAfter on
    // (wornAt, id), and it needs no extra read of the cursor document.)
    var extra = after == null ? 0 : 4;
    while (true) {
      final query = after == null
          ? base
          : base.where('wornAt', isLessThanOrEqualTo: after.wornAtMs);
      final requested = limit + 1 + extra;
      final snapshot = await query.limit(requested).get();
      final docs = snapshot.docs.where((doc) {
        if (after == null) return true;
        final wornAt = doc.data()['wornAt'];
        return wornAt is! int ||
            wornAt < after.wornAtMs ||
            doc.id.compareTo(after.entryId) < 0;
      }).toList();
      final exhausted = snapshot.docs.length < requested;
      if (docs.length <= limit && !exhausted && extra < 256) {
        // Many records share the cursor's timestamp: look further.
        extra *= 4;
        continue;
      }
      // One extra document tells whether another page exists.
      final hasMore = docs.length > limit;
      final pageDocs = docs.take(limit).toList();
      final lastDoc = hasMore ? pageDocs.last : null;
      return WearPage(
        entries: _parseAll(pageDocs, ownerId),
        next: lastDoc == null
            ? null
            : WearPageCursor(
                wornAtMs: lastDoc.data()['wornAt'] as int,
                entryId: lastDoc.id,
              ),
      );
    }
  }

  @override
  Future<List<WearHistoryEntry>> getWearHistoryByDate(
    String ownerId, {
    required String fromLocalDate,
    required String toLocalDate,
  }) async {
    final snapshot = await _history(ownerId)
        .where('localDate', isGreaterThanOrEqualTo: fromLocalDate)
        .where('localDate', isLessThanOrEqualTo: toLocalDate)
        .get();
    return _parseAll(snapshot.docs, ownerId)..sort(compareWearNewestFirst);
  }

  /// Uses the composite index `clothingItemIds CONTAINS, wornAt DESC, id DESC`.
  @override
  Future<List<WearHistoryEntry>> getWearHistoryByGarment(
    String ownerId,
    String clothingItemId, {
    int limit = 20,
  }) async {
    final snapshot = await _history(ownerId)
        .where('clothingItemIds', arrayContains: clothingItemId)
        .orderBy('wornAt', descending: true)
        .orderBy('id', descending: true)
        .limit(limit)
        .get();
    return _parseAll(snapshot.docs, ownerId);
  }

  /// Uses the composite index `outfitId ASC, wornAt DESC, id DESC`.
  @override
  Future<List<WearHistoryEntry>> getWearHistoryByOutfit(
    String ownerId,
    String outfitId, {
    int limit = 20,
  }) async {
    final snapshot = await _history(ownerId)
        .where('outfitId', isEqualTo: outfitId)
        .orderBy('wornAt', descending: true)
        .orderBy('id', descending: true)
        .limit(limit)
        .get();
    return _parseAll(snapshot.docs, ownerId);
  }

  @override
  Future<WearHistoryEntry> updateWearNotes(
    String ownerId,
    String entryId,
    String? notes,
  ) async {
    final ref = _entry(ownerId, entryId);
    final result =
        await _db.runTransaction<WearHistoryEntry?>((transaction) async {
      final current = _parse(await transaction.get(ref), ownerId);
      if (current == null) return null;
      final now = _now();
      final updated = current.copyWith(
        notes: notes,
        clearNotes: notes == null || notes.trim().isEmpty,
        updatedAt: now.isBefore(current.createdAt) ? current.createdAt : now,
      );
      // Only notes and updatedAt may change (enforced by the rules too).
      transaction.update(ref, {
        'notes': updated.notes,
        'updatedAt': updated.updatedAt.millisecondsSinceEpoch,
      });
      return updated;
    });
    if (result == null) throw WearEntryNotFoundException(entryId);
    return result;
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
  }) async {
    // Queries cannot run inside a transaction, so each garment's latest
    // *other* record is looked up first and the transaction verifies that
    // nothing changed in between (the garment's wear counter and the
    // fallback record). Otherwise it starts over with fresh data.
    for (var attempt = 0; attempt < _maxRemoveAttempts; attempt++) {
      final entryRef = _entry(ownerId, entryId);
      final before = _parse(await entryRef.get(), ownerId);
      if (before == null) {
        return RemoveWearResult(
            entryId: entryId, garments: const [], wasPresent: false);
      }
      final plan = await _fallbacks(ownerId, before);
      try {
        return await _db.runTransaction<RemoveWearResult>((transaction) async {
          final entry = _parse(await transaction.get(entryRef), ownerId);
          if (entry == null) {
            return RemoveWearResult(
                entryId: entryId, garments: const [], wasPresent: false);
          }
          final garments = <ClothingItem>[];
          for (final id in entry.clothingItemIds) {
            final item =
                _garmentFrom(await transaction.get(_garment(ownerId, id)));
            // A deleted garment simply has nothing left to update.
            if (item != null) garments.add(item);
          }
          // All reads before writes: confirm the fallbacks still hold.
          for (final item in garments) {
            final fallback = plan[item.id];
            if (fallback == null || fallback.wearCount != item.wearCount) {
              throw const _StaleRemoval();
            }
            final other = fallback.entryId;
            if (other != null &&
                !(await transaction.get(_entry(ownerId, other))).exists) {
              throw const _StaleRemoval();
            }
          }
          final now = _now();
          final updated = <ClothingItem>[];
          final restored = <String>[];
          for (final item in garments) {
            if (revertLaundry &&
                WearGarmentUpdates.shouldRevertLaundry(item, entry)) {
              restored.add(item.id);
            }
            updated.add(WearGarmentUpdates.applyRemoval(
              item,
              entry,
              fallbackLastWornAt: plan[item.id]!.wornAt,
              revertLaundry: revertLaundry,
              now: now,
            ));
          }
          transaction.delete(entryRef);
          transaction.delete(_key(ownerId, entry.dedupeKey));
          for (final item in updated) {
            transaction.update(_garment(ownerId, item.id), _usageFields(item));
          }
          return RemoveWearResult(
            entryId: entryId,
            garments: updated,
            restoredCleanIds: restored,
          );
        });
      } on _StaleRemoval {
        continue;
      } on FirebaseException catch (error) {
        // Another device removed the record first: its write was refused as
        // a whole (nothing was written), so this undo/delete is a no-op.
        if ((error.code == 'permission-denied' ||
                error.code == 'failed-precondition' ||
                error.code == 'aborted') &&
            !(await entryRef.get()).exists) {
          return RemoveWearResult(
              entryId: entryId, garments: const [], wasPresent: false);
        }
        rethrow;
      }
    }
    throw StateError('Kayıt şu an kaldırılamadı; tekrar dene.');
  }

  static const _maxRemoveAttempts = 5;

  /// For each garment of [entry]: its wear counter now and its latest record
  /// other than [entry]. Two newest records per garment are enough (one of
  /// them may be [entry]), so the result never depends on how often the
  /// other garments of the outfit were worn.
  Future<Map<String, _Fallback>> _fallbacks(
      String ownerId, WearHistoryEntry entry) async {
    final results = await Future.wait(entry.clothingItemIds.map((id) async {
      final garment = _garmentFrom(await _garment(ownerId, id).get());
      if (garment == null) return null;
      final latest = await _history(ownerId)
          .where('clothingItemIds', arrayContains: id)
          .orderBy('wornAt', descending: true)
          .orderBy('id', descending: true)
          .limit(2)
          .get();
      final other = _parseAll(latest.docs, ownerId)
          .where((candidate) => candidate.id != entry.id)
          .firstOrNull;
      return MapEntry(
        id,
        _Fallback(
          wearCount: garment.wearCount,
          entryId: other?.id,
          wornAt: other?.wornAt,
        ),
      );
    }));
    return Map.fromEntries(results.nonNulls);
  }

  @override
  Future<int> countWearEntries(String ownerId) async {
    final aggregate = await _history(ownerId).count().get();
    return aggregate.count ?? 0;
  }
}

class _StaleRemoval implements Exception {
  const _StaleRemoval();
}

class _Fallback {
  const _Fallback({required this.wearCount, this.entryId, this.wornAt});

  final int wearCount;
  final String? entryId;
  final DateTime? wornAt;
}

class _Duplicate {
  const _Duplicate(this.entryId);

  final String entryId;
}

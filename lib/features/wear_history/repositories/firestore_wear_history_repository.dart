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
  }) async {
    final base = _history(ownerId)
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

  /// Uses the composite index `clothingItemIds CONTAINS, wornAt DESC`.
  @override
  Future<List<WearHistoryEntry>> getWearHistoryByGarment(
    String ownerId,
    String clothingItemId, {
    int limit = 20,
  }) async {
    final snapshot = await _history(ownerId)
        .where('clothingItemIds', arrayContains: clothingItemId)
        .orderBy('wornAt', descending: true)
        .limit(limit)
        .get();
    return _parseAll(snapshot.docs, ownerId);
  }

  /// Uses the composite index `outfitId ASC, wornAt DESC`.
  @override
  Future<List<WearHistoryEntry>> getWearHistoryByOutfit(
    String ownerId,
    String outfitId, {
    int limit = 20,
  }) async {
    final snapshot = await _history(ownerId)
        .where('outfitId', isEqualTo: outfitId)
        .orderBy('wornAt', descending: true)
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
    final entryRef = _entry(ownerId, entryId);
    final before = _parse(await entryRef.get(), ownerId);
    if (before == null) {
      return RemoveWearResult(
          entryId: entryId, garments: const [], wasPresent: false);
    }
    // Latest *other* wear per garment (queries cannot run inside a
    // transaction). A wear recorded concurrently can only make this date
    // older than reality until that garment's next wear.
    final others = await _history(ownerId)
        .where('clothingItemIds', arrayContainsAny: before.clothingItemIds)
        .orderBy('wornAt', descending: true)
        .limit(50)
        .get();
    final latest = WearGarmentUpdates.latestWear(
        _parseAll(others.docs, ownerId),
        excludeId: entryId);

    return _db.runTransaction<RemoveWearResult>((transaction) async {
      final entry = _parse(await transaction.get(entryRef), ownerId);
      if (entry == null) {
        return RemoveWearResult(
            entryId: entryId, garments: const [], wasPresent: false);
      }
      final now = _now();
      final updated = <ClothingItem>[];
      final restored = <String>[];
      for (final id in entry.clothingItemIds) {
        final item = _garmentFrom(await transaction.get(_garment(ownerId, id)));
        // A deleted garment simply has nothing left to update.
        if (item == null) continue;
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
  }

  @override
  Future<int> countWearEntries(String ownerId) async {
    final aggregate = await _history(ownerId).count().get();
    return aggregate.count ?? 0;
  }
}

class _Duplicate {
  const _Duplicate(this.entryId);

  final String entryId;
}

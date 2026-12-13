import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:smartclothes/core/services/firebase/firestore_service.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/repositories/saved_outfit_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/firestore_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

/// Cloud saved outfits:
///
/// ```
/// users/{uid}/savedOutfits/{outfitId}          the outfit
/// users/{uid}/savedOutfitKeys/fp-{fingerprint}  { outfitId }
/// ```
///
/// The key document is the uniqueness guard: it is written in the same
/// transaction as the outfit, its ID is derived from the sorted garment IDs,
/// and Firestore lets only one transaction create it. Two devices saving the
/// same outfit at the same time therefore end up with one record.
/// `firestore.rules` enforce the same pairing and garment ownership.
class FirestoreSavedOutfitRepository implements SavedOutfitRepository {
  const FirestoreSavedOutfitRepository({
    FirebaseFirestore? firestore,
    WardrobeRepository? wardrobe,
  })  : _firestore = firestore,
        _wardrobe = wardrobe;

  final FirebaseFirestore? _firestore;
  final WardrobeRepository? _wardrobe;

  static const String outfitsCollection = 'savedOutfits';
  static const String keysCollection = 'savedOutfitKeys';

  static String keyDocumentId(String fingerprint) => 'fp-$fingerprint';

  FirebaseFirestore get _db {
    final instance = _firestore ?? FirestoreService.instance;
    if (instance == null) {
      throw StateError(
          'Firebase bağlantısı yok; kayıtlı kombinler kullanılamıyor.');
    }
    return instance;
  }

  WardrobeRepository get _garments =>
      _wardrobe ?? FirestoreWardrobeRepository(firestore: _firestore);

  DocumentReference<Map<String, dynamic>> _user(String ownerId) {
    validateWardrobeId(ownerId);
    return _db.collection('users').doc(ownerId);
  }

  DocumentReference<Map<String, dynamic>> _outfit(String ownerId, String id) {
    validateWardrobeId(id);
    return _user(ownerId).collection(outfitsCollection).doc(id);
  }

  DocumentReference<Map<String, dynamic>> _key(
    String ownerId,
    String fingerprint,
  ) =>
      _user(ownerId).collection(keysCollection).doc(keyDocumentId(fingerprint));

  SavedOutfit? _parse(
      DocumentSnapshot<Map<String, dynamic>> snapshot, String ownerId) {
    final data = snapshot.data();
    if (data == null) return null;
    try {
      final outfit = SavedOutfit.fromJson(data);
      if (outfit.ownerId != ownerId || outfit.id != snapshot.id) return null;
      return outfit;
    } on FormatException {
      return null;
    }
  }

  List<SavedOutfit> _parseAll(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
    String ownerId,
  ) {
    final outfits = <SavedOutfit>[];
    for (final document in documents) {
      final outfit = _parse(document, ownerId);
      if (outfit != null) outfits.add(outfit);
    }
    return outfits;
  }

  Future<void> _ensureOwnedGarments(SavedOutfit outfit) async {
    final foreign =
        foreignGarmentIds(outfit, await _garments.listItems(outfit.ownerId));
    if (foreign.isNotEmpty) throw ForeignGarmentException(foreign);
  }

  @override
  Future<SavedOutfit> createOutfit(SavedOutfit outfit) async {
    outfit.validate();
    await _ensureOwnedGarments(outfit);
    final ownerId = outfit.ownerId;
    final outfitRef = _outfit(ownerId, outfit.id);
    final keyRef = _key(ownerId, outfit.fingerprint);
    final existingId = await _db.runTransaction<String?>((transaction) async {
      final key = await transaction.get(keyRef);
      final claimedBy = key.data()?['outfitId'];
      if (key.exists && claimedBy is String) return claimedBy;
      transaction.set(outfitRef, outfit.toJson());
      transaction.set(keyRef, {'outfitId': outfit.id});
      return null;
    });
    if (existingId != null) {
      final existing = await getOutfit(ownerId, existingId);
      if (existing != null) throw DuplicateOutfitException(existing);
      throw StateError('Kombin kaydı tutarsız; lütfen tekrar dene.');
    }
    return outfit;
  }

  @override
  Future<SavedOutfit?> getOutfit(String ownerId, String outfitId) async {
    return _parse(await _outfit(ownerId, outfitId).get(), ownerId);
  }

  @override
  Future<List<SavedOutfit>> listOutfits(String ownerId) async {
    final snapshot = await _user(ownerId).collection(outfitsCollection).get();
    return _parseAll(snapshot.docs, ownerId)..sort(compareNewestFirst);
  }

  @override
  Future<SavedOutfit> updateOutfit(SavedOutfit outfit) async {
    outfit.validate();
    final ownerId = outfit.ownerId;
    final outfitRef = _outfit(ownerId, outfit.id);
    final previousSnapshot = await outfitRef.get();
    final before = _parse(previousSnapshot, ownerId);
    if (before == null) throw SavedOutfitNotFoundException(outfit.id);
    final itemsChanged = before.fingerprint != outfit.fingerprint;
    if (itemsChanged) await _ensureOwnedGarments(outfit);

    final result = await _db.runTransaction<Object>((transaction) async {
      final currentSnapshot = await transaction.get(outfitRef);
      final current = _parse(currentSnapshot, ownerId);
      if (current == null) return SavedOutfitNotFoundException(outfit.id);
      // Optimistic concurrency: only an update based on the stored revision
      // is applied; the transaction re-runs if the document changes.
      if (current.revision != outfit.revision) {
        return SavedOutfitConflictException(current);
      }
      final updated = SavedOutfit(
        id: current.id,
        ownerId: current.ownerId,
        name: outfit.name,
        clothingItemIds: outfit.clothingItemIds,
        isFavorite: outfit.isFavorite,
        source: current.source,
        createdAt: current.createdAt,
        updatedAt: outfit.updatedAt.isBefore(current.createdAt)
            ? current.createdAt
            : outfit.updatedAt,
        notes: outfit.notes,
        occasion: outfit.occasion,
        season: outfit.season,
        revision: current.revision + 1,
      );
      if (current.fingerprint != updated.fingerprint) {
        final newKeyRef = _key(ownerId, updated.fingerprint);
        final newKey = await transaction.get(newKeyRef);
        final claimedBy = newKey.data()?['outfitId'];
        if (newKey.exists && claimedBy is String && claimedBy != current.id) {
          return claimedBy;
        }
        transaction.delete(_key(ownerId, current.fingerprint));
        transaction.set(newKeyRef, {'outfitId': current.id});
      }
      transaction.set(outfitRef, updated.toJson());
      return updated;
    });

    if (result is SavedOutfit) return result;
    if (result is SavedOutfitNotFoundException) throw result;
    if (result is SavedOutfitConflictException) throw result;
    final existing = await getOutfit(ownerId, result as String);
    if (existing != null) throw DuplicateOutfitException(existing);
    throw StateError('Kombin kaydı tutarsız; lütfen tekrar dene.');
  }

  @override
  Future<void> deleteOutfit(String ownerId, String outfitId) async {
    final outfitRef = _outfit(ownerId, outfitId);
    await _db.runTransaction<void>((transaction) async {
      final current = _parse(await transaction.get(outfitRef), ownerId);
      if (current == null) {
        // Nothing to clean up beyond a possibly malformed document.
        transaction.delete(outfitRef);
        return;
      }
      transaction.delete(outfitRef);
      transaction.delete(_key(ownerId, current.fingerprint));
    });
  }

  @override
  Future<SavedOutfit> setFavorite(
    String ownerId,
    String outfitId, {
    required bool isFavorite,
  }) async {
    final outfitRef = _outfit(ownerId, outfitId);
    final result = await _db.runTransaction<SavedOutfit?>((transaction) async {
      final current = _parse(await transaction.get(outfitRef), ownerId);
      if (current == null) return null;
      final now = DateTime.now().toUtc();
      final updated = current.copyWith(
        isFavorite: isFavorite,
        updatedAt: now.isBefore(current.createdAt) ? current.createdAt : now,
        revision: current.revision + 1,
      );
      transaction.update(outfitRef, {
        'isFavorite': updated.isFavorite,
        'updatedAt': updated.updatedAt.millisecondsSinceEpoch,
        'revision': updated.revision,
      });
      return updated;
    });
    if (result == null) throw SavedOutfitNotFoundException(outfitId);
    return result;
  }

  /// Uses the composite index `isFavorite ASC, updatedAt DESC` declared in
  /// `firestore.indexes.json`.
  @override
  Future<List<SavedOutfit>> listFavorites(String ownerId) async {
    final snapshot = await _user(ownerId)
        .collection(outfitsCollection)
        .where('isFavorite', isEqualTo: true)
        .orderBy('updatedAt', descending: true)
        .get();
    return _parseAll(snapshot.docs, ownerId);
  }

  @override
  Future<SavedOutfit?> findDuplicateOutfit(
    String ownerId,
    Iterable<String> clothingItemIds, {
    String? excludeOutfitId,
  }) async {
    final fingerprint = SavedOutfit.fingerprintOf(clothingItemIds);
    final key = await _key(ownerId, fingerprint).get();
    final outfitId = key.data()?['outfitId'];
    if (outfitId is! String || outfitId == excludeOutfitId) return null;
    return getOutfit(ownerId, outfitId);
  }
}

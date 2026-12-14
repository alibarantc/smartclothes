import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:smartclothes/core/services/firebase/firestore_service.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

/// Signed-in users:
/// `users/{uid}/styleBoxWishlist/{templateId}` and
/// `users/{uid}/styleBoxFeedback/{templateId}`. Template IDs as document
/// IDs make duplicates impossible.
class FirestoreStyleBoxRepository implements StyleBoxRepository {
  const FirestoreStyleBoxRepository({
    FirebaseFirestore? firestore,
    DateTime Function()? clock,
  })  : _firestore = firestore,
        _clock = clock;

  final FirebaseFirestore? _firestore;
  final DateTime Function()? _clock;

  static const String wishlistCollection = 'styleBoxWishlist';
  static const String feedbackCollection = 'styleBoxFeedback';

  /// Millisecond precision, as stored.
  DateTime _now() => DateTime.fromMillisecondsSinceEpoch(
      (_clock ?? DateTime.now)().millisecondsSinceEpoch,
      isUtc: true);

  FirebaseFirestore get _db {
    final instance = _firestore ?? FirestoreService.instance;
    if (instance == null) {
      throw StateError('Firebase bağlantısı yok; Stil Kutusu kullanılamıyor.');
    }
    return instance;
  }

  DocumentReference<Map<String, dynamic>> _user(String ownerId) {
    validateWardrobeId(ownerId);
    return _db.collection('users').doc(ownerId);
  }

  DocumentReference<Map<String, dynamic>> _wish(String ownerId, String id) =>
      _user(ownerId).collection(wishlistCollection).doc(id);

  DocumentReference<Map<String, dynamic>> _feedback(
          String ownerId, String id) =>
      _user(ownerId).collection(feedbackCollection).doc(id);

  @override
  Future<StyleBoxUserData> load(String ownerId) async {
    final results = await Future.wait([
      _user(ownerId).collection(wishlistCollection).get(),
      _user(ownerId).collection(feedbackCollection).get(),
    ]);
    return StyleBoxUserData(
      wishlist: {
        for (final doc in results[0].docs)
          if (StyleBoxWishlistEntry.tryParse(doc.data()) case final entry?
              when entry.ownerId == ownerId && entry.templateId == doc.id)
            doc.id: entry,
      },
      feedback: {
        for (final doc in results[1].docs)
          if (StyleBoxFeedback.tryParse(doc.data()) case final entry?
              when entry.ownerId == ownerId && entry.templateId == doc.id)
            doc.id: entry,
      },
    );
  }

  @override
  Future<StyleBoxWishlistEntry> addToWishlist(
      String ownerId, String templateId) async {
    validateTemplateId(templateId);
    final ref = _wish(ownerId, templateId);
    return _db.runTransaction((transaction) async {
      final existing =
          StyleBoxWishlistEntry.tryParse((await transaction.get(ref)).data());
      if (existing != null && existing.status == 'dropped') {
        // Wanted again: back to the wishlist, shopping details kept.
        final now = _now();
        transaction.update(ref, {
          'status': 'wishlist',
          'updatedAt': now.millisecondsSinceEpoch,
        });
        return StyleBoxWishlistEntry(
            ownerId: ownerId,
            templateId: templateId,
            createdAt: existing.createdAt,
            updatedAt: now);
      }
      if (existing != null) return existing;
      final now = _now();
      final entry = StyleBoxWishlistEntry(
          ownerId: ownerId,
          templateId: templateId,
          createdAt: now,
          updatedAt: now);
      transaction.set(ref, entry.toJson());
      return entry;
    });
  }

  @override
  Future<void> removeFromWishlist(String ownerId, String templateId) {
    final ref = _wish(ownerId, templateId);
    return _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) return;
      // A purchase stays in the shopping history.
      if (snapshot.data()?['status'] == 'purchased') return;
      transaction.delete(ref);
    });
  }

  @override
  Future<StyleBoxFeedback> setFeedback(
    String ownerId,
    String templateId,
    StyleBoxFeedbackType type, {
    String? linkedClothingItemId,
  }) async {
    validateTemplateId(templateId);
    if (linkedClothingItemId != null) {
      if (type != StyleBoxFeedbackType.alreadyOwned) {
        throw const StyleBoxValidationException(
            'Kıyafet yalnızca "Zaten sahibim" ile eşleştirilebilir.');
      }
      validateWardrobeId(linkedClothingItemId);
    }
    final ref = _feedback(ownerId, templateId);
    return _db.runTransaction((transaction) async {
      if (linkedClothingItemId != null) {
        final garment = await transaction.get(_user(ownerId)
            .collection('wardrobeItems')
            .doc(linkedClothingItemId));
        if (!garment.exists) {
          throw const StyleBoxValidationException(
              'Seçilen kıyafet dolabında bulunamadı.');
        }
      }
      final previous =
          StyleBoxFeedback.tryParse((await transaction.get(ref)).data());
      final now = _now();
      final entry = StyleBoxFeedback(
        ownerId: ownerId,
        templateId: templateId,
        type: type,
        linkedClothingItemId: linkedClothingItemId,
        createdAt: previous?.createdAt ?? now,
        updatedAt: now,
      );
      final wish = await transaction.get(_wish(ownerId, templateId));
      transaction.set(ref, entry.toJson());
      // Keep entries that carry shopping data (prices, purchase…).
      final data = wish.data();
      if (wish.exists &&
          data != null &&
          StyleBoxWishlistEntry.isPlainData(data)) {
        transaction.delete(wish.reference);
      }
      return entry;
    });
  }

  @override
  Future<void> clearFeedback(String ownerId, String templateId) =>
      _feedback(ownerId, templateId).delete();
}

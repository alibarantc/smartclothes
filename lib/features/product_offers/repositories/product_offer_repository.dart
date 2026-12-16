import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:smartclothes/core/services/firebase/firestore_service.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/product_offers/models/product_offer.dart';

/// Real products for a Style Box suggestion. Read-only: offers are managed
/// outside the app (Firebase console or a server job), see
/// docs/product-offers.md.
abstract class ProductOfferRepository {
  Future<List<ProductOffer>> offersFor(String templateId);
}

/// No offers (demo mode, no Firebase, or nothing entered yet): the screen
/// then looks exactly as before.
class EmptyProductOfferRepository implements ProductOfferRepository {
  const EmptyProductOfferRepository();

  @override
  Future<List<ProductOffer>> offersFor(String templateId) async => const [];
}

/// Reads `productOffers` (top-level, readable by signed-in users only) and
/// keeps the valid ones. Results are cached for [cacheFor] per template.
class FirestoreProductOfferRepository implements ProductOfferRepository {
  FirestoreProductOfferRepository(this._firestore, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final FirebaseFirestore _firestore;
  final DateTime Function() _clock;
  final Map<String, (DateTime, List<ProductOffer>)> _cache = {};

  static const String collection = 'productOffers';

  /// The rules allow at most this many documents per query.
  static const int queryLimit = 20;
  static const Duration cacheFor = Duration(minutes: 10);

  @override
  Future<List<ProductOffer>> offersFor(String templateId) async {
    final cached = _cache[templateId];
    final now = _clock();
    if (cached != null && now.difference(cached.$1) < cacheFor) {
      return cached.$2;
    }
    final snapshot = await _firestore
        .collection(collection)
        .where('templateId', isEqualTo: templateId)
        .where('active', isEqualTo: true)
        .orderBy('rank')
        .limit(queryLimit)
        .get();
    final offers = <ProductOffer>[];
    for (final doc in snapshot.docs) {
      final data = Map<String, dynamic>.of(doc.data());
      final checked = data['priceCheckedAt'];
      if (checked is Timestamp) {
        data['priceCheckedAt'] = checked.toDate().toUtc();
      }
      final offer = ProductOffer.fromMap(doc.id, data);
      if (offer != null) offers.add(offer);
    }
    final selected = selectOffers(offers);
    _cache[templateId] = (now, selected);
    return selected;
  }
}

class ProductOfferRepositoryFactory {
  ProductOfferRepositoryFactory._();

  @visibleForTesting
  static ProductOfferRepository Function()? debugOverride;

  static FirestoreProductOfferRepository? _firestore;

  static ProductOfferRepository forCurrentSession({AuthService? authService}) {
    final override = debugOverride;
    if (override != null) return override();
    final auth = authService ?? AuthService.instance;
    final firestore = FirestoreService.instance;
    if (auth.isDemoMode.value ||
        auth.currentUser == null ||
        !auth.isFirebaseAvailable ||
        firestore == null) {
      return const EmptyProductOfferRepository();
    }
    return _firestore ??= FirestoreProductOfferRepository(firestore);
  }
}

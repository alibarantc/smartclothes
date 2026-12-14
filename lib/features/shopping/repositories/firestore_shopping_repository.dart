import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:smartclothes/core/services/firebase/firestore_service.dart';
import 'package:smartclothes/features/shopping/models/shopping_budget.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/models/shopping_preferences.dart';
import 'package:smartclothes/features/shopping/repositories/shopping_repository.dart';
import 'package:smartclothes/features/style_box/repositories/firestore_style_box_repository.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

/// Signed-in users:
/// * list: `users/{uid}/styleBoxWishlist/{id}` (same records as Stil Kutusu;
///   #17 records are read with defaults and upgraded on their first edit)
/// * `users/{uid}/shoppingPreferences/default`
/// * `users/{uid}/shoppingBudgets/{yyyy-MM}`
/// A purchase is a status of its list item, so it can never be counted in
/// two places.
class FirestoreShoppingRepository implements ShoppingRepository {
  const FirestoreShoppingRepository({
    FirebaseFirestore? firestore,
    DateTime Function()? clock,
  })  : _firestore = firestore,
        _clock = clock;

  final FirebaseFirestore? _firestore;
  final DateTime Function()? _clock;

  static const String preferencesCollection = 'shoppingPreferences';
  static const String budgetsCollection = 'shoppingBudgets';

  DateTime _now() => DateTime.fromMillisecondsSinceEpoch(
      (_clock ?? DateTime.now)().millisecondsSinceEpoch,
      isUtc: true);

  FirebaseFirestore get _db {
    final instance = _firestore ?? FirestoreService.instance;
    if (instance == null) {
      throw StateError('Firebase bağlantısı yok; alışveriş listesi '
          'kullanılamıyor.');
    }
    return instance;
  }

  DocumentReference<Map<String, dynamic>> _user(String ownerId) {
    validateWardrobeId(ownerId);
    return _db.collection('users').doc(ownerId);
  }

  CollectionReference<Map<String, dynamic>> _list(String ownerId) =>
      _user(ownerId).collection(FirestoreStyleBoxRepository.wishlistCollection);

  ShoppingListItem? _parse(
          DocumentSnapshot<Map<String, dynamic>> doc, String ownerId) =>
      switch (ShoppingListItem.tryParse(doc.data(), documentId: doc.id)) {
        final item? when item.ownerId == ownerId && item.id == doc.id => item,
        _ => null,
      };

  Future<ShoppingListItem> _mutate(String ownerId, String itemId,
      ShoppingListItem? Function(ShoppingListItem current) change,
      {String? requireGarment}) {
    final ref = _list(ownerId).doc(itemId);
    return _db.runTransaction((tx) async {
      if (requireGarment != null) {
        validateWardrobeId(requireGarment);
        final garment = await tx.get(
            _user(ownerId).collection('wardrobeItems').doc(requireGarment));
        if (!garment.exists) {
          throw const ShoppingValidationException(
              'Kıyafet dolabında bulunamadı.');
        }
      }
      final current = _parse(await tx.get(ref), ownerId);
      if (current == null) throw const ShoppingItemNotFoundException();
      final next = change(current);
      if (next == null) return current;
      tx.set(ref, next.toJson());
      return next;
    });
  }

  @override
  Future<ShoppingData> load(String ownerId, {required String month}) async {
    final results = await Future.wait([
      _list(ownerId).get(),
      _user(ownerId).collection(preferencesCollection).doc('default').get(),
      _user(ownerId).collection(budgetsCollection).doc(month).get(),
    ]);
    final list = results[0] as QuerySnapshot<Map<String, dynamic>>;
    final prefs = results[1] as DocumentSnapshot<Map<String, dynamic>>;
    final budget = results[2] as DocumentSnapshot<Map<String, dynamic>>;
    final limit = budget.data()?['limitMinor'];
    return ShoppingData(
      items: [
        for (final doc in list.docs)
          if (_parse(doc, ownerId) case final item?) item,
      ],
      preferences: ShoppingPreferences.fromJson(prefs.data()),
      monthBudget: limit is int && limit >= 0
          ? MonthlyBudget(month: month, limitMinor: limit)
          : null,
    );
  }

  @override
  Future<ShoppingListItem> addTemplateItem(
      String ownerId, String templateId) async {
    validateTemplateId(templateId);
    final ref = _list(ownerId).doc(templateId);
    return _db.runTransaction((tx) async {
      final existing = _parse(await tx.get(ref), ownerId);
      if (existing != null) return existing;
      final item = ShoppingListItem.forTemplate(
              ownerId: ownerId, templateId: templateId, now: _now())
          .validated();
      tx.set(ref, item.toJson());
      return item;
    });
  }

  @override
  Future<ShoppingListItem> addManualItem(ShoppingListItem item) async {
    final valid = item.validated();
    if (!valid.isManual) {
      throw const ShoppingValidationException('Geçersiz liste kaydı.');
    }
    final ref = _list(valid.ownerId).doc(valid.id);
    return _db.runTransaction((tx) async {
      final existing = _parse(await tx.get(ref), valid.ownerId);
      if (existing != null) return existing;
      tx.set(ref, valid.toJson());
      return valid;
    });
  }

  @override
  Future<ShoppingListItem> updateItem(ShoppingListItem item) => _mutate(
      item.ownerId,
      item.id,
      (current) => ShoppingMutations.edited(current, item, _now()));

  @override
  Future<ShoppingListItem> setStatus(
      String ownerId, String itemId, ShoppingStatus status) async {
    if (status == ShoppingStatus.purchased) {
      throw const ShoppingValidationException(
          'Satın alma için onay ekranını kullan.');
    }
    return _mutate(ownerId, itemId, (current) {
      if (current.status == status) return null;
      if (current.status == ShoppingStatus.purchased) {
        throw const ShoppingValidationException('Önce satın almayı geri al.');
      }
      return current.copyWith(status: status, updatedAt: _now());
    });
  }

  @override
  Future<ShoppingListItem> markPurchased(
          String ownerId, String itemId, PurchaseDetails details) =>
      _mutate(ownerId, itemId, (current) {
        if (current.status == ShoppingStatus.purchased) return null;
        return ShoppingMutations.purchased(current, details, _now());
      });

  @override
  Future<ShoppingListItem> cancelPurchase(String ownerId, String itemId) =>
      _mutate(ownerId, itemId, (current) {
        if (current.status != ShoppingStatus.purchased) return null;
        return ShoppingMutations.cancelled(current, _now());
      });

  @override
  Future<ShoppingListItem> linkGarment(
          String ownerId, String itemId, String clothingItemId) =>
      _mutate(
        ownerId,
        itemId,
        (current) => current.linkedClothingItemId == clothingItemId
            ? null
            : current.copyWith(
                linkedClothingItemId: clothingItemId, updatedAt: _now()),
        requireGarment: clothingItemId,
      );

  @override
  Future<void> deleteItem(String ownerId, String itemId) =>
      _list(ownerId).doc(itemId).delete();

  @override
  Future<ShoppingPreferences> savePreferences(
      String ownerId, ShoppingPreferences preferences) async {
    final valid = preferences.validated();
    final ref = _user(ownerId).collection(preferencesCollection).doc('default');
    await _db.runTransaction((tx) async {
      final existing = await tx.get(ref);
      final created = existing.data()?['createdAt'];
      final now = _now();
      tx.set(
          ref,
          valid.toJson(
              ownerId,
              created is int
                  ? DateTime.fromMillisecondsSinceEpoch(created, isUtc: true)
                  : now,
              now));
    });
    return valid;
  }

  @override
  Future<MonthlyBudget?> setMonthlyBudget(
      String ownerId, String month, int? limitMinor) async {
    if (!MonthlyBudget.monthPattern.hasMatch(month)) {
      throw const ShoppingValidationException('Geçersiz ay.');
    }
    final ref = _user(ownerId).collection(budgetsCollection).doc(month);
    if (limitMinor == null) {
      await ref.delete();
      return null;
    }
    if (limitMinor < 0 || limitMinor > maxAmountMinor) {
      throw const ShoppingValidationException('Geçersiz bütçe tutarı.');
    }
    await _db.runTransaction((tx) async {
      final existing = await tx.get(ref);
      final created = existing.data()?['createdAt'];
      final now = _now().millisecondsSinceEpoch;
      tx.set(ref, {
        'ownerId': ownerId,
        'month': month,
        'limitMinor': limitMinor,
        'currencyCode': defaultCurrency,
        'createdAt': created is int ? created : now,
        'updatedAt': now,
      });
    });
    return MonthlyBudget(month: month, limitMinor: limitMinor);
  }

  /// Uses the composite index `status ASC, purchasedAt DESC, id DESC`.
  @override
  Future<PurchasePage> listPurchases(String ownerId,
      {int limit = 20, (int, String)? after}) async {
    final purchases = _list(ownerId)
        .where('status', isEqualTo: ShoppingStatus.purchased.name);
    final newestFirst = purchases
        .orderBy('purchasedAt', descending: true)
        .orderBy('id', descending: true);
    final pageSize = limit + 1;
    final docs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    if (after != null) {
      // Finish the cursor's timestamp before moving to earlier purchases.
      final ties = await purchases
          .where('purchasedAt', isEqualTo: after.$1)
          .where('id', isLessThan: after.$2)
          .orderBy('id', descending: true)
          .limit(pageSize)
          .get();
      docs.addAll(ties.docs);
    }
    if (docs.length < pageSize) {
      final older = after == null
          ? newestFirst
          : newestFirst.where('purchasedAt', isLessThan: after.$1);
      final snapshot = await older.limit(pageSize - docs.length).get();
      docs.addAll(snapshot.docs);
    }
    final items = [
      for (final doc in docs)
        if (_parse(doc, ownerId) case final item?) item,
    ];
    final page = items.take(limit).toList();
    return PurchasePage(
      items: page,
      nextCursor: items.length > limit
          ? (page.last.purchasedAt!.millisecondsSinceEpoch, page.last.id)
          : null,
    );
  }
}

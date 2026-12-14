import 'dart:math';

import 'package:smartclothes/features/shopping/models/shopping_budget.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/models/shopping_preferences.dart';

/// What the assistant needs for one account and month.
class ShoppingData {
  const ShoppingData({
    required this.items,
    required this.preferences,
    this.monthBudget,
  });

  static const ShoppingData empty =
      ShoppingData(items: [], preferences: ShoppingPreferences());

  /// The whole list (Stil Kutusu wishlist entries and manual items).
  final List<ShoppingListItem> items;
  final ShoppingPreferences preferences;
  final MonthlyBudget? monthBudget;
}

/// One page of purchases, newest first.
class PurchasePage {
  const PurchasePage({required this.items, this.nextCursor});

  final List<ShoppingListItem> items;

  /// `(purchasedAtMs, id)` of the last item when more exist.
  final (int, String)? nextCursor;
}

class ShoppingItemNotFoundException implements Exception {
  const ShoppingItemNotFoundException();

  @override
  String toString() => 'Liste kaydı bulunamadı.';
}

/// Purchase details entered in the confirmation sheet.
class PurchaseDetails {
  const PurchaseDetails({
    required this.purchasedAt,
    this.actualPriceMinor,
    this.retailerId,
    this.brand,
    this.size,
    this.notes,
  });

  final DateTime purchasedAt;
  final int? actualPriceMinor;
  final String? retailerId;
  final String? brand;
  final String? size;
  final String? notes;
}

String newManualItemId([Random? random]) {
  final r = random ?? Random.secure();
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  return 'manual-${List.generate(16, (_) => chars[r.nextInt(chars.length)]).join()}';
}

/// The shopping list lives in the Stil Kutusu wishlist records, so there
/// is one list. Preferences and monthly budgets are separate small
/// records.
abstract class ShoppingRepository {
  Future<ShoppingData> load(String ownerId, {required String month});

  /// Idempotent: a template already on the list is returned unchanged.
  Future<ShoppingListItem> addTemplateItem(String ownerId, String templateId);

  /// A product without a template ([ShoppingListItem.id] `manual-…`).
  Future<ShoppingListItem> addManualItem(ShoppingListItem item);

  /// Saves the editable details; status and purchase fields are kept.
  Future<ShoppingListItem> updateItem(ShoppingListItem item);

  /// wishlist / researching / dropped (purchases use [markPurchased]).
  Future<ShoppingListItem> setStatus(
      String ownerId, String itemId, ShoppingStatus status);

  /// Idempotent: an item that is already purchased is returned as is, so a
  /// double tap or retry never records a second purchase.
  Future<ShoppingListItem> markPurchased(
      String ownerId, String itemId, PurchaseDetails details);

  /// Undo a purchase (back to the wishlist); the garment, if any, stays.
  Future<ShoppingListItem> cancelPurchase(String ownerId, String itemId);

  /// Links a real garment of the owner (checked).
  Future<ShoppingListItem> linkGarment(
      String ownerId, String itemId, String clothingItemId);

  /// Removes the list entry only; a linked garment is never deleted.
  Future<void> deleteItem(String ownerId, String itemId);

  Future<ShoppingPreferences> savePreferences(
      String ownerId, ShoppingPreferences preferences);

  /// `null` removes the month's budget.
  Future<MonthlyBudget?> setMonthlyBudget(
      String ownerId, String month, int? limitMinor);

  Future<PurchasePage> listPurchases(String ownerId,
      {int limit = 20, (int, String)? after});
}

/// Shared write rules of both implementations.
abstract final class ShoppingMutations {
  static ShoppingListItem purchased(
      ShoppingListItem item, PurchaseDetails d, DateTime now) {
    if (d.actualPriceMinor != null &&
        (d.actualPriceMinor! < 0 || d.actualPriceMinor! > maxAmountMinor)) {
      throw const ShoppingValidationException('Geçersiz satın alma fiyatı.');
    }
    if (d.purchasedAt.isAfter(now.add(const Duration(minutes: 5)))) {
      throw const ShoppingValidationException(
          'Satın alma tarihi gelecekte olamaz.');
    }
    return ShoppingListItem(
      id: item.id,
      ownerId: item.ownerId,
      templateId: item.templateId,
      name: item.name,
      category: item.category,
      preferredColor: item.preferredColor,
      preferredSize: d.size ?? item.preferredSize,
      preferredBrand: d.brand ?? item.preferredBrand,
      preferredRetailerId: d.retailerId ?? item.preferredRetailerId,
      targetPriceMinor: item.targetPriceMinor,
      actualPriceMinor: d.actualPriceMinor,
      currencyCode: item.currencyCode,
      priority: item.priority,
      status: ShoppingStatus.purchased,
      notes: d.notes ?? item.notes,
      linkedClothingItemId: item.linkedClothingItemId,
      createdAt: item.createdAt,
      updatedAt: now,
      purchasedAt: d.purchasedAt.toUtc(),
    ).validated();
  }

  static ShoppingListItem cancelled(ShoppingListItem item, DateTime now) =>
      ShoppingListItem(
        id: item.id,
        ownerId: item.ownerId,
        templateId: item.templateId,
        name: item.name,
        category: item.category,
        preferredColor: item.preferredColor,
        preferredSize: item.preferredSize,
        preferredBrand: item.preferredBrand,
        preferredRetailerId: item.preferredRetailerId,
        targetPriceMinor: item.targetPriceMinor,
        currencyCode: item.currencyCode,
        priority: item.priority,
        status: ShoppingStatus.wishlist,
        notes: item.notes,
        linkedClothingItemId: item.linkedClothingItemId,
        createdAt: item.createdAt,
        updatedAt: now,
      );

  /// New details on top of the stored item (status/purchase kept).
  static ShoppingListItem edited(
          ShoppingListItem stored, ShoppingListItem edit, DateTime now) =>
      stored
          .withDetails(
            name: edit.name,
            category: edit.category,
            preferredColor: edit.preferredColor,
            preferredSize: edit.preferredSize,
            preferredBrand: edit.preferredBrand,
            preferredRetailerId: edit.preferredRetailerId,
            targetPriceMinor: edit.targetPriceMinor,
            priority: edit.priority,
            notes: edit.notes,
            updatedAt: now,
          )
          .validated();
}

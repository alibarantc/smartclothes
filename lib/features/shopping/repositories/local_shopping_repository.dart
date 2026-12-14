import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/shopping/models/shopping_budget.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/models/shopping_preferences.dart';
import 'package:smartclothes/features/shopping/repositories/shopping_repository.dart';
import 'package:smartclothes/features/style_box/repositories/local_style_box_repository.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

/// Demo mode. List items are the Stil Kutusu wishlist maps (same storage
/// and write queue); preferences and budgets have their own key.
class LocalShoppingRepository implements ShoppingRepository {
  const LocalShoppingRepository({
    this.wardrobe = const LocalWardrobeRepository(),
    DateTime Function()? clock,
  }) : _clock = clock;

  final WardrobeRepository wardrobe;
  final DateTime Function()? _clock;

  DateTime _now() => DateTime.fromMillisecondsSinceEpoch(
      (_clock ?? DateTime.now)().millisecondsSinceEpoch,
      isUtc: true);

  static String settingsKey(String ownerId) {
    validateWardrobeId(ownerId);
    return 'smartclothes.shopping.v1.${Uri.encodeComponent(ownerId)}';
  }

  Future<Map<String, dynamic>> _settings(String ownerId) async {
    final raw =
        (await SharedPreferences.getInstance()).getString(settingsKey(ownerId));
    if (raw == null) return <String, dynamic>{};
    try {
      final json = jsonDecode(raw);
      return json is Map<String, dynamic> ? json : <String, dynamic>{};
    } on FormatException {
      return <String, dynamic>{};
    }
  }

  Future<void> _saveSettings(String ownerId, Map<String, dynamic> data) async {
    final ok = await (await SharedPreferences.getInstance())
        .setString(settingsKey(ownerId), jsonEncode(data));
    if (!ok) throw StateError('Alışveriş tercihi kaydedilemedi.');
  }

  List<ShoppingListItem> _items(
      String ownerId, List<Map<String, dynamic>> maps) {
    final byId = <String, ShoppingListItem>{};
    for (final map in maps) {
      final id = (map['id'] ?? map['templateId']) as Object?;
      if (id is! String) continue;
      final item = ShoppingListItem.tryParse(map, documentId: id);
      if (item != null && item.ownerId == ownerId) byId[item.id] = item;
    }
    return byId.values.toList();
  }

  int _indexOf(List<Map<String, dynamic>> maps, String itemId) =>
      maps.indexWhere((m) => (m['id'] ?? m['templateId']) == itemId);

  /// Read, change one item, write — under the shared queue.
  Future<ShoppingListItem> _mutate(String ownerId, String itemId,
      ShoppingListItem? Function(ShoppingListItem current) change) {
    return StyleBoxLocalStore.serialized(ownerId, () async {
      final data = await StyleBoxLocalStore.read(ownerId);
      final maps = data['wishlist']!;
      final index = _indexOf(maps, itemId);
      if (index < 0) throw const ShoppingItemNotFoundException();
      final current =
          ShoppingListItem.tryParse(maps[index], documentId: itemId);
      if (current == null || current.ownerId != ownerId) {
        throw const ShoppingItemNotFoundException();
      }
      final next = change(current);
      if (next == null) return current; // nothing to do (idempotent)
      maps[index] = next.toJson();
      await StyleBoxLocalStore.write(ownerId, data);
      return next;
    });
  }

  @override
  Future<ShoppingData> load(String ownerId, {required String month}) async {
    final data = await StyleBoxLocalStore.read(ownerId);
    final settings = await _settings(ownerId);
    final budgets = settings['budgets'];
    final limit = budgets is Map ? budgets[month] : null;
    return ShoppingData(
      items: _items(ownerId, data['wishlist']!),
      preferences: ShoppingPreferences.fromJson(
          settings['preferences'] as Map<String, dynamic>?),
      monthBudget: limit is int && limit >= 0
          ? MonthlyBudget(month: month, limitMinor: limit)
          : null,
    );
  }

  @override
  Future<ShoppingListItem> addTemplateItem(
      String ownerId, String templateId) async {
    validateTemplateId(templateId);
    return StyleBoxLocalStore.serialized(ownerId, () async {
      final data = await StyleBoxLocalStore.read(ownerId);
      final maps = data['wishlist']!;
      final index = _indexOf(maps, templateId);
      if (index >= 0) {
        final existing =
            ShoppingListItem.tryParse(maps[index], documentId: templateId);
        if (existing != null) return existing;
      }
      final item = ShoppingListItem.forTemplate(
              ownerId: ownerId, templateId: templateId, now: _now())
          .validated();
      maps.add(item.toJson());
      await StyleBoxLocalStore.write(ownerId, data);
      return item;
    });
  }

  @override
  Future<ShoppingListItem> addManualItem(ShoppingListItem item) async {
    final valid = item.validated();
    if (!valid.isManual) {
      throw const ShoppingValidationException('Geçersiz liste kaydı.');
    }
    return StyleBoxLocalStore.serialized(valid.ownerId, () async {
      final data = await StyleBoxLocalStore.read(valid.ownerId);
      final maps = data['wishlist']!;
      if (_indexOf(maps, valid.id) >= 0) {
        return ShoppingListItem.tryParse(maps[_indexOf(maps, valid.id)],
            documentId: valid.id)!;
      }
      maps.add(valid.toJson());
      await StyleBoxLocalStore.write(valid.ownerId, data);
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
      String ownerId, String itemId, ShoppingStatus status) {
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
      String ownerId, String itemId, String clothingItemId) async {
    final owned = await wardrobe.listItems(ownerId);
    if (!owned.any((g) => g.id == clothingItemId && g.ownerId == ownerId)) {
      throw const ShoppingValidationException('Kıyafet dolabında bulunamadı.');
    }
    return _mutate(ownerId, itemId, (current) {
      if (current.linkedClothingItemId == clothingItemId) return null;
      return current.copyWith(
          linkedClothingItemId: clothingItemId, updatedAt: _now());
    });
  }

  @override
  Future<void> deleteItem(String ownerId, String itemId) =>
      StyleBoxLocalStore.serialized(ownerId, () async {
        final data = await StyleBoxLocalStore.read(ownerId);
        final maps = data['wishlist']!;
        final before = maps.length;
        maps.removeWhere((m) => (m['id'] ?? m['templateId']) == itemId);
        if (maps.length != before) {
          await StyleBoxLocalStore.write(ownerId, data);
        }
      });

  @override
  Future<ShoppingPreferences> savePreferences(
      String ownerId, ShoppingPreferences preferences) async {
    final valid = preferences.validated();
    return StyleBoxLocalStore.serialized(ownerId, () async {
      final settings = await _settings(ownerId);
      final now = _now();
      settings['preferences'] = valid.toJson(ownerId, now, now);
      await _saveSettings(ownerId, settings);
      return valid;
    });
  }

  @override
  Future<MonthlyBudget?> setMonthlyBudget(
      String ownerId, String month, int? limitMinor) async {
    if (!MonthlyBudget.monthPattern.hasMatch(month)) {
      throw const ShoppingValidationException('Geçersiz ay.');
    }
    if (limitMinor != null && (limitMinor < 0 || limitMinor > maxAmountMinor)) {
      throw const ShoppingValidationException('Geçersiz bütçe tutarı.');
    }
    return StyleBoxLocalStore.serialized(ownerId, () async {
      final settings = await _settings(ownerId);
      final budgets = Map<String, dynamic>.from(
          settings['budgets'] is Map ? settings['budgets'] as Map : {});
      if (limitMinor == null) {
        budgets.remove(month);
      } else {
        budgets[month] = limitMinor;
      }
      settings['budgets'] = budgets;
      await _saveSettings(ownerId, settings);
      return limitMinor == null
          ? null
          : MonthlyBudget(month: month, limitMinor: limitMinor);
    });
  }

  @override
  Future<PurchasePage> listPurchases(String ownerId,
      {int limit = 20, (int, String)? after}) async {
    final data = await StyleBoxLocalStore.read(ownerId);
    final purchases = _items(ownerId, data['wishlist']!)
        .where((i) =>
            i.status == ShoppingStatus.purchased && i.purchasedAt != null)
        .toList()
      ..sort((a, b) {
        final byDate = b.purchasedAt!.compareTo(a.purchasedAt!);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
    final rest = after == null
        ? purchases
        : purchases.where((i) {
            final ms = i.purchasedAt!.millisecondsSinceEpoch;
            return ms < after.$1 ||
                (ms == after.$1 && i.id.compareTo(after.$2) < 0);
          }).toList();
    final page = rest.take(limit).toList();
    return PurchasePage(
      items: page,
      nextCursor: rest.length > limit
          ? (page.last.purchasedAt!.millisecondsSinceEpoch, page.last.id)
          : null,
    );
  }
}

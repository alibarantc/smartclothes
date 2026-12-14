import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

enum ShoppingStatus { wishlist, researching, purchased, dropped }

enum ShoppingPriority { high, normal, low }

extension ShoppingStatusLabel on ShoppingStatus {
  String get label => switch (this) {
        ShoppingStatus.wishlist => 'İstek listesinde',
        ShoppingStatus.researching => 'Araştırılıyor',
        ShoppingStatus.purchased => 'Satın alındı',
        ShoppingStatus.dropped => 'Vazgeçildi',
      };

  bool get isActive =>
      this == ShoppingStatus.wishlist || this == ShoppingStatus.researching;
}

extension ShoppingPriorityLabel on ShoppingPriority {
  String get label => switch (this) {
        ShoppingPriority.high => 'Yüksek',
        ShoppingPriority.normal => 'Normal',
        ShoppingPriority.low => 'Düşük',
      };
}

/// Supported currencies. Amounts in different currencies are never added
/// together (no exchange rates in the app).
const Set<String> supportedCurrencies = {'TRY', 'USD', 'EUR'};
const String defaultCurrency = 'TRY';

/// Largest accepted amount: 10.000.000,00 (in minor units).
const int maxAmountMinor = 1000000000;

class ShoppingValidationException implements Exception {
  const ShoppingValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One entry of the shopping list. Stil Kutusu wishlist entries are the
/// same records (`users/{uid}/styleBoxWishlist/{id}`): an entry created by
/// Stil Kutusu has only `ownerId, templateId, createdAt, updatedAt` and is
/// read here with safe defaults. Manual entries have no template.
class ShoppingListItem {
  const ShoppingListItem({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.templateId,
    this.category,
    this.preferredColor,
    this.preferredSize,
    this.preferredBrand,
    this.preferredRetailerId,
    this.targetPriceMinor,
    this.actualPriceMinor,
    this.currencyCode = defaultCurrency,
    this.priority = ShoppingPriority.normal,
    this.status = ShoppingStatus.wishlist,
    this.notes,
    this.linkedClothingItemId,
    this.purchasedAt,
  });

  static const int maxNameLength = 80;
  static const int maxNotesLength = 500;
  static const int maxShortTextLength = 40;
  static final RegExp manualIdPattern = RegExp(r'^manual-[a-z0-9]{6,40}$');
  static final RegExp templateIdPattern = RegExp(r'^[a-z0-9-]{1,64}$');

  /// Document ID: the template ID, or `manual-…`.
  final String id;
  final String ownerId;
  final String? templateId;
  final String name;
  final ClothingCategory? category;
  final String? preferredColor;
  final String? preferredSize;
  final String? preferredBrand;
  final String? preferredRetailerId;

  /// User-entered "Hedef fiyat", in minor units (kuruş).
  final int? targetPriceMinor;

  /// User-entered "Satın alma fiyatı", in minor units.
  final int? actualPriceMinor;
  final String currencyCode;
  final ShoppingPriority priority;
  final ShoppingStatus status;
  final String? notes;
  final String? linkedClothingItemId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? purchasedAt;

  bool get isManual => templateId == null;

  /// A Stil Kutusu entry for [templateId] with defaults.
  factory ShoppingListItem.forTemplate({
    required String ownerId,
    required String templateId,
    required DateTime now,
  }) {
    final template = clothingTemplatesById[templateId];
    return ShoppingListItem(
      id: templateId,
      ownerId: ownerId,
      templateId: templateId,
      name: template?.name ?? templateId,
      category: template?.category,
      preferredColor: template?.color,
      createdAt: now,
      updatedAt: now,
    );
  }

  ShoppingListItem copyWith({
    String? name,
    ClothingCategory? category,
    String? preferredColor,
    String? preferredSize,
    String? preferredBrand,
    String? preferredRetailerId,
    int? targetPriceMinor,
    bool clearTargetPrice = false,
    int? actualPriceMinor,
    bool clearActualPrice = false,
    String? currencyCode,
    ShoppingPriority? priority,
    ShoppingStatus? status,
    String? notes,
    bool clearNotes = false,
    String? linkedClothingItemId,
    DateTime? updatedAt,
    DateTime? purchasedAt,
    bool clearPurchasedAt = false,
  }) =>
      ShoppingListItem(
        id: id,
        ownerId: ownerId,
        templateId: templateId,
        name: name ?? this.name,
        category: category ?? this.category,
        preferredColor: preferredColor ?? this.preferredColor,
        preferredSize: preferredSize ?? this.preferredSize,
        preferredBrand: preferredBrand ?? this.preferredBrand,
        preferredRetailerId: preferredRetailerId ?? this.preferredRetailerId,
        targetPriceMinor:
            clearTargetPrice ? null : targetPriceMinor ?? this.targetPriceMinor,
        actualPriceMinor:
            clearActualPrice ? null : actualPriceMinor ?? this.actualPriceMinor,
        currencyCode: currencyCode ?? this.currencyCode,
        priority: priority ?? this.priority,
        status: status ?? this.status,
        notes: clearNotes ? null : notes ?? this.notes,
        linkedClothingItemId: linkedClothingItemId ?? this.linkedClothingItemId,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        purchasedAt: clearPurchasedAt ? null : purchasedAt ?? this.purchasedAt,
      );

  /// The fields edited in the list's form; `null` clears a field.
  ShoppingListItem withDetails({
    required String name,
    required ClothingCategory? category,
    required String? preferredColor,
    required String? preferredSize,
    required String? preferredBrand,
    required String? preferredRetailerId,
    required int? targetPriceMinor,
    required ShoppingPriority priority,
    required String? notes,
    required DateTime updatedAt,
  }) =>
      ShoppingListItem(
        id: id,
        ownerId: ownerId,
        templateId: templateId,
        name: name,
        category: category,
        preferredColor: preferredColor,
        preferredSize: preferredSize,
        preferredBrand: preferredBrand,
        preferredRetailerId: preferredRetailerId,
        targetPriceMinor: targetPriceMinor,
        actualPriceMinor: actualPriceMinor,
        currencyCode: currencyCode,
        priority: priority,
        status: status,
        notes: notes,
        linkedClothingItemId: linkedClothingItemId,
        createdAt: createdAt,
        updatedAt: updatedAt,
        purchasedAt: purchasedAt,
      );

  static String? _text(String? value, int max) {
    final trimmed = value?.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.length > max) {
      throw ShoppingValidationException(
          'Metin en fazla $max karakter olabilir.');
    }
    return trimmed;
  }

  static void _amount(int? value) {
    if (value == null) return;
    if (value < 0) {
      throw const ShoppingValidationException('Fiyat negatif olamaz.');
    }
    if (value > maxAmountMinor) {
      throw const ShoppingValidationException('Tutar çok büyük.');
    }
  }

  /// Normalized copy, or [ShoppingValidationException].
  ShoppingListItem validated() {
    if (templateId != null
        ? (templateId != id || !templateIdPattern.hasMatch(id))
        : !manualIdPattern.hasMatch(id)) {
      throw const ShoppingValidationException('Geçersiz liste kaydı.');
    }
    final cleanName = _text(name, maxNameLength);
    if (cleanName == null) {
      throw const ShoppingValidationException('Ürün adı gerekli.');
    }
    _amount(targetPriceMinor);
    _amount(actualPriceMinor);
    if (!supportedCurrencies.contains(currencyCode)) {
      throw const ShoppingValidationException('Desteklenmeyen para birimi.');
    }
    if (status == ShoppingStatus.purchased && purchasedAt == null) {
      throw const ShoppingValidationException('Satın alma tarihi gerekli.');
    }
    if (status != ShoppingStatus.purchased &&
        (purchasedAt != null || actualPriceMinor != null)) {
      throw const ShoppingValidationException(
          'Satın alma bilgisi yalnızca satın alınan ürünlerde olabilir.');
    }
    return ShoppingListItem(
      id: id,
      ownerId: ownerId,
      templateId: templateId,
      name: cleanName,
      category: category,
      preferredColor: _text(preferredColor, maxShortTextLength),
      preferredSize: _text(preferredSize, maxShortTextLength),
      preferredBrand: _text(preferredBrand, maxShortTextLength),
      preferredRetailerId: _text(preferredRetailerId, maxShortTextLength),
      targetPriceMinor: targetPriceMinor,
      actualPriceMinor: actualPriceMinor,
      currencyCode: currencyCode,
      priority: priority,
      status: status,
      notes: _text(notes, maxNotesLength),
      linkedClothingItemId: linkedClothingItemId,
      createdAt: createdAt,
      updatedAt: updatedAt.isBefore(createdAt) ? createdAt : updatedAt,
      purchasedAt: purchasedAt,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'ownerId': ownerId,
        'templateId': templateId,
        'name': name,
        'category': category?.name,
        'preferredColor': preferredColor,
        'preferredSize': preferredSize,
        'preferredBrand': preferredBrand,
        'preferredRetailerId': preferredRetailerId,
        'targetPriceMinor': targetPriceMinor,
        'actualPriceMinor': actualPriceMinor,
        'currencyCode': currencyCode,
        'priority': priority.name,
        'status': status.name,
        'notes': notes,
        'linkedClothingItemId': linkedClothingItemId,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
        'purchasedAt': purchasedAt?.millisecondsSinceEpoch,
      };

  /// Reads current and #17 records (missing fields → defaults). `null` for
  /// unusable data.
  static ShoppingListItem? tryParse(Map<String, dynamic>? json,
      {required String documentId}) {
    if (json == null) return null;
    T? enumOf<T extends Enum>(List<T> values, Object? name) {
      for (final value in values) {
        if (value.name == name) return value;
      }
      return null;
    }

    final owner = json['ownerId'];
    final created = json['createdAt'];
    final updated = json['updatedAt'];
    final template = json['templateId'];
    if (owner is! String || created is! int || updated is! int) return null;
    if (template != null && template is! String) return null;
    String? str(String key) => json[key] is String ? json[key] as String : null;
    int? amount(String key) {
      final value = json[key];
      return value is int && value >= 0 && value <= maxAmountMinor
          ? value
          : null;
    }

    final templateData =
        template is String ? clothingTemplatesById[template] : null;
    final category = enumOf(ClothingCategory.values, json['category']) ??
        templateData?.category;
    final name = str('name') ?? templateData?.name ?? template as String?;
    if (name == null) return null;
    final status = enumOf(ShoppingStatus.values, json['status']) ??
        ShoppingStatus.wishlist;
    final purchased = json['purchasedAt'];
    final currency = str('currencyCode');
    return ShoppingListItem(
      id: str('id') ?? documentId,
      ownerId: owner,
      templateId: template as String?,
      name: name,
      category: category,
      preferredColor: str('preferredColor') ?? templateData?.color,
      preferredSize: str('preferredSize'),
      preferredBrand: str('preferredBrand'),
      preferredRetailerId: str('preferredRetailerId'),
      targetPriceMinor: amount('targetPriceMinor'),
      actualPriceMinor: amount('actualPriceMinor'),
      currencyCode: currency != null && supportedCurrencies.contains(currency)
          ? currency
          : defaultCurrency,
      priority: enumOf(ShoppingPriority.values, json['priority']) ??
          ShoppingPriority.normal,
      status: status,
      notes: str('notes'),
      linkedClothingItemId: str('linkedClothingItemId'),
      createdAt: DateTime.fromMillisecondsSinceEpoch(created, isUtc: true),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updated, isUtc: true),
      purchasedAt: purchased is int
          ? DateTime.fromMillisecondsSinceEpoch(purchased, isUtc: true)
          : null,
    );
  }
}

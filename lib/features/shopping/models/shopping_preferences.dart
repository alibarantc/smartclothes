import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';

/// Only what the user chose explicitly. Nothing is inferred.
enum ShoppingDepartment { women, men, unisex, all, unspecified }

enum FitPreference { regular, oversize, slim, relaxed }

extension ShoppingDepartmentLabel on ShoppingDepartment {
  String get label => switch (this) {
        ShoppingDepartment.women => 'Kadın',
        ShoppingDepartment.men => 'Erkek',
        ShoppingDepartment.unisex => 'Unisex',
        ShoppingDepartment.all => 'Tümü',
        ShoppingDepartment.unspecified => 'Belirtmek istemiyorum',
      };

  /// Word added to search text, only for an explicit choice.
  String? get searchWord => switch (this) {
        ShoppingDepartment.women => 'kadın',
        ShoppingDepartment.men => 'erkek',
        ShoppingDepartment.unisex => 'unisex',
        _ => null,
      };
}

extension FitPreferenceLabel on FitPreference {
  String get label => switch (this) {
        FitPreference.regular => 'Regular',
        FitPreference.oversize => 'Oversize',
        FitPreference.slim => 'Slim',
        FitPreference.relaxed => 'Relaxed',
      };

  String get searchWord => switch (this) {
        FitPreference.regular => 'regular fit',
        FitPreference.oversize => 'oversize',
        FitPreference.slim => 'slim fit',
        FitPreference.relaxed => 'relaxed fit',
      };
}

/// Optional shopping preferences (`users/{uid}/shoppingPreferences/default`).
class ShoppingPreferences {
  const ShoppingPreferences({
    this.preferredRetailerIds = const <String>[],
    this.preferredBrands = const <String>[],
    this.avoidedBrands = const <String>[],
    this.department = ShoppingDepartment.unspecified,
    this.topSize,
    this.bottomSize,
    this.shoeSize,
    this.preferredColors = const <String>[],
    this.avoidedColors = const <String>[],
    this.fit,
    this.monthlyBudgetMinor,
    this.maxItemPriceMinor,
    this.currencyCode = defaultCurrency,
  });

  static const int maxListLength = 20;
  static const int maxEntryLength = 30;
  static const int maxSizeLength = 10;

  /// Common size inputs (custom text is also allowed).
  static const List<String> letterSizes = ['XS', 'S', 'M', 'L', 'XL', 'XXL'];

  final List<String> preferredRetailerIds;
  final List<String> preferredBrands;
  final List<String> avoidedBrands;
  final ShoppingDepartment department;
  final String? topSize;
  final String? bottomSize;
  final String? shoeSize;
  final List<String> preferredColors;
  final List<String> avoidedColors;
  final FitPreference? fit;
  final int? monthlyBudgetMinor;
  final int? maxItemPriceMinor;
  final String currencyCode;

  bool get isEmpty =>
      preferredRetailerIds.isEmpty &&
      preferredBrands.isEmpty &&
      avoidedBrands.isEmpty &&
      department == ShoppingDepartment.unspecified &&
      topSize == null &&
      bottomSize == null &&
      shoeSize == null &&
      preferredColors.isEmpty &&
      avoidedColors.isEmpty &&
      fit == null &&
      monthlyBudgetMinor == null &&
      maxItemPriceMinor == null;

  ShoppingPreferences copyWith({
    List<String>? preferredRetailerIds,
    List<String>? preferredBrands,
    List<String>? avoidedBrands,
    ShoppingDepartment? department,
    String? topSize,
    String? bottomSize,
    String? shoeSize,
    List<String>? preferredColors,
    List<String>? avoidedColors,
    FitPreference? fit,
    bool clearFit = false,
    int? monthlyBudgetMinor,
    bool clearMonthlyBudget = false,
    int? maxItemPriceMinor,
    bool clearMaxItemPrice = false,
    bool clearSizes = false,
  }) =>
      ShoppingPreferences(
        preferredRetailerIds: preferredRetailerIds ?? this.preferredRetailerIds,
        preferredBrands: preferredBrands ?? this.preferredBrands,
        avoidedBrands: avoidedBrands ?? this.avoidedBrands,
        department: department ?? this.department,
        topSize: clearSizes ? topSize : topSize ?? this.topSize,
        bottomSize: clearSizes ? bottomSize : bottomSize ?? this.bottomSize,
        shoeSize: clearSizes ? shoeSize : shoeSize ?? this.shoeSize,
        preferredColors: preferredColors ?? this.preferredColors,
        avoidedColors: avoidedColors ?? this.avoidedColors,
        fit: clearFit ? null : fit ?? this.fit,
        monthlyBudgetMinor: clearMonthlyBudget
            ? null
            : monthlyBudgetMinor ?? this.monthlyBudgetMinor,
        maxItemPriceMinor: clearMaxItemPrice
            ? null
            : maxItemPriceMinor ?? this.maxItemPriceMinor,
        currencyCode: currencyCode,
      );

  static List<String> _list(Iterable<String> values) {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in values) {
      final value = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (value.isEmpty || value.length > maxEntryLength) continue;
      if (seen.add(value.toLowerCase())) result.add(value);
      if (result.length == maxListLength) break;
    }
    return result;
  }

  static String? _size(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.length > maxSizeLength) {
      throw const ShoppingValidationException(
          'Beden en fazla 10 karakter olabilir.');
    }
    return trimmed;
  }

  ShoppingPreferences validated() {
    for (final amount in [monthlyBudgetMinor, maxItemPriceMinor]) {
      if (amount != null && (amount < 0 || amount > maxAmountMinor)) {
        throw const ShoppingValidationException('Geçersiz bütçe tutarı.');
      }
    }
    return ShoppingPreferences(
      preferredRetailerIds: _list(preferredRetailerIds),
      preferredBrands: _list(preferredBrands),
      avoidedBrands: _list(avoidedBrands),
      department: department,
      topSize: _size(topSize),
      bottomSize: _size(bottomSize),
      shoeSize: _size(shoeSize),
      preferredColors: _list(preferredColors),
      avoidedColors: _list(avoidedColors),
      fit: fit,
      monthlyBudgetMinor: monthlyBudgetMinor,
      maxItemPriceMinor: maxItemPriceMinor,
      currencyCode: currencyCode,
    );
  }

  Map<String, Object?> toJson(
          String ownerId, DateTime createdAt, DateTime updatedAt) =>
      {
        'ownerId': ownerId,
        'preferredRetailerIds': preferredRetailerIds,
        'preferredBrands': preferredBrands,
        'avoidedBrands': avoidedBrands,
        'department': department.name,
        'topSize': topSize,
        'bottomSize': bottomSize,
        'shoeSize': shoeSize,
        'preferredColors': preferredColors,
        'avoidedColors': avoidedColors,
        'fit': fit?.name,
        'monthlyBudgetMinor': monthlyBudgetMinor,
        'maxItemPriceMinor': maxItemPriceMinor,
        'currencyCode': currencyCode,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  static ShoppingPreferences fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ShoppingPreferences();
    List<String> list(String key) => json[key] is List
        ? (json[key] as List).whereType<String>().toList()
        : const [];
    String? str(String key) => json[key] is String ? json[key] as String : null;
    int? amount(String key) {
      final value = json[key];
      return value is int && value >= 0 && value <= maxAmountMinor
          ? value
          : null;
    }

    return ShoppingPreferences(
      preferredRetailerIds: list('preferredRetailerIds'),
      preferredBrands: list('preferredBrands'),
      avoidedBrands: list('avoidedBrands'),
      department: ShoppingDepartment.values
              .where((d) => d.name == json['department'])
              .firstOrNull ??
          ShoppingDepartment.unspecified,
      topSize: str('topSize'),
      bottomSize: str('bottomSize'),
      shoeSize: str('shoeSize'),
      preferredColors: list('preferredColors'),
      avoidedColors: list('avoidedColors'),
      fit: FitPreference.values.where((f) => f.name == json['fit']).firstOrNull,
      monthlyBudgetMinor: amount('monthlyBudgetMinor'),
      maxItemPriceMinor: amount('maxItemPriceMinor'),
    );
  }
}

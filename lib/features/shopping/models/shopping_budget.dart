import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// `yyyy-MM` of a local date.
String monthKeyOf(DateTime local) => '${local.year.toString().padLeft(4, '0')}-'
    '${local.month.toString().padLeft(2, '0')}';

/// A budget set for one calendar month
/// (`users/{uid}/shoppingBudgets/{yyyy-MM}`).
class MonthlyBudget {
  const MonthlyBudget({
    required this.month,
    required this.limitMinor,
    this.currencyCode = 'TRY',
  });

  static final RegExp monthPattern = RegExp(r'^[0-9]{4}-(0[1-9]|1[0-2])$');

  final String month;
  final int limitMinor;
  final String currencyCode;
}

/// Everything the budget card shows. Planned and spent amounts are kept
/// apart; unknown prices are counted, never treated as zero.
class BudgetSummary {
  const BudgetSummary({
    required this.month,
    required this.currencyCode,
    required this.limitMinor,
    required this.spentMinor,
    required this.purchasedCount,
    required this.purchasesWithoutPrice,
    required this.plannedMinor,
    required this.plannedCount,
    required this.plannedWithoutPrice,
    this.plannedInOtherCurrencies = 0,
    required this.spentByCategory,
    required this.otherCurrencyItems,
  });

  final String month;
  final String currencyCode;

  /// `null` when no budget was set.
  final int? limitMinor;

  /// Purchases this month with a known price.
  final int spentMinor;
  final int purchasedCount;
  final int purchasesWithoutPrice;

  /// Active list items with a target price.
  final int plannedMinor;
  final int plannedCount;
  final int plannedWithoutPrice;
  final int plannedInOtherCurrencies;
  final Map<ClothingCategory?, int> spentByCategory;

  /// Items priced in another currency (not added up).
  final int otherCurrencyItems;

  int? get remainingMinor =>
      limitMinor == null ? null : limitMinor! - spentMinor;

  /// How much spent + planned exceeds the budget (0 if within).
  int get overBudgetMinor {
    final limit = limitMinor;
    if (limit == null) return 0;
    final total = spentMinor + plannedMinor;
    return total > limit ? total - limit : 0;
  }

  /// 0..1 (clamped) share of the budget already spent.
  double? get spentRatio {
    final limit = limitMinor;
    if (limit == null || limit == 0) return null;
    final ratio = spentMinor / limit;
    return ratio < 0 ? 0 : (ratio > 1 ? 1 : ratio);
  }
}

import 'package:smartclothes/features/shopping/models/shopping_budget.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

class MoneyFormatException implements Exception {
  const MoneyFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Money in minor units (kuruş) and the monthly budget.
class ShoppingBudgetService {
  const ShoppingBudgetService();

  /// Parses Turkish amounts: "1.250,50" → 125050, "1250" → 125000,
  /// "1.250" → 125000, "12,5 TL" → 1250, "₺99,90" → 9990. A dot followed
  /// by 1–2 digits at the end is read as a decimal point ("12.50").
  /// Negative, malformed or too large amounts are rejected.
  static int parseMinor(String input) {
    var text = input
        .replaceAll('₺', '')
        .replaceAll(RegExp(r'\bTL\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\bTRY\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s'), '')
        .trim();
    if (text.isEmpty) {
      throw const MoneyFormatException('Tutar girilmedi.');
    }
    if (text.startsWith('-')) {
      throw const MoneyFormatException('Tutar negatif olamaz.');
    }
    String whole;
    var fraction = '';
    final turkish = RegExp(r'^(\d{1,3}(\.\d{3})+|\d+)(,(\d{1,2}))?$');
    final dotDecimal = RegExp(r'^(\d+)\.(\d{1,2})$');
    final t = turkish.firstMatch(text);
    final d = dotDecimal.firstMatch(text);
    if (t != null) {
      whole = t.group(1)!.replaceAll('.', '');
      fraction = t.group(4) ?? '';
    } else if (d != null) {
      whole = d.group(1)!;
      fraction = d.group(2)!;
    } else {
      throw const MoneyFormatException(
          'Tutar biçimi anlaşılamadı. Örnek: 1.250,50');
    }
    if (whole.length > 8) {
      throw const MoneyFormatException('Tutar çok büyük.');
    }
    final value = int.parse(whole) * 100 + int.parse(fraction.padRight(2, '0'));
    if (value > maxAmountMinor) {
      throw const MoneyFormatException('Tutar çok büyük.');
    }
    return value;
  }

  /// `1.250,50 TL` (no decimals when whole: `1.250 TL`).
  static String format(int minor, {String currencyCode = 'TRY'}) {
    final negative = minor < 0;
    final abs = minor.abs();
    final whole = abs ~/ 100;
    final cents = abs % 100;
    final digits = whole.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digits[i]);
    }
    final amount = cents == 0
        ? buffer.toString()
        : '$buffer,${cents.toString().padLeft(2, '0')}';
    final symbol = switch (currencyCode) {
      'TRY' => 'TL',
      'USD' => 'USD',
      'EUR' => 'EUR',
      _ => currencyCode,
    };
    return '${negative ? '-' : ''}$amount $symbol';
  }

  /// Summary for the local month of [now]. The budget of that month wins
  /// over the default monthly budget. Only TRY amounts are added up.
  BudgetSummary summarize({
    required List<ShoppingListItem> items,
    required DateTime now,
    MonthlyBudget? monthBudget,
    int? defaultMonthlyBudgetMinor,
    String currencyCode = defaultCurrency,
  }) {
    final local = now.toLocal();
    final month = monthKeyOf(local);
    var spent = 0;
    var purchased = 0;
    var purchasesWithoutPrice = 0;
    var planned = 0;
    var plannedCount = 0;
    var plannedWithoutPrice = 0;
    var plannedInOtherCurrencies = 0;
    var otherCurrency = 0;
    final byCategory = <ClothingCategory?, int>{};
    final seen = <String>{};
    for (final item in items) {
      // The same purchase is counted once even if listed twice.
      if (!seen.add(item.id)) continue;
      if (item.status == ShoppingStatus.purchased) {
        final at = item.purchasedAt;
        if (at == null || monthKeyOf(at.toLocal()) != month) continue;
        purchased++;
        final price = item.actualPriceMinor;
        if (price == null) {
          purchasesWithoutPrice++;
        } else if (item.currencyCode != currencyCode) {
          otherCurrency++;
        } else {
          spent += price;
          byCategory[item.category] = (byCategory[item.category] ?? 0) + price;
        }
      } else if (item.status.isActive) {
        plannedCount++;
        final price = item.targetPriceMinor;
        if (price == null) {
          plannedWithoutPrice++;
        } else if (item.currencyCode != currencyCode) {
          plannedInOtherCurrencies++;
          otherCurrency++;
        } else {
          planned += price;
        }
      }
    }
    final limit = monthBudget != null &&
            monthBudget.month == month &&
            monthBudget.currencyCode == currencyCode
        ? monthBudget.limitMinor
        : defaultMonthlyBudgetMinor;
    return BudgetSummary(
      month: month,
      currencyCode: currencyCode,
      limitMinor: limit,
      spentMinor: spent,
      purchasedCount: purchased,
      purchasesWithoutPrice: purchasesWithoutPrice,
      plannedMinor: planned,
      plannedCount: plannedCount,
      plannedWithoutPrice: plannedWithoutPrice,
      plannedInOtherCurrencies: plannedInOtherCurrencies,
      spentByCategory: Map.unmodifiable(byCategory),
      otherCurrencyItems: otherCurrency,
    );
  }

  /// "3 ürün için toplam 2.400 TL planlandı. 2 ürünün fiyatı henüz
  /// belirtilmedi."
  static String plannedSentence(BudgetSummary s) {
    if (s.plannedCount == 0) return 'Listende aktif ürün yok.';
    final priced =
        s.plannedCount - s.plannedWithoutPrice - s.plannedInOtherCurrencies;
    final parts = <String>[
      if (priced > 0)
        '$priced ürün için toplam '
            '${format(s.plannedMinor, currencyCode: s.currencyCode)} planlandı.',
      if (s.plannedWithoutPrice > 0)
        '${s.plannedWithoutPrice} ürünün fiyatı henüz belirtilmedi.',
      if (s.plannedInOtherCurrencies > 0)
        '${s.plannedInOtherCurrencies} ürünün fiyatı farklı para biriminde.',
    ];
    return parts.join(' ');
  }

  /// Whether a known price fits [maxItemPriceMinor] / remaining budget.
  /// `null` when it cannot be judged (unknown price or no limits).
  static bool? fitsBudget(ShoppingListItem item, BudgetSummary summary,
      {int? maxItemPriceMinor}) {
    final price = item.targetPriceMinor;
    if (price == null || item.currencyCode != summary.currencyCode) return null;
    final remaining = summary.remainingMinor;
    if (maxItemPriceMinor == null && remaining == null) return null;
    if (maxItemPriceMinor != null && price > maxItemPriceMinor) return false;
    if (remaining != null && price > remaining) return false;
    return true;
  }
}

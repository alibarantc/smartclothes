import 'package:flutter/foundation.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';

/// Usage of one garment.
@immutable
class GarmentUsage {
  const GarmentUsage({
    required this.item,
    required this.wearCount,
    required this.lastWornAt,
    required this.daysSinceLastWorn,
    required this.wornLast7Days,
    required this.wornLast30Days,
  });

  final ClothingItem item;

  /// All-time count (from the counter kept with the history).
  final int wearCount;
  final DateTime? lastWornAt;

  /// Whole local days since [lastWornAt]; `null` if never worn.
  final int? daysSinceLastWorn;
  final int wornLast7Days;
  final int wornLast30Days;

  bool get neverWorn => wearCount == 0;
}

/// Wardrobe-wide usage, computed from current garments plus a bounded
/// window of recent history entries (never the full history).
@immutable
class WardrobeUsageStatistics {
  const WardrobeUsageStatistics({
    required this.totalEntries,
    required this.outfitsThisMonth,
    required this.mostUsed,
    required this.leastUsed,
    required this.neverWorn,
    required this.unusedLast30Days,
    required this.categoryDistribution,
    required this.usagePercent,
    required this.garments,
  });

  static const WardrobeUsageStatistics empty = WardrobeUsageStatistics(
    totalEntries: 0,
    outfitsThisMonth: 0,
    mostUsed: <GarmentUsage>[],
    leastUsed: <GarmentUsage>[],
    neverWorn: <GarmentUsage>[],
    unusedLast30Days: <GarmentUsage>[],
    categoryDistribution: <ClothingCategory, int>{},
    usagePercent: 0,
    garments: <String, GarmentUsage>{},
  );

  /// All wear records (outfits and single garments).
  final int totalEntries;

  /// Outfit records (not single garments) dated in the current month.
  final int outfitsThisMonth;

  /// Top 5 by wear count (worn at least once).
  final List<GarmentUsage> mostUsed;

  /// Bottom 5 among garments worn at least once.
  final List<GarmentUsage> leastUsed;
  final List<GarmentUsage> neverWorn;

  /// Current garments not worn in the last 30 days (includes never worn).
  final List<GarmentUsage> unusedLast30Days;

  /// Total wears per category of current garments.
  final Map<ClothingCategory, int> categoryDistribution;

  /// Unique current garments worn in the last 30 days ÷ current garments.
  final double usagePercent;

  /// Per current garment, by ID.
  final Map<String, GarmentUsage> garments;
}

class WardrobeUsageStatisticsService {
  const WardrobeUsageStatisticsService();

  /// How far back [recentEntries] must reach: the last 30 days and the
  /// whole current month.
  static String windowStart(DateTime nowLocal) {
    final thirtyDays = DateTime(nowLocal.year, nowLocal.month, nowLocal.day)
        .subtract(const Duration(days: 30));
    final monthStart = DateTime(nowLocal.year, nowLocal.month);
    return localDateOf(
        thirtyDays.isBefore(monthStart) ? thirtyDays : monthStart);
  }

  /// Whole calendar days between two local dates.
  static int daysBetween(DateTime fromLocal, DateTime toLocal) {
    final from = DateTime.utc(fromLocal.year, fromLocal.month, fromLocal.day);
    final to = DateTime.utc(toLocal.year, toLocal.month, toLocal.day);
    return to.difference(from).inDays;
  }

  WardrobeUsageStatistics compute({
    required List<ClothingItem> wardrobe,
    required List<WearHistoryEntry> recentEntries,
    required int totalEntries,
    required DateTime now,
  }) {
    final nowLocal = now.toLocal();
    final today = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final last7Start = localDateOf(today.subtract(const Duration(days: 6)));
    final last30Start = localDateOf(today.subtract(const Duration(days: 29)));
    final monthPrefix = localDateOf(today).substring(0, 7);

    final wornLast7 = <String, int>{};
    final wornLast30 = <String, int>{};
    var outfitsThisMonth = 0;
    for (final entry in recentEntries) {
      if (entry.localDate.startsWith(monthPrefix) &&
          entry.source != WearSource.singleItem) {
        outfitsThisMonth++;
      }
      final in30 = entry.localDate.compareTo(last30Start) >= 0;
      final in7 = entry.localDate.compareTo(last7Start) >= 0;
      for (final id in entry.clothingItemIds) {
        if (in30) wornLast30[id] = (wornLast30[id] ?? 0) + 1;
        if (in7) wornLast7[id] = (wornLast7[id] ?? 0) + 1;
      }
    }

    final garments = <String, GarmentUsage>{};
    for (final item in wardrobe) {
      final last = item.lastWornAt;
      garments[item.id] = GarmentUsage(
        item: item,
        wearCount: item.wearCount,
        lastWornAt: last,
        daysSinceLastWorn:
            last == null ? null : daysBetween(last.toLocal(), nowLocal),
        wornLast7Days: wornLast7[item.id] ?? 0,
        wornLast30Days: wornLast30[item.id] ?? 0,
      );
    }
    final usages = garments.values.toList();
    int byName(GarmentUsage a, GarmentUsage b) =>
        a.item.name.compareTo(b.item.name);

    final worn = usages.where((usage) => !usage.neverWorn).toList();
    final mostUsed = [...worn]..sort((a, b) {
        final byCount = b.wearCount.compareTo(a.wearCount);
        return byCount != 0 ? byCount : byName(a, b);
      });
    final leastUsed = [...worn]..sort((a, b) {
        final byCount = a.wearCount.compareTo(b.wearCount);
        return byCount != 0 ? byCount : byName(a, b);
      });
    final distribution = <ClothingCategory, int>{};
    for (final usage in usages) {
      if (usage.wearCount == 0) continue;
      distribution[usage.item.category] =
          (distribution[usage.item.category] ?? 0) + usage.wearCount;
    }
    final usedRecently =
        usages.where((usage) => usage.wornLast30Days > 0).length;

    return WardrobeUsageStatistics(
      totalEntries: totalEntries,
      outfitsThisMonth: outfitsThisMonth,
      mostUsed: List.unmodifiable(mostUsed.take(5)),
      leastUsed: List.unmodifiable(leastUsed.take(5)),
      neverWorn: List.unmodifiable(
          usages.where((usage) => usage.neverWorn).toList()..sort(byName)),
      unusedLast30Days: List.unmodifiable(
          usages.where((usage) => usage.wornLast30Days == 0).toList()
            ..sort(byName)),
      categoryDistribution: Map.unmodifiable(distribution),
      // An empty wardrobe is 0 %, never a division by zero.
      usagePercent: usages.isEmpty ? 0 : usedRecently * 100 / usages.length,
      garments: Map.unmodifiable(garments),
    );
  }
}

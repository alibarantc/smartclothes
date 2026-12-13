import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/services/wardrobe_usage_statistics_service.dart';

import '../saved_outfits/saved_outfit_fakes.dart';
import 'wear_fakes.dart';

void main() {
  const service = WardrobeUsageStatisticsService();
  final base = basicWardrobe();
  ClothingItem byId(String id) => base.firstWhere((item) => item.id == id);

  /// Applies [entries] to the garments' counters, as the repository does.
  List<ClothingItem> withCounters(List<WearHistoryEntry> entries) => [
        for (final item in base)
          () {
            final mine =
                entries.where((e) => e.clothingItemIds.contains(item.id));
            if (mine.isEmpty) return item;
            final last = mine
                .map((e) => e.wornAt)
                .reduce((a, b) => a.isAfter(b) ? a : b);
            return item.copyWith(wearCount: mine.length, lastWornAt: last);
          }(),
      ];

  final outfit = [byId('top1'), byId('bottom1'), byId('shoe1')];
  final entries = [
    wearEntry('w1', outfit), // today
    wearEntry('w2', [byId('dress1'), byId('shoe1')],
        day: DateTime(2026, 12, 11)),
    wearEntry('w3', [byId('coat1')], day: DateTime(2026, 12, 2)),
    wearEntry('w4', outfit, day: DateTime(2026, 11, 20)),
  ];

  test('per-garment counts, last date and windows', () {
    final stats = service.compute(
      wardrobe: withCounters(entries),
      recentEntries: entries,
      totalEntries: 4,
      now: wearNow,
    );
    final shoe = stats.garments['shoe1']!;
    expect(shoe.wearCount, 3);
    expect(shoe.daysSinceLastWorn, 0);
    expect(shoe.wornLast7Days, 2);
    expect(shoe.wornLast30Days, 3);
    final coat = stats.garments['coat1']!;
    expect(coat.daysSinceLastWorn, 11);
    expect(coat.wornLast7Days, 0);
    expect(stats.garments['top2']!.neverWorn, isTrue);
  });

  test('wardrobe summary: month, top/bottom, never worn, distribution', () {
    final stats = service.compute(
      wardrobe: withCounters(entries),
      recentEntries: entries,
      totalEntries: 4,
      now: wearNow,
    );
    expect(stats.totalEntries, 4);
    // December outfits only; the single coat record is not an outfit.
    expect(stats.outfitsThisMonth, 2);
    expect(stats.mostUsed.first.item.id, 'shoe1');
    expect(stats.mostUsed.length, lessThanOrEqualTo(5));
    expect(stats.leastUsed.first.wearCount, 1);
    expect(stats.neverWorn.map((u) => u.item.id), ['acc1', 'top2']);
    expect(stats.unusedLast30Days.map((u) => u.item.id), ['acc1', 'top2']);
    expect(stats.categoryDistribution[ClothingCategory.shoes], 3);
    // 5 of 7 existing garments worn in the last 30 days.
    expect(stats.usagePercent, closeTo(5 * 100 / 7, 0.001));
  });

  test('empty wardrobe and empty history', () {
    final empty = service.compute(
        wardrobe: const [],
        recentEntries: const [],
        totalEntries: 0,
        now: wearNow);
    expect(empty.usagePercent, 0);
    expect(empty.mostUsed, isEmpty);
    final unworn = service.compute(
        wardrobe: base, recentEntries: const [], totalEntries: 0, now: wearNow);
    expect(unworn.usagePercent, 0);
    expect(unworn.neverWorn.length, base.length);
  });

  test('deleted garments do not count; their history is not lost', () {
    final wardrobe =
        withCounters(entries).where((item) => item.id != 'coat1').toList();
    final stats = service.compute(
        wardrobe: wardrobe,
        recentEntries: entries,
        totalEntries: 4,
        now: wearNow);
    expect(stats.garments.containsKey('coat1'), isFalse);
    expect(stats.totalEntries, 4);
    expect(stats.usagePercent, closeTo(4 * 100 / 6, 0.001));
  });

  test('after an undo or delete the numbers follow', () {
    final remaining = entries.where((e) => e.id != 'w1').toList();
    final stats = service.compute(
        wardrobe: withCounters(remaining),
        recentEntries: remaining,
        totalEntries: 3,
        now: wearNow);
    expect(stats.garments['top1']!.wearCount, 1);
    expect(stats.garments['top1']!.wornLast7Days, 0);
    expect(stats.outfitsThisMonth, 1);
  });

  test('window covers the last 30 days and the whole month', () {
    expect(WardrobeUsageStatisticsService.windowStart(DateTime(2026, 12, 13)),
        '2026-11-13');
    expect(WardrobeUsageStatisticsService.windowStart(DateTime(2026, 12, 31)),
        '2026-12-01');
  });
}

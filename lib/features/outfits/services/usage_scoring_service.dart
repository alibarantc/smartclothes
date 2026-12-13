import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';

/// What the engine may know about recent wearing. Built from a bounded
/// window of history plus the garments' own counters.
class WearUsageContext {
  const WearUsageContext({
    required this.today,
    required this.lastWornDayByFingerprint,
    required this.wearsLast7DaysByItem,
    required this.hasHistory,
  });

  /// Builds the context from recent entries (at least the last 7 days).
  factory WearUsageContext.fromEntries(
    Iterable<WearHistoryEntry> entries, {
    required DateTime now,
    required bool hasHistory,
  }) {
    final nowLocal = now.toLocal();
    final today = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final weekStart = localDateOf(today.subtract(const Duration(days: 6)));
    final lastByFingerprint = <String, String>{};
    final last7 = <String, int>{};
    for (final entry in entries) {
      final current = lastByFingerprint[entry.fingerprint];
      if (current == null || entry.localDate.compareTo(current) > 0) {
        lastByFingerprint[entry.fingerprint] = entry.localDate;
      }
      if (entry.localDate.compareTo(weekStart) >= 0) {
        for (final id in entry.clothingItemIds) {
          last7[id] = (last7[id] ?? 0) + 1;
        }
      }
    }
    return WearUsageContext(
      today: today,
      lastWornDayByFingerprint: lastByFingerprint,
      wearsLast7DaysByItem: last7,
      hasHistory: hasHistory,
    );
  }

  /// Local date (midnight) of "today".
  final DateTime today;

  /// Most recent local day each garment set was worn (`yyyy-MM-dd`).
  final Map<String, String> lastWornDayByFingerprint;
  final Map<String, int> wearsLast7DaysByItem;

  /// Whether the user has any wear records. Without history nothing is
  /// scored, so results stay exactly those of Commit #15.
  final bool hasHistory;
}

enum UsageSignal { longUnworn, neverWorn, lessUsedRecently }

extension UsageSignalReason on UsageSignal {
  String get reason => switch (this) {
        UsageSignal.longUnworn => 'Uzun süredir giymediğin parçalar',
        UsageSignal.neverWorn => 'Gardırobundan yeni bir alternatif',
        UsageSignal.lessUsedRecently =>
          'Son günlerde daha az kullandığın parçalar',
      };
}

class UsageScore {
  const UsageScore({required this.points, required this.signals});

  static const UsageScore neutral =
      UsageScore(points: 0, signals: <UsageSignal>{});

  final int points;
  final Set<UsageSignal> signals;
}

/// Central usage weights (see docs/wear-history.md).
abstract final class UsageScoreWeights {
  /// The same garment set, only the most recent applicable step counts.
  static const int wornToday = -20;
  static const int wornYesterday = -12;
  static const int wornWithin3Days = -6;

  /// A piece worn [frequentWearsIn7Days]+ times in the last 7 days.
  static const int frequentRecentPiece = -2;
  static const int frequentWearsIn7Days = 3;
  static const int maxPiecePenalty = -6;

  /// A piece worn before but not in [longUnwornDays] days.
  static const int unwornForLong = 3;
  static const int longUnwornDays = 30;

  /// A piece never worn (only when the user has some history).
  static const int neverWorn = 4;
  static const int maxPieceBonus = 8;
}

/// Pure, deterministic usage scoring that only reorders suggestions; it
/// never filters garments out.
class UsageScoringService {
  const UsageScoringService();

  static int _daysBetween(DateTime from, DateTime to) =>
      DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays;

  UsageScore score(List<ClothingItem> garments, WearUsageContext context) {
    if (!context.hasHistory || garments.isEmpty) return UsageScore.neutral;
    var points = 0;
    final signals = <UsageSignal>{};

    // One time penalty for the same outfit: the most recent step only.
    final fingerprint =
        WearHistoryEntry.fingerprintOf(garments.map((item) => item.id));
    final lastDay = context.lastWornDayByFingerprint[fingerprint];
    final worn = lastDay == null ? null : parseLocalDate(lastDay);
    if (worn != null) {
      final daysAgo = _daysBetween(worn, context.today);
      if (daysAgo <= 0) {
        points += UsageScoreWeights.wornToday;
      } else if (daysAgo == 1) {
        points += UsageScoreWeights.wornYesterday;
      } else if (daysAgo <= 3) {
        points += UsageScoreWeights.wornWithin3Days;
      }
    }

    var penalty = 0;
    var bonus = 0;
    var anyRecent = false;
    for (final item in garments) {
      final recentWears = context.wearsLast7DaysByItem[item.id] ?? 0;
      if (recentWears > 0) anyRecent = true;
      if (recentWears >= UsageScoreWeights.frequentWearsIn7Days) {
        penalty += UsageScoreWeights.frequentRecentPiece;
      }
      final last = item.lastWornAt;
      if (item.wearCount == 0) {
        bonus += UsageScoreWeights.neverWorn;
        signals.add(UsageSignal.neverWorn);
      } else if (last != null &&
          _daysBetween(last.toLocal(), context.today) >=
              UsageScoreWeights.longUnwornDays) {
        bonus += UsageScoreWeights.unwornForLong;
        signals.add(UsageSignal.longUnworn);
      }
    }
    points += penalty < UsageScoreWeights.maxPiecePenalty
        ? UsageScoreWeights.maxPiecePenalty
        : penalty;
    points += bonus > UsageScoreWeights.maxPieceBonus
        ? UsageScoreWeights.maxPieceBonus
        : bonus;

    // Only claimed when the user did wear something this week.
    if (!anyRecent && context.wearsLast7DaysByItem.isNotEmpty) {
      signals.add(UsageSignal.lessUsedRecently);
    }
    return UsageScore(points: points, signals: Set.unmodifiable(signals));
  }
}

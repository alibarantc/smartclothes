import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository_factory.dart';

/// Result of the "long unused" check. Only [hasUnused] with
/// [sufficient] history allows a reminder.
class UnusedCheck {
  const UnusedCheck({
    required this.sufficient,
    required this.unusedCount,
    this.reason,
  });

  const UnusedCheck.insufficient(String this.reason)
      : sufficient = false,
        unusedCount = 0;

  final bool sufficient;
  final int unusedCount;
  final String? reason;

  bool get hasUnused => sufficient && unusedCount > 0;
}

/// Verified data behind the laundry and unused reminders. Errors propagate
/// so the caller can skip planning instead of guessing.
abstract class ReminderDataSource {
  /// Garments of [ownerId] currently marked dirty.
  Future<int> dirtyCount(String ownerId);

  Future<UnusedCheck> unusedGarments(String ownerId, DateTime now);
}

/// Reads the same repositories as the rest of the app (#5, #16).
class RepositoryReminderDataSource implements ReminderDataSource {
  RepositoryReminderDataSource({
    WardrobeRepository Function()? wardrobe,
    WearHistoryRepository Function()? wearHistory,
  })  : _wardrobe = wardrobe ?? WardrobeRepositoryFactory.forCurrentSession,
        _wearHistory =
            wearHistory ?? WearHistoryRepositoryFactory.forCurrentSession;

  final WardrobeRepository Function() _wardrobe;
  final WearHistoryRepository Function() _wearHistory;

  /// Days without a wear that count as "long unused".
  static const int unusedDays = 30;

  @override
  Future<int> dirtyCount(String ownerId) async {
    final items = await _wardrobe().listItems(ownerId);
    return items
        .where((item) =>
            item.ownerId == ownerId &&
            item.laundryStatus == LaundryStatus.dirty)
        .length;
  }

  /// A garment counts when it has been in the wardrobe for 30+ days and has
  /// no wear in the last 30 days. The history is "sufficient" only when it
  /// reaches back beyond those 30 days (an older entry exists); otherwise
  /// every garment would look unused just because tracking is new.
  @override
  Future<UnusedCheck> unusedGarments(String ownerId, DateTime now) async {
    final local = now.toLocal();
    final today = DateTime(local.year, local.month, local.day);
    final windowStart = today.subtract(const Duration(days: unusedDays - 1));
    final history = _wearHistory();
    final results = await Future.wait<Object>([
      _wardrobe().listItems(ownerId),
      history.getWearHistoryByDate(ownerId,
          fromLocalDate: localDateOf(windowStart),
          toLocalDate: localDateOf(today)),
      history.countWearEntries(ownerId),
    ]);
    final garments = [
      for (final item in results[0] as List<ClothingItem>)
        if (item.ownerId == ownerId) item,
    ];
    final recent = results[1] as List<WearHistoryEntry>;
    final total = results[2] as int;
    if (garments.isEmpty) {
      return const UnusedCheck.insufficient('Dolabında kıyafet yok.');
    }
    if (total == 0) {
      return const UnusedCheck.insufficient(
          'Henüz kullanım kaydı yok; "Bugün Giydim" ile kaydettikçe açılır.');
    }
    if (total <= recent.length) {
      return const UnusedCheck.insufficient(
          'Kullanım geçmişin 30 günden kısa; değerlendirme için yetersiz.');
    }
    final worn = {
      for (final entry in recent) ...entry.clothingItemIds,
    };
    final cutoff = windowStart.toUtc();
    final unused = garments
        .where((item) =>
            !worn.contains(item.id) && !item.createdAt.isAfter(cutoff))
        .length;
    return UnusedCheck(sufficient: true, unusedCount: unused);
  }
}

import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';

/// A fixed "now" in local time (tests run in the machine's zone).
final wearNow = DateTime(2026, 12, 13, 18, 30);

const tracking = WearTrackingService();

/// Builds a record the way the app does.
WearHistoryEntry wearEntry(
  String id,
  List<ClothingItem> items, {
  String owner = 'demo',
  DateTime? now,
  DateTime? day,
  Set<String> dirty = const <String>{},
  String? notes,
  String? outfitId,
  String? name,
  WearSource? source,
}) =>
    tracking.buildEntry(
      id: id,
      ownerId: owner,
      now: now ?? wearNow,
      day: day,
      dirtyItemIds: dirty,
      notes: notes,
      draft: WearDraft(
        items: items,
        outfitName: name ?? 'Kombin',
        outfitId: outfitId,
        source: source ??
            (items.length == 1 ? WearSource.singleItem : WearSource.saved),
      ),
    );

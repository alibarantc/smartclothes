import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';

/// What the user is about to record: an outfit or a single garment.
class WearDraft {
  const WearDraft({
    required this.items,
    required this.outfitName,
    required this.source,
    this.outfitId,
  });

  /// Current garments in display order.
  final List<ClothingItem> items;
  final String outfitName;
  final WearSource source;
  final String? outfitId;

  List<String> get itemIds => [for (final item in items) item.id];
}

/// Builds and pre-checks wear records. The repository repeats the checks
/// inside its transaction; these give an early, explained answer in the UI.
class WearTrackingService {
  const WearTrackingService();

  /// Garments that usually go to the wash after one wear: selected by
  /// default. Shoes, outerwear, accessories and others are not.
  static const Set<ClothingCategory> washedAfterWear = {
    ClothingCategory.tops,
    ClothingCategory.bottoms,
    ClothingCategory.dresses,
  };

  static Set<String> defaultDirtySelection(Iterable<ClothingItem> items) => {
        for (final item in items)
          if (washedAfterWear.contains(item.category)) item.id,
      };

  static int _counter = 0;

  /// IDs are created once per user action and reused on retry, which makes
  /// a repeated submission idempotent.
  static String newEntryId(DateTime now) {
    _counter = (_counter + 1) % 1000000;
    return 'wear_${now.toUtc().microsecondsSinceEpoch}_$_counter';
  }

  static DateTime _dateOnly(DateTime local) =>
      DateTime(local.year, local.month, local.day);

  /// Why [draft] cannot be recorded for today/[day], or `null`.
  /// [wardrobe] is the owner's current wardrobe by ID (`null` when it could
  /// not be read: then nothing is verified and recording is refused).
  String? blocker(
    WearDraft draft, {
    required String ownerId,
    required Map<String, ClothingItem>? wardrobe,
    required bool isToday,
  }) {
    if (wardrobe == null) {
      return 'Dolabın okunamadı; parçalar doğrulanamadı.';
    }
    if (draft.items.isEmpty) return 'Kaydedilecek parça yok.';
    final missing = draft.items.where((item) => wardrobe[item.id] == null);
    if (missing.isNotEmpty) {
      return 'Kombindeki bazı parçalar dolabında yok: '
          '${missing.map((item) => item.name).join(', ')}.';
    }
    final foreign = draft.items.where((item) =>
        item.ownerId != ownerId || wardrobe[item.id]!.ownerId != ownerId);
    if (foreign.isNotEmpty) {
      return 'Bazı parçaların sahipliği doğrulanamadı.';
    }
    if (isToday) {
      final dirty = draft.items
          .where(
              (item) => wardrobe[item.id]!.laundryStatus == LaundryStatus.dirty)
          .toList();
      if (dirty.isNotEmpty) {
        return 'Kirli parça var: ${dirty.map((item) => item.name).join(', ')}. '
            'Bugün giymek için önce temiz olmalı; geçmiş bir tarih '
            'seçebilirsin.';
      }
    }
    return null;
  }

  /// Creates the record. [day] `null` (or today) records "today" at [now];
  /// an earlier day is recorded at noon of that local day and never changes
  /// laundry. Future days are refused.
  WearHistoryEntry buildEntry({
    required String id,
    required String ownerId,
    required WearDraft draft,
    required DateTime now,
    DateTime? day,
    Set<String> dirtyItemIds = const <String>{},
    String? notes,
  }) {
    final nowLocal = now.toLocal();
    final today = _dateOnly(nowLocal);
    final chosen = day == null ? today : _dateOnly(day);
    if (chosen.isAfter(today)) {
      throw const WearValidationException(
          'Gelecek bir tarih için kayıt yapılamaz.');
    }
    final isToday = chosen == today;
    final wornLocal = isToday
        ? nowLocal
        : DateTime(chosen.year, chosen.month, chosen.day, 12);
    if (wornLocal.isAfter(nowLocal.add(WearHistoryLimits.clockSkew))) {
      throw const WearValidationException(
          'Gelecek bir tarih için kayıt yapılamaz.');
    }
    final ids = draft.itemIds;
    final utcNow = now.toUtc();
    return WearHistoryEntry(
      id: id,
      ownerId: ownerId,
      outfitId: draft.outfitId,
      outfitName: _name(draft),
      garmentSnapshots: [
        for (final item in draft.items) GarmentSnapshot.of(item)
      ],
      wornAt: wornLocal.toUtc(),
      localDate: localDateOf(wornLocal),
      timeZoneOffsetMinutes: wornLocal.timeZoneOffset.inMinutes,
      source: draft.source,
      // Past-dated records never change today's laundry state.
      dirtyItemIds: isToday
          ? [
              for (final itemId in ids)
                if (dirtyItemIds.contains(itemId)) itemId
            ]
          : const <String>[],
      notes: notes,
      createdAt: utcNow,
      updatedAt: utcNow,
    );
  }

  /// Whether [entry] changes laundry, i.e. was recorded for its creation day.
  static bool isTodayEntry(WearHistoryEntry entry, DateTime now) =>
      entry.localDate == localDateOf(now.toLocal());

  static String _name(WearDraft draft) {
    final name = draft.outfitName.trim();
    final base = name.isEmpty
        ? (draft.items.isEmpty ? 'Kombin' : draft.items.first.name)
        : name;
    return base.length <= WearHistoryLimits.maxNameLength
        ? base
        : base.substring(0, WearHistoryLimits.maxNameLength).trimRight();
  }
}

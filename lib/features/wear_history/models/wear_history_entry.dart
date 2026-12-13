import 'package:flutter/foundation.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Where a wear record came from.
enum WearSource { recommended, saved, manual, singleItem }

/// Limits shared by the model, the repositories and `firestore.rules`.
abstract final class WearHistoryLimits {
  static const int maxNameLength = 60;
  static const int maxNotesLength = 500;

  /// Rules verify garment ownership with one `exists()` per item, and one
  /// call for the duplicate-guard key; 8 keeps the write within budget.
  static const int maxItems = 8;
  static final RegExp idPattern = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');
  static final RegExp localDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Tolerated device clock skew when checking for future dates.
  static const Duration clockSkew = Duration(minutes: 5);
}

/// A problem with a Turkish, user-facing message.
class WearValidationException implements Exception {
  const WearValidationException(this.message);

  final String message;

  @override
  String toString() => 'WearValidationException: $message';
}

/// `yyyy-MM-dd` of [local] (a local wall-clock time).
String localDateOf(DateTime local) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-'
      '${two(local.day)}';
}

/// Parses `yyyy-MM-dd` into a date-only [DateTime] (local, midnight).
DateTime? parseLocalDate(String value) {
  if (!WearHistoryLimits.localDatePattern.hasMatch(value)) return null;
  final parts = value.split('-').map(int.parse).toList();
  final date = DateTime(parts[0], parts[1], parts[2]);
  // Rejects impossible dates such as 2026-02-30.
  if (date.year != parts[0] || date.month != parts[1] || date.day != parts[2]) {
    return null;
  }
  return date;
}

/// What a garment looked like when it was worn, so history stays readable
/// after the garment is renamed or deleted.
///
/// [photoReference] is the storage path of the garment's photo (never a
/// download URL with access tokens, never image bytes).
@immutable
class GarmentSnapshot {
  const GarmentSnapshot({
    required this.clothingItemId,
    required this.name,
    required this.category,
    required this.color,
    this.photoReference,
  });

  factory GarmentSnapshot.of(ClothingItem item) => GarmentSnapshot(
        clothingItemId: item.id,
        name: item.name,
        category: item.category,
        color: item.color,
        photoReference: item.photoPath,
      );

  final String clothingItemId;
  final String name;
  final ClothingCategory category;
  final String color;
  final String? photoReference;

  Map<String, dynamic> toJson() => {
        'clothingItemId': clothingItemId,
        'name': name,
        'category': category.name,
        'color': color,
        'photoReference': photoReference,
      };

  factory GarmentSnapshot.fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Bozuk parça kaydı');
    final id = json['clothingItemId'];
    final name = json['name'];
    final color = json['color'];
    final category = ClothingCategory.values
        .where((value) => value.name == json['category'])
        .firstOrNull;
    final photo = json['photoReference'];
    if (id is! String || name is! String || color is! String) {
      throw const FormatException('Bozuk parça kaydı');
    }
    return GarmentSnapshot(
      clothingItemId: id,
      name: name,
      category: category ?? ClothingCategory.other,
      color: color,
      photoReference: photo is String && _isStoragePath(photo) ? photo : null,
    );
  }

  /// Only app storage paths are kept: anything that looks like a URL (which
  /// may embed access tokens) is dropped.
  static bool _isStoragePath(String value) =>
      !value.contains('://') && !value.contains('?') && value.length <= 300;

  @override
  bool operator ==(Object other) =>
      other is GarmentSnapshot &&
      other.clothingItemId == clothingItemId &&
      other.name == name &&
      other.category == category &&
      other.color == color &&
      other.photoReference == photoReference;

  @override
  int get hashCode =>
      Object.hash(clothingItemId, name, category, color, photoReference);
}

/// One "worn" record: an outfit (or single garment) on a local calendar day.
@immutable
class WearHistoryEntry {
  const WearHistoryEntry._({
    required this.id,
    required this.ownerId,
    required this.outfitName,
    required this.clothingItemIds,
    required this.garmentSnapshots,
    required this.wornAt,
    required this.localDate,
    required this.timeZoneOffsetMinutes,
    required this.source,
    required this.dirtyItemIds,
    required this.createdAt,
    required this.updatedAt,
    this.outfitId,
    this.notes,
  });

  /// Normalises (dedupes IDs, trims text) and validates.
  factory WearHistoryEntry({
    required String id,
    required String ownerId,
    String? outfitId,
    required String outfitName,
    required List<GarmentSnapshot> garmentSnapshots,
    required DateTime wornAt,
    required String localDate,
    required int timeZoneOffsetMinutes,
    required WearSource source,
    List<String> dirtyItemIds = const <String>[],
    String? notes,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) {
    final seen = <String>{};
    final snapshots = [
      for (final snapshot in garmentSnapshots)
        if (seen.add(snapshot.clothingItemId)) snapshot,
    ];
    final ids = snapshots.map((s) => s.clothingItemId).toList();
    final dirty = <String>{};
    final trimmedNotes = notes?.trim();
    final entry = WearHistoryEntry._(
      id: id,
      ownerId: ownerId,
      outfitId: outfitId,
      outfitName: outfitName.trim(),
      clothingItemIds: List<String>.unmodifiable(ids),
      garmentSnapshots: List<GarmentSnapshot>.unmodifiable(snapshots),
      wornAt: wornAt.toUtc(),
      localDate: localDate,
      timeZoneOffsetMinutes: timeZoneOffsetMinutes,
      source: source,
      dirtyItemIds: List<String>.unmodifiable([
        for (final item in dirtyItemIds)
          if (dirty.add(item)) item
      ]),
      notes: trimmedNotes == null || trimmedNotes.isEmpty ? null : trimmedNotes,
      createdAt: createdAt.toUtc(),
      updatedAt: updatedAt.toUtc(),
    );
    entry.validate();
    return entry;
  }

  final String id;
  final String ownerId;

  /// Saved outfit this wear came from, if any.
  final String? outfitId;
  final String outfitName;

  /// Garment IDs in display order; no duplicates.
  final List<GarmentSnapshot> garmentSnapshots;
  final List<String> clothingItemIds;

  /// Moment of wearing (UTC).
  final DateTime wornAt;

  /// The local calendar day of wearing, `yyyy-MM-dd`. Stored, not derived,
  /// so travelling or DST changes never move a record to another day.
  final String localDate;

  /// UTC offset of the device when the record was made (minutes).
  final int timeZoneOffsetMinutes;
  final WearSource source;

  /// Garments this record moved to the laundry (subset of the outfit).
  /// Empty for past-dated records, which never change laundry state.
  final List<String> dirtyItemIds;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Order-independent garment set; same as saved outfits.
  String get fingerprint => fingerprintOf(clothingItemIds);

  static String fingerprintOf(Iterable<String> ids) {
    final sorted = ids.toSet().toList()..sort();
    return sorted.join('.');
  }

  /// One record per garment set per local day.
  String get dedupeKey => dedupeKeyOf(localDate, clothingItemIds);

  static String dedupeKeyOf(String localDate, Iterable<String> ids) =>
      'w-$localDate-${fingerprintOf(ids)}';

  DateTime? get localDay => parseLocalDate(localDate);

  void validate() {
    if (!WearHistoryLimits.idPattern.hasMatch(id) ||
        !WearHistoryLimits.idPattern.hasMatch(ownerId)) {
      throw const WearValidationException('Geçersiz kayıt kimliği.');
    }
    final outfit = outfitId;
    if (outfit != null && !WearHistoryLimits.idPattern.hasMatch(outfit)) {
      throw const WearValidationException('Geçersiz kombin kimliği.');
    }
    if (outfitName.isEmpty ||
        outfitName.length > WearHistoryLimits.maxNameLength) {
      throw const WearValidationException(
          'Kombin adı 1–${WearHistoryLimits.maxNameLength} karakter olmalı.');
    }
    if (clothingItemIds.isEmpty ||
        clothingItemIds.length > WearHistoryLimits.maxItems) {
      throw const WearValidationException(
          'Kayıt 1–${WearHistoryLimits.maxItems} parça içermeli.');
    }
    if (source != WearSource.singleItem && clothingItemIds.length < 2) {
      throw const WearValidationException('Kombin en az iki parça içermeli.');
    }
    if (source == WearSource.singleItem && clothingItemIds.length != 1) {
      throw const WearValidationException('Tek parça kaydı tek parça içerir.');
    }
    for (final itemId in clothingItemIds) {
      if (!WearHistoryLimits.idPattern.hasMatch(itemId)) {
        throw const WearValidationException('Geçersiz kıyafet kimliği.');
      }
    }
    if (!dirtyItemIds.every(clothingItemIds.contains)) {
      throw const WearValidationException(
          'Kirliye taşınacak parçalar kombinde olmalı.');
    }
    if ((notes?.length ?? 0) > WearHistoryLimits.maxNotesLength) {
      throw const WearValidationException(
          'Not en fazla ${WearHistoryLimits.maxNotesLength} karakter olabilir.');
    }
    if (parseLocalDate(localDate) == null) {
      throw const WearValidationException('Geçersiz tarih.');
    }
    if (timeZoneOffsetMinutes.abs() > 14 * 60) {
      throw const WearValidationException('Geçersiz saat dilimi.');
    }
    if (updatedAt.isBefore(createdAt)) {
      throw const WearValidationException('Geçersiz tarih bilgisi.');
    }
  }

  WearHistoryEntry copyWith({
    String? notes,
    bool clearNotes = false,
    DateTime? updatedAt,
  }) =>
      WearHistoryEntry(
        id: id,
        ownerId: ownerId,
        outfitId: outfitId,
        outfitName: outfitName,
        garmentSnapshots: garmentSnapshots,
        wornAt: wornAt,
        localDate: localDate,
        timeZoneOffsetMinutes: timeZoneOffsetMinutes,
        source: source,
        dirtyItemIds: dirtyItemIds,
        notes: clearNotes ? null : notes ?? this.notes,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerId': ownerId,
        'outfitId': outfitId,
        'outfitName': outfitName,
        'clothingItemIds': clothingItemIds,
        'fingerprint': fingerprint,
        'garmentSnapshots': [for (final s in garmentSnapshots) s.toJson()],
        'wornAt': wornAt.millisecondsSinceEpoch,
        'localDate': localDate,
        'timeZoneOffsetMinutes': timeZoneOffsetMinutes,
        'source': source.name,
        'dirtyItemIds': dirtyItemIds,
        'notes': notes,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  /// Throws [FormatException] for records that cannot be trusted.
  factory WearHistoryEntry.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final ownerId = json['ownerId'];
    final name = json['outfitName'];
    final rawSnapshots = json['garmentSnapshots'];
    final wornAt = json['wornAt'];
    final localDate = json['localDate'];
    final offset = json['timeZoneOffsetMinutes'];
    final createdAt = json['createdAt'];
    final updatedAt = json['updatedAt'];
    final source = WearSource.values
        .where((value) => value.name == json['source'])
        .firstOrNull;
    if (id is! String ||
        ownerId is! String ||
        name is! String ||
        rawSnapshots is! List ||
        wornAt is! int ||
        localDate is! String ||
        createdAt is! int ||
        updatedAt is! int ||
        source == null) {
      throw const FormatException('Kullanım kaydı eksik veya hatalı');
    }
    final snapshots = rawSnapshots.map(GarmentSnapshot.fromJson).toList();
    // The stored ID list must match the snapshots, in order.
    final ids = json['clothingItemIds'];
    if (ids is! List ||
        !listEquals(ids.whereType<String>().toList(),
            snapshots.map((s) => s.clothingItemId).toList())) {
      throw const FormatException('Kullanım kaydı parçaları tutarsız');
    }
    final dirty = json['dirtyItemIds'];
    final notes = json['notes'];
    final outfitId = json['outfitId'];
    try {
      return WearHistoryEntry(
        id: id,
        ownerId: ownerId,
        outfitId: outfitId is String ? outfitId : null,
        outfitName: name,
        garmentSnapshots: snapshots,
        wornAt: DateTime.fromMillisecondsSinceEpoch(wornAt, isUtc: true),
        localDate: localDate,
        timeZoneOffsetMinutes: offset is int ? offset : 0,
        source: source,
        dirtyItemIds:
            dirty is List ? dirty.whereType<String>().toList() : const [],
        notes: notes is String ? notes : null,
        createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt, isUtc: true),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt, isUtc: true),
      );
    } on WearValidationException catch (error) {
      throw FormatException(error.message);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is WearHistoryEntry &&
      other.id == id &&
      other.ownerId == ownerId &&
      other.outfitId == outfitId &&
      other.outfitName == outfitName &&
      listEquals(other.garmentSnapshots, garmentSnapshots) &&
      other.wornAt == wornAt &&
      other.localDate == localDate &&
      other.timeZoneOffsetMinutes == timeZoneOffsetMinutes &&
      other.source == source &&
      listEquals(other.dirtyItemIds, dirtyItemIds) &&
      other.notes == notes &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        ownerId,
        outfitId,
        outfitName,
        Object.hashAll(garmentSnapshots),
        wornAt,
        localDate,
        timeZoneOffsetMinutes,
        source,
        Object.hashAll(dirtyItemIds),
        notes,
        createdAt,
        updatedAt,
      );
}

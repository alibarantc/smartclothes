import 'package:flutter/foundation.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Where a saved outfit came from.
enum SavedOutfitSource { manual, recommended }

/// Limits shared by the model, the repositories and `firestore.rules`.
abstract final class SavedOutfitLimits {
  static const int maxNameLength = 60;
  static const int maxNotesLength = 500;

  /// Smallest valid outfit: dress + shoes.
  static const int minItems = 2;

  /// Firestore rules verify garment ownership with one `exists()` call per
  /// item. Rules allow at most 10 document access calls per write, and one
  /// is needed for the duplicate-guard document, so 8 keeps a safe margin.
  static const int maxItems = 8;

  /// Garment IDs share the wardrobe ID format.
  static final RegExp idPattern = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');
}

/// A validation problem with a Turkish, user-facing message.
class SavedOutfitValidationException implements Exception {
  const SavedOutfitValidationException(this.message);

  final String message;

  @override
  String toString() => 'SavedOutfitValidationException: $message';
}

/// A user's saved outfit. It references garments by ID only; photos and
/// garment data are never copied, so edits to a garment show up everywhere.
///
/// Separate from `SuggestedOutfit`, which is a transient engine result.
@immutable
class SavedOutfit {
  const SavedOutfit._({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.clothingItemIds,
    required this.isFavorite,
    required this.source,
    required this.createdAt,
    required this.updatedAt,
    this.notes,
    this.occasion,
    this.season,
    this.revision = 0,
  });

  /// Normalises and validates input: trims text, drops duplicate IDs while
  /// keeping the original order, and rejects invalid values.
  factory SavedOutfit({
    required String id,
    required String ownerId,
    required String name,
    required List<String> clothingItemIds,
    bool isFavorite = false,
    SavedOutfitSource source = SavedOutfitSource.manual,
    required DateTime createdAt,
    required DateTime updatedAt,
    String? notes,
    ClothingOccasion? occasion,
    ClothingSeason? season,
    int revision = 0,
  }) {
    final trimmedName = name.trim();
    final trimmedNotes = notes?.trim();
    final outfit = SavedOutfit._(
      id: id,
      ownerId: ownerId,
      name: trimmedName,
      clothingItemIds: List<String>.unmodifiable(uniqueIds(clothingItemIds)),
      isFavorite: isFavorite,
      source: source,
      createdAt: createdAt.toUtc(),
      updatedAt: updatedAt.toUtc(),
      notes: trimmedNotes == null || trimmedNotes.isEmpty ? null : trimmedNotes,
      occasion: occasion,
      season: season,
      revision: revision,
    );
    outfit.validate();
    return outfit;
  }

  final String id;
  final String ownerId;
  final String name;

  /// Garment IDs in the order the user arranged them; no duplicates.
  final List<String> clothingItemIds;
  final bool isFavorite;
  final SavedOutfitSource source;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? notes;
  final ClothingOccasion? occasion;
  final ClothingSeason? season;

  /// Incremented by every stored change. An update must be based on the
  /// latest revision, so an outdated copy (e.g. on another device) can never
  /// silently overwrite newer changes.
  final int revision;

  /// Order-independent identity of the garment set, used to block
  /// duplicates: the sorted IDs joined with `.`.
  String get fingerprint => fingerprintOf(clothingItemIds);

  static String fingerprintOf(Iterable<String> ids) {
    final sorted = ids.toSet().toList()..sort();
    return sorted.join('.');
  }

  /// Removes repeated IDs, keeping the first occurrence's position.
  static List<String> uniqueIds(Iterable<String> ids) {
    final seen = <String>{};
    return [
      for (final id in ids)
        if (seen.add(id)) id,
    ];
  }

  /// Throws [SavedOutfitValidationException] when a value breaks the rules.
  void validate() {
    if (!SavedOutfitLimits.idPattern.hasMatch(id)) {
      throw const SavedOutfitValidationException('Geçersiz kombin kimliği.');
    }
    if (!SavedOutfitLimits.idPattern.hasMatch(ownerId)) {
      throw const SavedOutfitValidationException('Geçersiz kullanıcı.');
    }
    if (name.isEmpty) {
      throw const SavedOutfitValidationException('Kombin adı boş olamaz.');
    }
    if (name.length > SavedOutfitLimits.maxNameLength) {
      throw const SavedOutfitValidationException(
          'Kombin adı en fazla ${SavedOutfitLimits.maxNameLength} karakter olabilir.');
    }
    if ((notes?.length ?? 0) > SavedOutfitLimits.maxNotesLength) {
      throw const SavedOutfitValidationException(
          'Not en fazla ${SavedOutfitLimits.maxNotesLength} karakter olabilir.');
    }
    if (clothingItemIds.length < SavedOutfitLimits.minItems) {
      throw const SavedOutfitValidationException(
          'Kombin en az iki parçadan oluşmalı.');
    }
    if (clothingItemIds.length > SavedOutfitLimits.maxItems) {
      throw const SavedOutfitValidationException(
          'Bir kombinde en fazla ${SavedOutfitLimits.maxItems} parça olabilir.');
    }
    for (final itemId in clothingItemIds) {
      if (!SavedOutfitLimits.idPattern.hasMatch(itemId)) {
        throw const SavedOutfitValidationException('Geçersiz kıyafet kimliği.');
      }
    }
    if (revision < 0) {
      throw const SavedOutfitValidationException('Geçersiz sürüm bilgisi.');
    }
    if (updatedAt.isBefore(createdAt)) {
      throw const SavedOutfitValidationException('Geçersiz tarih bilgisi.');
    }
  }

  /// `notes`, `occasion` and `season` can be cleared with the `clear…` flags,
  /// because `null` already means "keep the current value".
  SavedOutfit copyWith({
    String? name,
    List<String>? clothingItemIds,
    bool? isFavorite,
    DateTime? updatedAt,
    String? notes,
    bool clearNotes = false,
    ClothingOccasion? occasion,
    bool clearOccasion = false,
    ClothingSeason? season,
    bool clearSeason = false,
    int? revision,
  }) {
    return SavedOutfit(
      id: id,
      ownerId: ownerId,
      name: name ?? this.name,
      clothingItemIds: clothingItemIds ?? this.clothingItemIds,
      isFavorite: isFavorite ?? this.isFavorite,
      source: source,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      notes: clearNotes ? null : notes ?? this.notes,
      occasion: clearOccasion ? null : occasion ?? this.occasion,
      season: clearSeason ? null : season ?? this.season,
      revision: revision ?? this.revision,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerId': ownerId,
        'name': name,
        'clothingItemIds': clothingItemIds,
        'fingerprint': fingerprint,
        'isFavorite': isFavorite,
        'source': source.name,
        'notes': notes,
        'occasion': occasion?.name,
        'season': season?.name,
        'revision': revision,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  /// Throws [FormatException] for records that cannot be trusted, so callers
  /// can skip a single bad document instead of failing the whole list.
  factory SavedOutfit.fromJson(Map<String, dynamic> json) {
    T? enumByName<T extends Enum>(List<T> values, Object? raw) {
      for (final value in values) {
        if (value.name == raw) return value;
      }
      return null;
    }

    final id = json['id'];
    final ownerId = json['ownerId'];
    final name = json['name'];
    final rawIds = json['clothingItemIds'];
    final createdAt = json['createdAt'];
    final updatedAt = json['updatedAt'];
    if (id is! String ||
        ownerId is! String ||
        name is! String ||
        rawIds is! List ||
        createdAt is! int ||
        updatedAt is! int) {
      throw const FormatException('Kayıtlı kombin eksik veya hatalı');
    }
    final notes = json['notes'];
    final isFavorite = json['isFavorite'];
    final rawRevision = json['revision'];
    if (rawRevision != null && (rawRevision is! int || rawRevision < 0)) {
      throw const FormatException('Geçersiz kombin sürümü');
    }
    try {
      return SavedOutfit(
        id: id,
        ownerId: ownerId,
        name: name,
        clothingItemIds: rawIds.whereType<String>().toList(),
        isFavorite: isFavorite is bool && isFavorite,
        source: enumByName(SavedOutfitSource.values, json['source']) ??
            SavedOutfitSource.manual,
        createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt, isUtc: true),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt, isUtc: true),
        notes: notes is String ? notes : null,
        occasion: enumByName(ClothingOccasion.values, json['occasion']),
        season: enumByName(ClothingSeason.values, json['season']),
        // Records written before Commit #16 have no revision: treat as 0.
        revision: rawRevision is int ? rawRevision : 0,
      );
    } on SavedOutfitValidationException catch (error) {
      throw FormatException(error.message);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SavedOutfit &&
      other.id == id &&
      other.ownerId == ownerId &&
      other.name == name &&
      listEquals(other.clothingItemIds, clothingItemIds) &&
      other.isFavorite == isFavorite &&
      other.source == source &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt &&
      other.notes == notes &&
      other.occasion == occasion &&
      other.season == season &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(
        id,
        ownerId,
        name,
        Object.hashAll(clothingItemIds),
        isFavorite,
        source,
        createdAt,
        updatedAt,
        notes,
        occasion,
        season,
        revision,
      );
}

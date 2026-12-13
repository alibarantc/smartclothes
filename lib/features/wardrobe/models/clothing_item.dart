import 'package:smartclothes/features/onboarding/models/user_preferences.dart';

/// Typed metadata for a single garment owned by one SmartClothes user.
///
/// Photo bytes live in private Firebase Storage or the app's local documents
/// directory, never in Firestore or shared preferences. [photoPath] is an
/// internal, owner-scoped object key (not a public URL).
enum ClothingCategory {
  tops, bottoms, outerwear, dresses, shoes, accessories, other
}

enum ClothingSeason { spring, summer, autumn, winter }

enum ClothingOccasion { everyday, work, formal, sport, travel }

/// Laundry status tracks availability, not ownership. Dirty clothes still
/// belong to the wardrobe but should not enter outfit candidates.
enum LaundryStatus { clean, dirty }

/// Optional, minimal garment types that weather rules need to tell apart
/// (e.g. boots vs. sandals). Each subtype belongs to exactly one category.
enum ClothingSubtype {
  tshirt(ClothingCategory.tops),
  shirt(ClothingCategory.tops),
  sweater(ClothingCategory.tops),
  sweatshirt(ClothingCategory.tops),
  coat(ClothingCategory.outerwear),
  jacket(ClothingCategory.outerwear),
  raincoat(ClothingCategory.outerwear),
  boots(ClothingCategory.shoes),
  sneakers(ClothingCategory.shoes),
  sandals(ClothingCategory.shoes),
  classicShoes(ClothingCategory.shoes);

  const ClothingSubtype(this.category);

  final ClothingCategory category;

  static List<ClothingSubtype> forCategory(ClothingCategory category) =>
      values.where((subtype) => subtype.category == category).toList();
}

/// Lowest and highest allowed [ClothingItem.warmthLevel].
const int minWarmthLevel = 1;
const int maxWarmthLevel = 5;

class ClothingItem {
  const ClothingItem({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.category,
    required this.color,
    required this.createdAt,
    required this.updatedAt,
    this.seasons = const <ClothingSeason>{},
    this.occasions = const <ClothingOccasion>{},
    this.brand,
    this.notes,
    this.photoPath,
    this.isFavorite = false,
    this.laundryStatus = LaundryStatus.clean,
    this.styles = const <ClothingStyle>{},
    this.subtype,
    this.warmthLevel,
    this.isWaterproof,
    this.isWindproof,
    this.isBreathable,
    this.wearCount = 0,
    this.lastWornAt,
    this.lastWearEntryId,
    this.laundryMutationId,
  });

  final String id;
  final String ownerId;
  final String name;
  final ClothingCategory category;
  final String color;
  final Set<ClothingSeason> seasons;
  final Set<ClothingOccasion> occasions;
  final String? brand;
  final String? notes;
  final String? photoPath;
  final bool isFavorite;
  final LaundryStatus laundryStatus;
  /// Optional user-assigned tags used for style-aware outfit ranking.
  final Set<ClothingStyle> styles;

  /// Optional garment type; must match [category] or it is ignored.
  final ClothingSubtype? subtype;

  /// Optional user-provided warmth from 1 (very light) to 5 (very warm).
  final int? warmthLevel;

  /// Weather properties entered by the user. `null` means unknown and is
  /// never treated as a verified `true` or `false`.
  final bool? isWaterproof;
  final bool? isWindproof;
  final bool? isBreathable;

  /// Number of wear-history entries that include this garment. Maintained
  /// in the same transaction as the history entry (see WearHistory).
  final int wearCount;

  /// Latest `wornAt` among this garment's history entries (UTC).
  final DateTime? lastWornAt;

  /// History entry that last changed [wearCount]; Firestore rules use it to
  /// check that the counter only moves together with an entry.
  final String? lastWearEntryId;

  /// History entry that marked this garment dirty. Any other laundry change
  /// clears it, so undoing a wear only reverts garments that are still in
  /// the state that wear put them in.
  final String? laundryMutationId;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// [subtype] only when it belongs to [category]; a mismatched value (for
  /// example after the category was edited) is treated as unknown.
  ClothingSubtype? get validSubtype =>
      subtype != null && subtype!.category == category ? subtype : null;

  /// A single JSON shape works in local storage and Firestore.
  Map<String, dynamic> toJson() => {
        'id': id,
        'ownerId': ownerId,
        'name': name,
        'category': category.name,
        'color': color,
        'seasons': seasons.map((season) => season.name).toList()..sort(),
        'occasions': occasions.map((occasion) => occasion.name).toList()..sort(),
        'brand': brand,
        'notes': notes,
        'photoPath': photoPath,
        'isFavorite': isFavorite,
        'laundryStatus': laundryStatus.name,
        'styles': styles.map((style) => style.name).toList()..sort(),
        // Optional weather metadata is only written when the user set it, so
        // older records and readers keep working unchanged.
        if (subtype != null) 'subtype': subtype!.name,
        if (warmthLevel != null) 'warmthLevel': warmthLevel,
        if (isWaterproof != null) 'isWaterproof': isWaterproof,
        if (isWindproof != null) 'isWindproof': isWindproof,
        if (isBreathable != null) 'isBreathable': isBreathable,
        // Usage fields (Commit #16), only written once used.
        if (wearCount > 0 || lastWearEntryId != null) 'wearCount': wearCount,
        if (lastWornAt != null)
          'lastWornAt': lastWornAt!.millisecondsSinceEpoch,
        if (lastWearEntryId != null) 'lastWearEntryId': lastWearEntryId,
        if (laundryMutationId != null) 'laundryMutationId': laundryMutationId,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory ClothingItem.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final ownerId = json['ownerId'];
    final name = json['name'];
    final color = json['color'];
    final createdAt = json['createdAt'];
    final updatedAt = json['updatedAt'];
    if (id is! String || id.isEmpty ||
        ownerId is! String || ownerId.isEmpty ||
        name is! String || name.trim().isEmpty ||
        color is! String || color.trim().isEmpty ||
        createdAt is! num || updatedAt is! num) {
      throw const FormatException('Invalid clothing item metadata');
    }

    // Older saved items have no laundryStatus; treat those as clean. An
    // unrecognized status is conservatively dirty so it is not recommended.
    final rawLaundryStatus = json['laundryStatus'];
    final laundryStatus = rawLaundryStatus == null ||
            rawLaundryStatus == LaundryStatus.clean.name
        ? LaundryStatus.clean
        : LaundryStatus.dirty;

    final categoryName = json['category'];
    final category = ClothingCategory.values.firstWhere(
      (item) => item.name == categoryName,
      orElse: () => ClothingCategory.other,
    );

    final subtypeName = json['subtype'];
    ClothingSubtype? subtype;
    for (final candidate in ClothingSubtype.values) {
      if (candidate.name == subtypeName && candidate.category == category) {
        subtype = candidate;
      }
    }

    final rawWarmth = json['warmthLevel'];
    final warmthLevel = rawWarmth is num &&
            rawWarmth % 1 == 0 &&
            rawWarmth >= minWarmthLevel &&
            rawWarmth <= maxWarmthLevel
        ? rawWarmth.toInt()
        : null;

    bool? optionalBool(String key) {
      final value = json[key];
      return value is bool ? value : null;
    }

    return ClothingItem(
      id: id,
      ownerId: ownerId,
      name: name,
      category: category,
      color: color,
      subtype: subtype,
      warmthLevel: warmthLevel,
      isWaterproof: optionalBool('isWaterproof'),
      isWindproof: optionalBool('isWindproof'),
      isBreathable: optionalBool('isBreathable'),
      wearCount: _nonNegativeInt(json['wearCount']),
      lastWornAt: json['lastWornAt'] is int && (json['lastWornAt'] as int) > 0
          ? DateTime.fromMillisecondsSinceEpoch(json['lastWornAt'] as int,
              isUtc: true)
          : null,
      lastWearEntryId: _optionalId(json['lastWearEntryId']),
      laundryMutationId: _optionalId(json['laundryMutationId']),
      seasons: _parseEnumSet(
        json['seasons'],
        ClothingSeason.values,
        (value) => value.name,
      ),
      occasions: _parseEnumSet(
        json['occasions'],
        ClothingOccasion.values,
        (value) => value.name,
      ),
      brand: json['brand'] is String ? json['brand'] as String : null,
      notes: json['notes'] is String ? json['notes'] as String : null,
      photoPath: json['photoPath'] is String ? json['photoPath'] as String : null,
      isFavorite: json['isFavorite'] == true,
      laundryStatus: laundryStatus,
      styles: _parseEnumSet(
        json['styles'],
        ClothingStyle.values,
        (value) => value.name,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt.toInt(), isUtc: true),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt.toInt(), isUtc: true),
    );
  }

  static int _nonNegativeInt(Object? value) =>
      value is int && value > 0 ? value : 0;

  static String? _optionalId(Object? value) =>
      value is String && value.isNotEmpty && value.length <= 128 ? value : null;

  static Set<T> _parseEnumSet<T>(
    dynamic value,
    List<T> choices,
    String Function(T) name,
  ) {
    if (value is! List) return <T>{};
    final names = value.whereType<String>().toSet();
    return choices.where((choice) => names.contains(name(choice))).toSet();
  }

  ClothingItem copyWith({
    String? name,
    ClothingCategory? category,
    String? color,
    Set<ClothingSeason>? seasons,
    Set<ClothingOccasion>? occasions,
    String? brand,
    String? notes,
    String? photoPath,
    bool? isFavorite,
    LaundryStatus? laundryStatus,
    Set<ClothingStyle>? styles,
    ClothingSubtype? subtype,
    int? warmthLevel,
    bool? isWaterproof,
    bool? isWindproof,
    bool? isBreathable,
    int? wearCount,
    DateTime? lastWornAt,
    bool clearLastWornAt = false,
    String? lastWearEntryId,
    String? laundryMutationId,
    bool clearLaundryMutationId = false,
    DateTime? updatedAt,
  }) {
    // Any laundry change that is not made by a wear record (which passes
    // its own laundryMutationId) detaches the garment from that wear, so a
    // later "undo" never reverts this newer change.
    final laundryChanged =
        laundryStatus != null && laundryStatus != this.laundryStatus;
    final mutationId = clearLaundryMutationId
        ? null
        : laundryMutationId ??
            (laundryChanged ? null : this.laundryMutationId);
    return ClothingItem(
      id: id,
      ownerId: ownerId,
      name: name ?? this.name,
      category: category ?? this.category,
      color: color ?? this.color,
      seasons: seasons ?? this.seasons,
      occasions: occasions ?? this.occasions,
      brand: brand ?? this.brand,
      notes: notes ?? this.notes,
      photoPath: photoPath ?? this.photoPath,
      isFavorite: isFavorite ?? this.isFavorite,
      laundryStatus: laundryStatus ?? this.laundryStatus,
      styles: styles ?? this.styles,
      subtype: subtype ?? this.subtype,
      warmthLevel: warmthLevel ?? this.warmthLevel,
      isWaterproof: isWaterproof ?? this.isWaterproof,
      isWindproof: isWindproof ?? this.isWindproof,
      isBreathable: isBreathable ?? this.isBreathable,
      wearCount: wearCount ?? this.wearCount,
      lastWornAt: clearLastWornAt ? null : lastWornAt ?? this.lastWornAt,
      lastWearEntryId: lastWearEntryId ?? this.lastWearEntryId,
      laundryMutationId: mutationId,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

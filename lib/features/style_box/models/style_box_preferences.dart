import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';

/// What the user told Stil Kutusu about a suggestion.
enum StyleBoxFeedbackType { notInterested, alreadyOwned }

/// A wishlist entry or a feedback record for one catalog template.
class StyleBoxFeedback {
  const StyleBoxFeedback({
    required this.ownerId,
    required this.templateId,
    required this.type,
    required this.createdAt,
    required this.updatedAt,
    this.linkedClothingItemId,
  });

  final String ownerId;
  final String templateId;
  final StyleBoxFeedbackType type;

  /// The user's own garment that fulfils this suggestion ("Zaten sahibim").
  final String? linkedClothingItemId;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
        'ownerId': ownerId,
        'templateId': templateId,
        'feedbackType': type.name,
        'linkedClothingItemId': linkedClothingItemId,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  static StyleBoxFeedback? tryParse(Map<String, dynamic>? json) {
    if (json == null) return null;
    final type = StyleBoxFeedbackType.values
        .where((value) => value.name == json['feedbackType'])
        .firstOrNull;
    final owner = json['ownerId'];
    final template = json['templateId'];
    final created = json['createdAt'];
    final updated = json['updatedAt'];
    final linked = json['linkedClothingItemId'];
    if (type == null ||
        owner is! String ||
        template is! String ||
        created is! int ||
        updated is! int ||
        (linked != null && linked is! String)) {
      return null;
    }
    return StyleBoxFeedback(
      ownerId: owner,
      templateId: template,
      type: type,
      linkedClothingItemId: linked as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(created, isUtc: true),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updated, isUtc: true),
    );
  }
}

/// A saved suggestion.
class StyleBoxWishlistEntry {
  const StyleBoxWishlistEntry({
    required this.ownerId,
    required this.templateId,
    required this.createdAt,
    required this.updatedAt,
    this.status = 'wishlist',
  });

  final String ownerId;
  final String templateId;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Shopping status (Commit #18): wishlist, researching, purchased,
  /// dropped. #17 records have none and count as `wishlist`.
  final String status;

  /// Still wanted (shown as "in the wishlist" in Stil Kutusu).
  bool get isActive => status == 'wishlist' || status == 'researching';

  Map<String, Object?> toJson() => {
        'ownerId': ownerId,
        'templateId': templateId,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  /// Fields added by the shopping list (Commit #18).
  static const List<String> shoppingFields = [
    'targetPriceMinor',
    'actualPriceMinor',
    'notes',
    'preferredSize',
    'preferredBrand',
    'preferredRetailerId',
    'linkedClothingItemId',
    'purchasedAt',
  ];

  /// Whether a stored entry has no shopping data, so Stil Kutusu may
  /// remove it (hide / "already owned") without losing anything.
  static bool isPlainData(Map<String, dynamic> json) {
    final status = json['status'];
    final priority = json['priority'];
    return (status == null || status == 'wishlist') &&
        (priority == null || priority == 'normal') &&
        shoppingFields.every((field) => json[field] == null);
  }

  static StyleBoxWishlistEntry? tryParse(Map<String, dynamic>? json) {
    if (json == null) return null;
    final owner = json['ownerId'];
    final template = json['templateId'];
    final created = json['createdAt'];
    final updated = json['updatedAt'];
    if (owner is! String ||
        template is! String ||
        created is! int ||
        updated is! int) {
      return null;
    }
    return StyleBoxWishlistEntry(
      ownerId: owner,
      templateId: template,
      createdAt: DateTime.fromMillisecondsSinceEpoch(created, isUtc: true),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updated, isUtc: true),
      status: switch (json['status']) {
        final String s
            when const {'wishlist', 'researching', 'purchased', 'dropped'}
                .contains(s) =>
          s,
        _ => 'wishlist',
      },
    );
  }
}

/// Everything about the user that personalizes Stil Kutusu. Only explicit
/// choices and measured signals: nothing is inferred from appearance, name
/// or gender.
class StyleBoxPreferences {
  const StyleBoxPreferences({
    this.personalization = const OutfitPersonalization(),
    this.includeDressesAndSkirts = false,
    this.hiddenTemplateIds = const <String>{},
    this.ownedTemplateIds = const <String>{},
  });

  /// Explicit styles, reference-look styles and colors (#13 profile).
  final OutfitPersonalization personalization;

  /// Dresses and skirts are suggested only when the user already owns one
  /// or switched this on in Stil Kutusu.
  final bool includeDressesAndSkirts;

  /// "Bunu istemiyorum".
  final Set<String> hiddenTemplateIds;

  /// "Zaten sahibim".
  final Set<String> ownedTemplateIds;

  Set<ClothingStyle> get preferredStyles => {
        ...personalization.explicitStyles,
        ...personalization.profileStyles.keys,
      };
}

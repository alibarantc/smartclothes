import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';

/// The user's saved suggestions and feedback (tiny: one document per
/// template). Analysis results are never stored.
class StyleBoxUserData {
  const StyleBoxUserData({
    this.wishlist = const <String, StyleBoxWishlistEntry>{},
    this.feedback = const <String, StyleBoxFeedback>{},
  });

  static const StyleBoxUserData empty = StyleBoxUserData();

  final Map<String, StyleBoxWishlistEntry> wishlist;
  final Map<String, StyleBoxFeedback> feedback;

  Set<String> idsWith(StyleBoxFeedbackType type) => {
        for (final entry in feedback.values)
          if (entry.type == type) entry.templateId,
      };
}

/// Invalid input (unknown template, foreign/missing garment…).
class StyleBoxValidationException implements Exception {
  const StyleBoxValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// IDs of catalog templates only.
void validateTemplateId(String templateId) {
  if (!clothingTemplatesById.containsKey(templateId)) {
    throw const StyleBoxValidationException('Bu öneri artık mevcut değil.');
  }
}

abstract class StyleBoxRepository {
  Future<StyleBoxUserData> load(String ownerId);

  /// Idempotent: a second add keeps the first entry.
  Future<StyleBoxWishlistEntry> addToWishlist(
      String ownerId, String templateId);

  /// Idempotent.
  Future<void> removeFromWishlist(String ownerId, String templateId);

  /// "Bunu istemiyorum" or "Zaten sahibim". Removes the template from the
  /// wishlist in the same write. [linkedClothingItemId] (only with
  /// [StyleBoxFeedbackType.alreadyOwned]) must be one of the owner's
  /// garments.
  Future<StyleBoxFeedback> setFeedback(
    String ownerId,
    String templateId,
    StyleBoxFeedbackType type, {
    String? linkedClothingItemId,
  });

  /// Brings a hidden / "owned" suggestion back. Idempotent.
  Future<void> clearFeedback(String ownerId, String templateId);
}

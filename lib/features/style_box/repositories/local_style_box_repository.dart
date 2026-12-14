import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

/// Demo mode: wishlist and feedback in SharedPreferences, per owner, with
/// writes of one owner serialized.
class LocalStyleBoxRepository implements StyleBoxRepository {
  const LocalStyleBoxRepository({
    this.wardrobe = const LocalWardrobeRepository(),
    DateTime Function()? clock,
  }) : _clock = clock;

  final WardrobeRepository wardrobe;
  final DateTime Function()? _clock;

  static final Map<String, Future<void>> _queues = <String, Future<void>>{};

  /// Millisecond precision, as stored.
  DateTime _now() => DateTime.fromMillisecondsSinceEpoch(
      (_clock ?? DateTime.now)().millisecondsSinceEpoch,
      isUtc: true);

  static String storageKey(String ownerId) {
    validateWardrobeId(ownerId);
    return 'smartclothes.styleBox.v1.${Uri.encodeComponent(ownerId)}';
  }

  Future<T> _serialized<T>(String ownerId, Future<T> Function() action) {
    final previous = _queues[ownerId] ?? Future<void>.value();
    final result = previous.then((_) => action());
    final done = result.then<void>((_) {}, onError: (Object _) {});
    _queues[ownerId] = done;
    done.then((_) {
      if (identical(_queues[ownerId], done)) _queues.remove(ownerId);
    });
    return result;
  }

  @override
  Future<StyleBoxUserData> load(String ownerId) async {
    final raw =
        (await SharedPreferences.getInstance()).getString(storageKey(ownerId));
    if (raw == null) return StyleBoxUserData.empty;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final wishlist = <String, StyleBoxWishlistEntry>{};
      for (final value in (json['wishlist'] as List? ?? const [])) {
        final entry = value is Map<String, dynamic>
            ? StyleBoxWishlistEntry.tryParse(value)
            : null;
        if (entry != null && entry.ownerId == ownerId) {
          wishlist[entry.templateId] = entry;
        }
      }
      final feedback = <String, StyleBoxFeedback>{};
      for (final value in (json['feedback'] as List? ?? const [])) {
        final entry = value is Map<String, dynamic>
            ? StyleBoxFeedback.tryParse(value)
            : null;
        if (entry != null && entry.ownerId == ownerId) {
          feedback[entry.templateId] = entry;
        }
      }
      return StyleBoxUserData(wishlist: wishlist, feedback: feedback);
    } on FormatException {
      return StyleBoxUserData.empty;
    } on TypeError {
      return StyleBoxUserData.empty;
    }
  }

  Future<void> _write(String ownerId, StyleBoxUserData data) async {
    final ok = await (await SharedPreferences.getInstance()).setString(
      storageKey(ownerId),
      jsonEncode({
        'wishlist': [
          for (final id in (data.wishlist.keys.toList()..sort()))
            data.wishlist[id]!.toJson(),
        ],
        'feedback': [
          for (final id in (data.feedback.keys.toList()..sort()))
            data.feedback[id]!.toJson(),
        ],
      }),
    );
    if (!ok) throw StateError('Stil Kutusu tercihi kaydedilemedi.');
  }

  @override
  Future<StyleBoxWishlistEntry> addToWishlist(
      String ownerId, String templateId) async {
    validateTemplateId(templateId);
    return _serialized(ownerId, () async {
      final data = await load(ownerId);
      final existing = data.wishlist[templateId];
      if (existing != null) return existing;
      final now = _now();
      final entry = StyleBoxWishlistEntry(
          ownerId: ownerId,
          templateId: templateId,
          createdAt: now,
          updatedAt: now);
      await _write(
          ownerId,
          StyleBoxUserData(
            wishlist: {...data.wishlist, templateId: entry},
            feedback: data.feedback,
          ));
      return entry;
    });
  }

  @override
  Future<void> removeFromWishlist(String ownerId, String templateId) =>
      _serialized(ownerId, () async {
        final data = await load(ownerId);
        if (!data.wishlist.containsKey(templateId)) return;
        await _write(
            ownerId,
            StyleBoxUserData(
              wishlist: {...data.wishlist}..remove(templateId),
              feedback: data.feedback,
            ));
      });

  @override
  Future<StyleBoxFeedback> setFeedback(
    String ownerId,
    String templateId,
    StyleBoxFeedbackType type, {
    String? linkedClothingItemId,
  }) async {
    validateTemplateId(templateId);
    if (linkedClothingItemId != null &&
        type != StyleBoxFeedbackType.alreadyOwned) {
      throw const StyleBoxValidationException(
          'Kıyafet yalnızca "Zaten sahibim" ile eşleştirilebilir.');
    }
    return _serialized(ownerId, () async {
      if (linkedClothingItemId != null) {
        final owned = await wardrobe.listItems(ownerId);
        if (!owned.any((item) =>
            item.id == linkedClothingItemId && item.ownerId == ownerId)) {
          throw const StyleBoxValidationException(
              'Seçilen kıyafet dolabında bulunamadı.');
        }
      }
      final data = await load(ownerId);
      final now = _now();
      final entry = StyleBoxFeedback(
        ownerId: ownerId,
        templateId: templateId,
        type: type,
        linkedClothingItemId: linkedClothingItemId,
        createdAt: data.feedback[templateId]?.createdAt ?? now,
        updatedAt: now,
      );
      await _write(
          ownerId,
          StyleBoxUserData(
            wishlist: {...data.wishlist}..remove(templateId),
            feedback: {...data.feedback, templateId: entry},
          ));
      return entry;
    });
  }

  @override
  Future<void> clearFeedback(String ownerId, String templateId) =>
      _serialized(ownerId, () async {
        final data = await load(ownerId);
        if (!data.feedback.containsKey(templateId)) return;
        await _write(
            ownerId,
            StyleBoxUserData(
              wishlist: data.wishlist,
              feedback: {...data.feedback}..remove(templateId),
            ));
      });
}

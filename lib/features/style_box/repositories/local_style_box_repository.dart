import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

/// Raw demo-mode storage of one owner: `wishlist` and `feedback` lists of
/// JSON maps. Wishlist maps may carry shopping fields (Commit #18); every
/// writer keeps fields it does not know about.
class StyleBoxLocalStore {
  StyleBoxLocalStore._();

  static final Map<String, Future<void>> _queues = <String, Future<void>>{};

  static String storageKey(String ownerId) {
    validateWardrobeId(ownerId);
    return 'smartclothes.styleBox.v1.${Uri.encodeComponent(ownerId)}';
  }

  /// Runs [action] after every earlier write of [ownerId] (Stil Kutusu and
  /// shopping share this queue, so they never overwrite each other).
  static Future<T> serialized<T>(String ownerId, Future<T> Function() action) {
    final previous = _queues[ownerId] ?? Future<void>.value();
    final result = previous.then((_) => action());
    final done = result.then<void>((_) {}, onError: (Object _) {});
    _queues[ownerId] = done;
    done.then((_) {
      if (identical(_queues[ownerId], done)) _queues.remove(ownerId);
    });
    return result;
  }

  /// `{wishlist: [...], feedback: [...]}`; unreadable data reads as empty.
  static Future<Map<String, List<Map<String, dynamic>>>> read(
      String ownerId) async {
    final raw =
        (await SharedPreferences.getInstance()).getString(storageKey(ownerId));
    List<Map<String, dynamic>> maps(Object? value) => value is List
        ? [
            for (final entry in value)
              if (entry is Map<String, dynamic>) entry,
          ]
        : <Map<String, dynamic>>[];
    if (raw == null) return {'wishlist': [], 'feedback': []};
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) {
        return {'wishlist': [], 'feedback': []};
      }
      return {
        'wishlist': maps(json['wishlist']),
        'feedback': maps(json['feedback']),
      };
    } on FormatException {
      return {'wishlist': [], 'feedback': []};
    }
  }

  static Future<void> write(
      String ownerId, Map<String, List<Map<String, dynamic>>> data) async {
    final ok = await (await SharedPreferences.getInstance()).setString(
      storageKey(ownerId),
      jsonEncode({
        'wishlist': data['wishlist'] ?? const [],
        'feedback': data['feedback'] ?? const [],
      }),
    );
    if (!ok) throw StateError('Stil Kutusu tercihi kaydedilemedi.');
  }
}

/// Demo mode: wishlist and feedback in SharedPreferences, per owner, with
/// writes of one owner serialized.
class LocalStyleBoxRepository implements StyleBoxRepository {
  const LocalStyleBoxRepository({
    this.wardrobe = const LocalWardrobeRepository(),
    DateTime Function()? clock,
  }) : _clock = clock;

  final WardrobeRepository wardrobe;
  final DateTime Function()? _clock;

  /// Millisecond precision, as stored.
  DateTime _now() => DateTime.fromMillisecondsSinceEpoch(
      (_clock ?? DateTime.now)().millisecondsSinceEpoch,
      isUtc: true);

  static String storageKey(String ownerId) =>
      StyleBoxLocalStore.storageKey(ownerId);

  @override
  Future<StyleBoxUserData> load(String ownerId) async {
    final data = await StyleBoxLocalStore.read(ownerId);
    final wishlist = <String, StyleBoxWishlistEntry>{};
    for (final value in data['wishlist']!) {
      // Manual shopping items (no template) are not Stil Kutusu entries.
      final entry = StyleBoxWishlistEntry.tryParse(value);
      if (entry != null && entry.ownerId == ownerId) {
        wishlist[entry.templateId] = entry;
      }
    }
    final feedback = <String, StyleBoxFeedback>{};
    for (final value in data['feedback']!) {
      final entry = StyleBoxFeedback.tryParse(value);
      if (entry != null && entry.ownerId == ownerId) {
        feedback[entry.templateId] = entry;
      }
    }
    return StyleBoxUserData(wishlist: wishlist, feedback: feedback);
  }

  @override
  Future<StyleBoxWishlistEntry> addToWishlist(
      String ownerId, String templateId) async {
    validateTemplateId(templateId);
    return StyleBoxLocalStore.serialized(ownerId, () async {
      final data = await StyleBoxLocalStore.read(ownerId);
      final wishlist = data['wishlist']!;
      for (var i = 0; i < wishlist.length; i++) {
        final map = wishlist[i];
        if (map['templateId'] != templateId) continue;
        final existing = StyleBoxWishlistEntry.tryParse(map);
        if (existing == null) continue;
        if (existing.status != 'dropped') return existing;
        // Wanted again: back to the wishlist, shopping details kept.
        final now = _now();
        wishlist[i] = {
          ...map,
          'status': 'wishlist',
          'updatedAt': now.millisecondsSinceEpoch,
        };
        await StyleBoxLocalStore.write(ownerId, data);
        return StyleBoxWishlistEntry(
            ownerId: ownerId,
            templateId: templateId,
            createdAt: existing.createdAt,
            updatedAt: now);
      }
      final now = _now();
      final entry = StyleBoxWishlistEntry(
          ownerId: ownerId,
          templateId: templateId,
          createdAt: now,
          updatedAt: now);
      data['wishlist']!.add(entry.toJson());
      await StyleBoxLocalStore.write(ownerId, data);
      return entry;
    });
  }

  @override
  Future<void> removeFromWishlist(String ownerId, String templateId) =>
      StyleBoxLocalStore.serialized(ownerId, () async {
        final data = await StyleBoxLocalStore.read(ownerId);
        final before = data['wishlist']!.length;
        // A purchase stays in the shopping history.
        data['wishlist']!.removeWhere((map) =>
            map['templateId'] == templateId && map['status'] != 'purchased');
        if (data['wishlist']!.length != before) {
          await StyleBoxLocalStore.write(ownerId, data);
        }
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
    return StyleBoxLocalStore.serialized(ownerId, () async {
      if (linkedClothingItemId != null) {
        final owned = await wardrobe.listItems(ownerId);
        if (!owned.any((item) =>
            item.id == linkedClothingItemId && item.ownerId == ownerId)) {
          throw const StyleBoxValidationException(
              'Seçilen kıyafet dolabında bulunamadı.');
        }
      }
      final data = await StyleBoxLocalStore.read(ownerId);
      final previous = data['feedback']!
          .map(StyleBoxFeedback.tryParse)
          .where((f) => f?.templateId == templateId)
          .firstOrNull;
      final now = _now();
      final entry = StyleBoxFeedback(
        ownerId: ownerId,
        templateId: templateId,
        type: type,
        linkedClothingItemId: linkedClothingItemId,
        createdAt: previous?.createdAt ?? now,
        updatedAt: now,
      );
      data['feedback']!
        ..removeWhere((map) => map['templateId'] == templateId)
        ..add(entry.toJson());
      // A plain wishlist entry is fulfilled/hidden now; one with shopping
      // data (prices, purchase…) is kept.
      data['wishlist']!.removeWhere((map) =>
          map['templateId'] == templateId &&
          StyleBoxWishlistEntry.isPlainData(map));
      await StyleBoxLocalStore.write(ownerId, data);
      return entry;
    });
  }

  @override
  Future<void> clearFeedback(String ownerId, String templateId) =>
      StyleBoxLocalStore.serialized(ownerId, () async {
        final data = await StyleBoxLocalStore.read(ownerId);
        final before = data['feedback']!.length;
        data['feedback']!.removeWhere((map) => map['templateId'] == templateId);
        if (data['feedback']!.length != before) {
          await StyleBoxLocalStore.write(ownerId, data);
        }
      });
}

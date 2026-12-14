import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/repositories/saved_outfit_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

/// On-device saved outfits for demo mode, isolated per owner.
///
/// All writes of one owner run one after another, so the duplicate check
/// and the write can never interleave, even if the user taps quickly.
class LocalSavedOutfitRepository implements SavedOutfitRepository {
  const LocalSavedOutfitRepository({
    this.wardrobe = const LocalWardrobeRepository(),
  });

  /// Source of truth for which garments the owner has.
  final WardrobeRepository wardrobe;

  static final Map<String, Future<void>> _queues = <String, Future<void>>{};

  String storageKey(String ownerId) {
    validateWardrobeId(ownerId);
    return 'smartclothes.savedOutfits.v1.${Uri.encodeComponent(ownerId)}';
  }

  /// Runs [action] after every earlier write of [ownerId] has finished.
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

  Future<List<SavedOutfit>> _read(String ownerId) async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(storageKey(ownerId));
    if (raw == null) return <SavedOutfit>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <SavedOutfit>[];
      final outfits = <SavedOutfit>[];
      for (final value in decoded) {
        if (value is! Map<String, dynamic>) continue;
        try {
          final outfit = SavedOutfit.fromJson(value);
          if (outfit.ownerId == ownerId) outfits.add(outfit);
        } on FormatException {
          // Skip a single damaged record instead of hiding all outfits.
        }
      }
      return outfits..sort(compareNewestFirst);
    } on FormatException {
      return <SavedOutfit>[];
    }
  }

  Future<void> _write(String ownerId, List<SavedOutfit> outfits) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      storageKey(ownerId),
      jsonEncode(outfits.map((outfit) => outfit.toJson()).toList()),
    );
    if (!saved) throw StateError('Kombin cihazda kaydedilemedi');
  }

  Future<void> _ensureOwnedGarments(SavedOutfit outfit) async {
    final foreign =
        foreignGarmentIds(outfit, await wardrobe.listItems(outfit.ownerId));
    if (foreign.isNotEmpty) throw ForeignGarmentException(foreign);
  }

  @override
  Future<SavedOutfit> createOutfit(SavedOutfit outfit) {
    outfit.validate();
    return _serialized(outfit.ownerId, () async {
      final outfits = await _read(outfit.ownerId);
      for (final existing in outfits) {
        if (existing.fingerprint == outfit.fingerprint) {
          throw DuplicateOutfitException(existing);
        }
        if (existing.id == outfit.id) {
          throw StateError('Outfit id already exists');
        }
      }
      await _ensureOwnedGarments(outfit);
      await _write(outfit.ownerId, [...outfits, outfit]);
      return outfit;
    });
  }

  @override
  Future<SavedOutfit?> getOutfit(String ownerId, String outfitId) async {
    for (final outfit in await _read(ownerId)) {
      if (outfit.id == outfitId) return outfit;
    }
    return null;
  }

  @override
  Future<List<SavedOutfit>> listOutfits(String ownerId) => _read(ownerId);

  @override
  Future<SavedOutfit> updateOutfit(SavedOutfit outfit) {
    outfit.validate();
    return _serialized(outfit.ownerId, () async {
      final outfits = await _read(outfit.ownerId);
      final index = outfits.indexWhere((entry) => entry.id == outfit.id);
      if (index < 0) throw SavedOutfitNotFoundException(outfit.id);
      final previous = outfits[index];
      if (previous.revision != outfit.revision) {
        throw SavedOutfitConflictException(previous);
      }
      if (previous.fingerprint != outfit.fingerprint) {
        for (final other in outfits) {
          if (other.id != outfit.id &&
              other.fingerprint == outfit.fingerprint) {
            throw DuplicateOutfitException(other);
          }
        }
        await _ensureOwnedGarments(outfit);
      }
      // The original creation date and source are kept.
      final updated = SavedOutfit(
        id: previous.id,
        ownerId: previous.ownerId,
        name: outfit.name,
        clothingItemIds: outfit.clothingItemIds,
        isFavorite: outfit.isFavorite,
        source: previous.source,
        createdAt: previous.createdAt,
        updatedAt: outfit.updatedAt.isBefore(previous.createdAt)
            ? previous.createdAt
            : outfit.updatedAt,
        notes: outfit.notes,
        occasion: outfit.occasion,
        season: outfit.season,
        revision: previous.revision + 1,
      );
      outfits[index] = updated;
      await _write(outfit.ownerId, outfits);
      return updated;
    });
  }

  @override
  Future<void> deleteOutfit(String ownerId, String outfitId) {
    validateWardrobeId(ownerId);
    return _serialized(ownerId, () async {
      final outfits = await _read(ownerId);
      outfits.removeWhere((outfit) => outfit.id == outfitId);
      await _write(ownerId, outfits);
    });
  }

  @override
  Future<SavedOutfit> setFavorite(
    String ownerId,
    String outfitId, {
    required bool isFavorite,
  }) {
    validateWardrobeId(ownerId);
    return _serialized(ownerId, () async {
      final outfits = await _read(ownerId);
      final index = outfits.indexWhere((outfit) => outfit.id == outfitId);
      if (index < 0) throw SavedOutfitNotFoundException(outfitId);
      final current = outfits[index];
      final now = DateTime.now().toUtc();
      final updated = current.copyWith(
        isFavorite: isFavorite,
        updatedAt: now.isBefore(current.createdAt) ? current.createdAt : now,
        revision: current.revision + 1,
      );
      outfits[index] = updated;
      await _write(ownerId, outfits);
      return updated;
    });
  }

  @override
  Future<List<SavedOutfit>> listFavorites(String ownerId) async {
    final favorites =
        (await _read(ownerId)).where((outfit) => outfit.isFavorite).toList();
    return favorites..sort(compareRecentlyUpdated);
  }

  @override
  Future<SavedOutfit?> findDuplicateOutfit(
    String ownerId,
    Iterable<String> clothingItemIds, {
    String? excludeOutfitId,
  }) async {
    final fingerprint = SavedOutfit.fingerprintOf(clothingItemIds);
    for (final outfit in await _read(ownerId)) {
      if (outfit.id != excludeOutfitId && outfit.fingerprint == fingerprint) {
        return outfit;
      }
    }
    return null;
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/repositories/saved_outfit_repository.dart';
import 'package:smartclothes/features/saved_outfits/repositories/saved_outfit_repository_factory.dart';
import 'package:smartclothes/features/saved_outfits/services/outfit_availability_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';

enum SavedOutfitsStatus {
  /// No signed-in or demo user: nothing can be loaded.
  unavailable,
  loading,
  ready,
  error,
}

/// Turkish message for any saved-outfit failure.
String savedOutfitErrorMessage(Object error) {
  if (error is DuplicateOutfitException) return error.message;
  if (error is ForeignGarmentException) return error.message;
  if (error is SavedOutfitNotFoundException) return error.message;
  if (error is SavedOutfitConflictException) return error.message;
  if (error is SavedOutfitValidationException) return error.message;
  return 'İşlem tamamlanamadı. Bağlantını kontrol edip tekrar dene.';
}

/// Shared saved-outfit state for the home section, the outfit tabs and the
/// detail/editor screens.
///
/// Outfits and the wardrobe are read once per account and then kept in
/// memory; switching tabs filters this list instead of reading Firestore
/// again. Mutations update the list in place. A different account resets
/// everything, and results of requests started for the previous account are
/// ignored.
class SavedOutfitsController extends ChangeNotifier {
  SavedOutfitsController({
    SavedOutfitRepository Function()? repositoryResolver,
    WardrobeRepository Function()? wardrobeResolver,
    DateTime Function()? clock,
  })  : _repositoryResolver = repositoryResolver ??
            SavedOutfitRepositoryFactory.forCurrentSession,
        _wardrobeResolver =
            wardrobeResolver ?? WardrobeRepositoryFactory.forCurrentSession,
        _clock = clock ?? DateTime.now;

  static SavedOutfitsController? _instance;

  static SavedOutfitsController get instance =>
      _instance ??= SavedOutfitsController();

  @visibleForTesting
  static set instance(SavedOutfitsController controller) =>
      _instance = controller;

  final SavedOutfitRepository Function() _repositoryResolver;
  final WardrobeRepository Function() _wardrobeResolver;
  final DateTime Function() _clock;
  static const _availability = OutfitAvailabilityService();

  SavedOutfitRepository? _repository;
  WardrobeRepository? _wardrobe;
  String? _ownerId;
  int _generation = 0;
  bool _disposed = false;
  Future<void>? _loading;

  SavedOutfitsStatus _status = SavedOutfitsStatus.unavailable;
  List<SavedOutfit> _outfits = const <SavedOutfit>[];
  Map<String, ClothingItem>? _wardrobeById;
  String? _error;
  final Map<String, Future<SavedOutfit>> _savesInFlight =
      <String, Future<SavedOutfit>>{};
  final Set<String> _favoriteBusy = <String>{};

  /// Lets other screens ask the outfits screen to open a sub-tab
  /// (0 = Öneriler, 1 = Kaydedilenler, 2 = Favoriler).
  final ValueNotifier<int?> requestedTab = ValueNotifier<int?>(null);

  String? get ownerId => _ownerId;
  SavedOutfitsStatus get status => _status;
  String? get error => _error;
  bool get isReady => _status == SavedOutfitsStatus.ready;

  /// Newest first.
  List<SavedOutfit> get outfits => _outfits;

  List<SavedOutfit> get favorites =>
      _outfits.where((outfit) => outfit.isFavorite).toList();

  /// `null` when the wardrobe could not be read.
  Map<String, ClothingItem>? get wardrobeById => _wardrobeById;

  List<SavedOutfit> recent([int count = 3]) => _outfits.take(count).toList();

  SavedOutfit? byId(String id) {
    for (final outfit in _outfits) {
      if (outfit.id == id) return outfit;
    }
    return null;
  }

  SavedOutfit? byFingerprint(String fingerprint) {
    for (final outfit in _outfits) {
      if (outfit.fingerprint == fingerprint) return outfit;
    }
    return null;
  }

  bool isSaving(String fingerprint) => _savesInFlight.containsKey(fingerprint);

  bool isFavoriteBusy(String outfitId) => _favoriteBusy.contains(outfitId);

  OutfitAvailabilityReport availabilityOf(SavedOutfit outfit) =>
      _availability.evaluate(outfit, _wardrobeById);

  /// Loads data for [ownerId] once. Calling it again for the same owner is
  /// free; a different owner (or `null`) resets all state.
  ///
  /// [wardrobeItems] lets a caller that already read the wardrobe share it,
  /// so the wardrobe is not read twice.
  Future<void> initialize(
    String? ownerId, {
    SavedOutfitRepository? repository,
    WardrobeRepository? wardrobe,
    List<ClothingItem>? wardrobeItems,
  }) {
    if (ownerId == _ownerId &&
        _status != SavedOutfitsStatus.unavailable &&
        _status != SavedOutfitsStatus.error) {
      return _loading ?? Future<void>.value();
    }
    if (ownerId == null &&
        _ownerId == null &&
        _status == SavedOutfitsStatus.unavailable) {
      return Future<void>.value();
    }
    final generation = ++_generation;
    _ownerId = ownerId;
    _outfits = const <SavedOutfit>[];
    _wardrobeById = null;
    _error = null;
    _savesInFlight.clear();
    _favoriteBusy.clear();
    if (ownerId == null) {
      _repository = null;
      _wardrobe = null;
      _status = SavedOutfitsStatus.unavailable;
      _notify();
      return Future<void>.value();
    }
    try {
      _repository = repository ?? _repositoryResolver();
      _wardrobe = wardrobe ?? _wardrobeResolver();
    } catch (_) {
      _repository = null;
      _wardrobe = null;
      _status = SavedOutfitsStatus.unavailable;
      _notify();
      return Future<void>.value();
    }
    return _loading = _load(generation, wardrobeItems: wardrobeItems);
  }

  /// Reads outfits and wardrobe again (pull to refresh / retry).
  Future<void> refresh() {
    if (_repository == null || _ownerId == null) return Future<void>.value();
    return _loading = _load(++_generation);
  }

  Future<void> _load(
    int generation, {
    List<ClothingItem>? wardrobeItems,
  }) async {
    final owner = _ownerId;
    final repository = _repository;
    final wardrobe = _wardrobe;
    if (owner == null || repository == null || wardrobe == null) return;
    _status = SavedOutfitsStatus.loading;
    _error = null;
    _notify();
    final outfitsFuture = repository.listOutfits(owner);
    final wardrobeFuture = wardrobeItems != null
        ? Future<List<ClothingItem>>.value(wardrobeItems)
        : wardrobe.listItems(owner);
    List<SavedOutfit> outfits;
    try {
      outfits = await outfitsFuture;
    } catch (error) {
      // Make sure the wardrobe future's error is not left unhandled.
      unawaited(wardrobeFuture.then((_) {}, onError: (Object _) {}));
      if (generation != _generation) return;
      _status = SavedOutfitsStatus.error;
      _error = 'Kayıtlı kombinler yüklenemedi.';
      _notify();
      return;
    }
    Map<String, ClothingItem>? wardrobeById;
    try {
      wardrobeById = OutfitAvailabilityService.index(
          (await wardrobeFuture).where((item) => item.ownerId == owner));
    } catch (_) {
      // A failed read is "unknown", never "garment deleted".
      wardrobeById = null;
    }
    if (generation != _generation) return;
    _outfits = List<SavedOutfit>.unmodifiable(
        <SavedOutfit>[...outfits]..sort(compareNewestFirst));
    _wardrobeById = wardrobeById;
    _status = SavedOutfitsStatus.ready;
    _notify();
  }

  /// Uses a wardrobe the caller already read, avoiding a second read.
  void updateWardrobe(String ownerId, List<ClothingItem> items) {
    if (ownerId != _ownerId) return;
    _wardrobeById = OutfitAvailabilityService.index(
        items.where((item) => item.ownerId == ownerId));
    _notify();
  }

  /// Applies garments changed elsewhere (e.g. a wear moved them to the
  /// laundry) without reading the wardrobe again.
  void applyGarmentUpdates(List<ClothingItem> items) {
    final owner = _ownerId;
    final current = _wardrobeById;
    if (owner == null || current == null) return;
    final next = {...current};
    for (final item in items) {
      if (item.ownerId == owner) next[item.id] = item;
    }
    _wardrobeById = next;
    _notify();
  }

  /// Re-reads only the wardrobe, e.g. after a garment was edited.
  Future<void> refreshWardrobe() async {
    final owner = _ownerId;
    final wardrobe = _wardrobe;
    if (owner == null || wardrobe == null) return;
    final generation = _generation;
    try {
      final items = await wardrobe.listItems(owner);
      if (generation != _generation) return;
      _wardrobeById = OutfitAvailabilityService.index(items);
    } catch (_) {
      if (generation != _generation) return;
      _wardrobeById = null;
    }
    _notify();
  }

  /// Saves a new outfit. Repeated calls for the same garments while a save
  /// is running share that save, so quick double taps create one record.
  Future<SavedOutfit> saveOutfit({
    required List<String> clothingItemIds,
    required String name,
    String? notes,
    bool isFavorite = false,
    SavedOutfitSource source = SavedOutfitSource.manual,
    ClothingOccasion? occasion,
    ClothingSeason? season,
  }) {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null) {
      return Future<SavedOutfit>.error(
          StateError('Kombin kaydetmek için giriş yap veya demo modunu aç.'));
    }
    final fingerprint = SavedOutfit.fingerprintOf(clothingItemIds);
    final pending = _savesInFlight[fingerprint];
    if (pending != null) return pending;
    final existing = byFingerprint(fingerprint);
    if (existing != null) {
      return Future<SavedOutfit>.error(DuplicateOutfitException(existing));
    }

    final SavedOutfit outfit;
    try {
      final now = _clock().toUtc();
      outfit = SavedOutfit(
        id: newSavedOutfitId(now),
        ownerId: owner,
        name: name,
        clothingItemIds: clothingItemIds,
        isFavorite: isFavorite,
        source: source,
        createdAt: now,
        updatedAt: now,
        notes: notes,
        occasion: occasion,
        season: season,
      );
    } on SavedOutfitValidationException catch (error) {
      return Future<SavedOutfit>.error(error);
    }

    final generation = _generation;
    final future = repository.createOutfit(outfit).then((saved) {
      if (generation == _generation) {
        _outfits = List<SavedOutfit>.unmodifiable(<SavedOutfit>[
          saved,
          ..._outfits.where((entry) => entry.id != saved.id),
        ]..sort(compareNewestFirst));
      }
      return saved;
    });
    _savesInFlight[fingerprint] = future;
    _notify();
    future.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (generation != _generation) return;
      _savesInFlight.remove(fingerprint);
      _notify();
    });
    return future;
  }

  /// Optimistically flips the favourite flag and rolls back on failure.
  Future<void> setFavorite(SavedOutfit outfit, bool isFavorite) async {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null) return;
    if (_favoriteBusy.contains(outfit.id)) return;
    final generation = _generation;
    final before = byId(outfit.id) ?? outfit;
    _favoriteBusy.add(outfit.id);
    _replace(before.copyWith(isFavorite: isFavorite));
    try {
      final saved = await repository.setFavorite(owner, outfit.id,
          isFavorite: isFavorite);
      if (generation != _generation) return;
      _replace(saved);
    } catch (_) {
      if (generation != _generation) rethrow;
      _replace(before);
      rethrow;
    } finally {
      if (generation == _generation) {
        _favoriteBusy.remove(outfit.id);
        _notify();
      }
    }
  }

  /// Favourite button on a recommendation: an unsaved outfit is saved as a
  /// favourite; a saved one has its flag toggled. Removing the favourite
  /// never deletes the saved outfit.
  Future<void> toggleRecommendationFavorite({
    required List<String> clothingItemIds,
    required String defaultName,
    ClothingOccasion? occasion,
    ClothingSeason? season,
  }) async {
    final fingerprint = SavedOutfit.fingerprintOf(clothingItemIds);
    final saved = byFingerprint(fingerprint);
    if (saved != null) {
      await setFavorite(saved, !saved.isFavorite);
      return;
    }
    await saveOutfit(
      clothingItemIds: clothingItemIds,
      name: defaultName,
      isFavorite: true,
      source: SavedOutfitSource.recommended,
      occasion: occasion,
      season: season,
    );
  }

  Future<SavedOutfit> updateOutfit(SavedOutfit outfit) async {
    final repository = _repository;
    if (repository == null || outfit.ownerId != _ownerId) {
      throw StateError('Kombin bu hesaba ait değil.');
    }
    final generation = _generation;
    try {
      final updated = await repository
          .updateOutfit(outfit.copyWith(updatedAt: _clock().toUtc()));
      if (generation == _generation) _replace(updated);
      return updated;
    } on SavedOutfitConflictException catch (conflict) {
      // Show the newest version so the user can re-apply their change.
      if (generation == _generation) _replace(conflict.current);
      rethrow;
    }
  }

  /// Removes the saved outfit only; garments and photos stay untouched.
  Future<void> deleteOutfit(SavedOutfit outfit) async {
    final repository = _repository;
    final owner = _ownerId;
    if (repository == null || owner == null || outfit.ownerId != owner) {
      throw StateError('Kombin bu hesaba ait değil.');
    }
    final generation = _generation;
    await repository.deleteOutfit(owner, outfit.id);
    if (generation != _generation) return;
    _outfits = List<SavedOutfit>.unmodifiable(
        _outfits.where((entry) => entry.id != outfit.id));
    _notify();
  }

  void _replace(SavedOutfit outfit) {
    _outfits = List<SavedOutfit>.unmodifiable([
      for (final entry in _outfits) entry.id == outfit.id ? outfit : entry,
    ]);
    _notify();
  }

  bool _notifyScheduled = false;

  /// Listeners are screens; if a change happens while Flutter is building
  /// (e.g. a screen reloads in didUpdateWidget), notify after that frame.
  void _notify() {
    if (_disposed) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      if (_notifyScheduled) return;
      _notifyScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _notifyScheduled = false;
        if (!_disposed) notifyListeners();
      });
      return;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    requestedTab.dispose();
    super.dispose();
  }
}

import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/onboarding/services/preferences_store.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository_factory.dart';
import 'package:smartclothes/features/style_box/services/style_box_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';

enum StyleBoxStatus { unavailable, loading, ready, error }

/// Turkish message for Stil Kutusu failures.
String styleBoxErrorMessage(Object error) =>
    error is StyleBoxValidationException
        ? error.message
        : 'İşlem tamamlanamadı; hiçbir değişiklik yapılmadı. Tekrar dene.';

/// Shared Stil Kutusu state.
///
/// Inputs all live on the device: garments (read once per account, then
/// updated in place from wear / wardrobe changes), style preferences,
/// saved outfits, current weather and the user's wishlist/feedback. Any
/// change schedules one recomputation; requests arriving meanwhile are
/// merged, and a result for an older input or another account is dropped.
/// Large wardrobes are analyzed in a background isolate.
class StyleBoxController extends ChangeNotifier {
  StyleBoxController({
    StyleBoxRepository Function()? repositoryResolver,
    WardrobeRepository Function()? wardrobeResolver,
    PreferencesStore preferencesStore = const PreferencesStore(),
    DateTime Function()? clock,
    SavedOutfitsController? savedOutfits,
    WeatherController? weather,
    WearHistoryController? wearHistory,
    this.isolateThreshold = 250,
    this.debounce = const Duration(milliseconds: 120),
  })  : _repositoryResolver =
            repositoryResolver ?? StyleBoxRepositoryFactory.forCurrentSession,
        _wardrobeResolver =
            wardrobeResolver ?? WardrobeRepositoryFactory.forCurrentSession,
        _preferencesStore = preferencesStore,
        _clock = clock ?? DateTime.now,
        _savedOverride = savedOutfits,
        _weatherOverride = weather,
        _wearOverride = wearHistory;

  static StyleBoxController? _instance;

  static StyleBoxController get instance => _instance ??= StyleBoxController();

  @visibleForTesting
  static set instance(StyleBoxController controller) => _instance = controller;

  final StyleBoxRepository Function() _repositoryResolver;
  final WardrobeRepository Function() _wardrobeResolver;
  final PreferencesStore _preferencesStore;
  final DateTime Function() _clock;
  final SavedOutfitsController? _savedOverride;
  final WeatherController? _weatherOverride;
  final WearHistoryController? _wearOverride;

  /// Wardrobes larger than this are analyzed off the UI thread.
  final int isolateThreshold;
  final Duration debounce;

  static const _scoring = StyleBoxScoringService();

  SavedOutfitsController get _saved =>
      _savedOverride ?? SavedOutfitsController.instance;
  WeatherController get _weather =>
      _weatherOverride ?? WeatherController.instance;
  WearHistoryController get _wear =>
      _wearOverride ?? WearHistoryController.instance;

  StyleBoxRepository? _repository;
  String? _ownerId;
  int _generation = 0; // account / reset
  int _inputVersion = 0; // any input change
  bool _disposed = false;
  bool _listening = false;
  Timer? _debounceTimer;
  Future<void>? _loading;
  Completer<void>? _pending;

  StyleBoxStatus _status = StyleBoxStatus.unavailable;
  String? _error;
  List<ClothingItem> _wardrobe = const [];
  OutfitPersonalization _personalization = const OutfitPersonalization();
  bool _includeDressesAndSkirts = false;
  StyleBoxUserData _userData = StyleBoxUserData.empty;
  StyleBoxResult? _result;
  bool _computing = false;

  StyleBoxStatus get status => _status;
  String? get error => _error;
  String? get ownerId => _ownerId;
  StyleBoxResult? get result => _result;
  bool get isComputing => _computing;
  List<ClothingItem> get wardrobe => _wardrobe;
  StyleBoxUserData get userData => _userData;
  bool get includeDressesAndSkirts => _includeDressesAndSkirts;
  DateTime now() => _clock();

  bool isWishlisted(String templateId) =>
      _userData.wishlist[templateId]?.isActive ?? false;

  /// Wishlist templates, newest first.
  List<ClothingTemplate> get wishlist {
    final entries =
        _userData.wishlist.values.where((entry) => entry.isActive).toList()
          ..sort((a, b) {
            final byDate = b.createdAt.compareTo(a.createdAt);
            return byDate != 0 ? byDate : a.templateId.compareTo(b.templateId);
          });
    return [
      for (final entry in entries)
        if (clothingTemplatesById[entry.templateId] case final t?) t,
    ];
  }

  List<ClothingTemplate> get hiddenTemplates => [
        for (final id
            in (_userData.idsWith(StyleBoxFeedbackType.notInterested).toList()
              ..sort()))
          if (clothingTemplatesById[id] case final t?) t,
      ];

  StyleBoxPreferences get preferences => StyleBoxPreferences(
        personalization: _personalization,
        includeDressesAndSkirts: _includeDressesAndSkirts,
        hiddenTemplateIds:
            _userData.idsWith(StyleBoxFeedbackType.notInterested),
        ownedTemplateIds: _userData.idsWith(StyleBoxFeedbackType.alreadyOwned),
      );

  static String settingsKey(String ownerId) =>
      'smartclothes.styleBoxSettings.v1.${Uri.encodeComponent(ownerId)}';

  /// Loads the account's inputs once (repeat calls are free).
  Future<void> initialize(String? ownerId) {
    if (ownerId == _ownerId &&
        _status != StyleBoxStatus.unavailable &&
        _status != StyleBoxStatus.error) {
      return _loading ?? Future<void>.value();
    }
    if (ownerId == null &&
        _ownerId == null &&
        _status == StyleBoxStatus.unavailable) {
      return Future<void>.value();
    }
    final generation = ++_generation;
    _ownerId = ownerId;
    _reset();
    _listen();
    if (ownerId == null) {
      _status = StyleBoxStatus.unavailable;
      _notify();
      return Future<void>.value();
    }
    try {
      _repository = _repositoryResolver();
    } catch (_) {
      _repository = null;
      _status = StyleBoxStatus.unavailable;
      _notify();
      return Future<void>.value();
    }
    return _loading = _load(generation);
  }

  /// Re-reads everything for the current account (pull to refresh, retry,
  /// profile changes).
  Future<void> refresh() {
    final owner = _ownerId;
    if (owner == null || _repository == null) return Future<void>.value();
    return _loading = _load(++_generation);
  }

  void _reset() {
    _debounceTimer?.cancel();
    _wardrobe = const [];
    _personalization = const OutfitPersonalization();
    _includeDressesAndSkirts = false;
    _userData = StyleBoxUserData.empty;
    _result = null;
    _error = null;
    _computing = false;
  }

  Future<void> _load(int generation) async {
    final owner = _ownerId!;
    final repository = _repository!;
    _status = StyleBoxStatus.loading;
    _error = null;
    _notify();
    try {
      final wearWardrobe =
          _wear.ownerId == owner ? _wear.wardrobeById?.values.toList() : null;
      final results = await Future.wait<Object?>([
        wearWardrobe != null
            ? Future.value(wearWardrobe)
            : _wardrobeResolver().listItems(owner),
        repository.load(owner),
        _loadPersonalization(owner),
        SharedPreferences.getInstance()
            .then((prefs) => prefs.getBool(settingsKey(owner)) ?? false),
      ]);
      if (generation != _generation) return;
      _wardrobe = [
        for (final item in results[0] as List<ClothingItem>)
          if (item.ownerId == owner) item,
      ];
      _userData = results[1] as StyleBoxUserData;
      _personalization = results[2] as OutfitPersonalization;
      _includeDressesAndSkirts = results[3] as bool;
      await _compute(generation);
    } catch (_) {
      if (generation != _generation) return;
      _status = StyleBoxStatus.error;
      _error = 'Stil Kutusu yüklenemedi.';
      _notify();
    }
  }

  Future<OutfitPersonalization> _loadPersonalization(String owner) async {
    try {
      return OutfitPersonalization.fromPreferences(
          await _preferencesStore.load(owner));
    } catch (_) {
      // Preferences are optional: work from wardrobe and potential only.
      return const OutfitPersonalization();
    }
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    _saved.addListener(_onInputChanged);
    _weather.addListener(_onInputChanged);
    _wear.addListener(_onWearChanged);
    _wear.addGarmentListener(_onGarmentsChanged);
  }

  List<SavedOutfit> get _savedOutfits =>
      _saved.ownerId == _ownerId ? _saved.outfits : const <SavedOutfit>[];

  WeatherContext? get _weatherContext {
    try {
      return _weather.weatherContext;
    } catch (_) {
      return null;
    }
  }

  // Cache keys of the inputs we listen to, so unrelated notifications do
  // not trigger a recomputation.
  Object? _savedKey;
  Object? _weatherKey;
  Object? _wardrobeKey;

  void _onInputChanged() {
    if (_status != StyleBoxStatus.ready) return;
    final savedKey = Object.hashAll(
        _savedOutfits.map((o) => '${o.id}:${o.revision}:${o.isFavorite}'));
    final weather = _weatherContext;
    final weatherKey = weather == null
        ? null
        : '${weather.temperature.round()}|${weather.isRainy}|'
            '${weather.isSnowy}|${weather.windSpeedKmh?.round()}';
    if (savedKey == _savedKey && weatherKey == _weatherKey) return;
    schedule();
  }

  /// The wear controller keeps the freshest wardrobe (wardrobe screen
  /// edits, wear actions): follow it when it belongs to this account.
  void _onWearChanged() {
    if (_status != StyleBoxStatus.ready || _wear.ownerId != _ownerId) return;
    final wardrobe = _wear.wardrobeById;
    if (wardrobe == null || identical(wardrobe, _wardrobeKey)) return;
    _wardrobeKey = wardrobe;
    final next = [
      for (final item in wardrobe.values)
        if (item.ownerId == _ownerId) item,
    ];
    if (_sameWardrobe(next)) return;
    _wardrobe = next;
    schedule();
  }

  void _onGarmentsChanged(List<ClothingItem> changed) {
    if (_ownerId == null) return;
    final byId = {for (final item in changed) item.id: item};
    _wardrobe = [for (final item in _wardrobe) byId[item.id] ?? item];
    schedule();
  }

  bool _sameWardrobe(List<ClothingItem> next) {
    if (next.length != _wardrobe.length) return false;
    String key(ClothingItem i) =>
        '${i.id}|${i.updatedAt.microsecondsSinceEpoch}|${i.laundryStatus.name}'
        '|${i.wearCount}';
    final a = {for (final item in _wardrobe) key(item)};
    return next.every((item) => a.contains(key(item)));
  }

  /// Replaces the wardrobe (e.g. after the user added a garment).
  void updateWardrobe(String ownerId, List<ClothingItem> items) {
    if (ownerId != _ownerId) return;
    _wardrobe = [
      for (final item in items)
        if (item.ownerId == ownerId) item,
    ];
    schedule();
  }

  /// Requests a recomputation; calls within [debounce] are merged.
  Future<void> schedule() {
    _inputVersion++;
    final completer = _pending ??= Completer<void>();
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () {
      _pending = null;
      _compute(_generation).whenComplete(() {
        if (!completer.isCompleted) completer.complete();
      });
    });
    return completer.future;
  }

  Future<void> _compute(int generation) async {
    final owner = _ownerId;
    if (owner == null) return;
    final version = ++_inputVersion;
    final weather = _weatherContext;
    final saved = _savedOutfits;
    _savedKey = Object.hashAll(
        saved.map((o) => '${o.id}:${o.revision}:${o.isFavorite}'));
    _weatherKey = weather == null
        ? null
        : '${weather.temperature.round()}|${weather.isRainy}|'
            '${weather.isSnowy}|${weather.windSpeedKmh?.round()}';
    final input = StyleBoxInput(
      ownerId: owner,
      wardrobe: List.unmodifiable(_wardrobe),
      preferences: preferences,
      now: _clock(),
      weather: weather,
      savedOutfits: List.unmodifiable(saved),
    );
    _computing = true;
    _notify();
    try {
      final result = input.wardrobe.length > isolateThreshold
          ? await Isolate.run(() => _scoring.run(input))
          : _scoring.run(input);
      // A newer input or another account arrived meanwhile: drop this one.
      if (generation != _generation || version != _inputVersion) return;
      _result = result;
      _status = StyleBoxStatus.ready;
      _error = null;
    } catch (_) {
      if (generation != _generation || version != _inputVersion) return;
      _status = StyleBoxStatus.error;
      _error = 'Stil Kutusu analizi yapılamadı.';
    }
    _computing = false;
    _notify();
  }

  // Wishlist and feedback --------------------------------------------------

  Future<T> _mutate<T>(
      Future<T> Function(StyleBoxRepository repo, String owner) action) async {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null) {
      throw StateError('Stil Kutusu için giriş yap veya demo modunu aç.');
    }
    final generation = _generation;
    final value = await action(repository, owner);
    if (generation == _generation) {
      _userData = await repository.load(owner);
      if (generation == _generation) await schedule();
    }
    return value;
  }

  Future<void> toggleWishlist(String templateId) =>
      _mutate((repo, owner) => isWishlisted(templateId)
          ? repo.removeFromWishlist(owner, templateId)
          : repo.addToWishlist(owner, templateId));

  Future<void> addToWishlist(String templateId) =>
      _mutate((repo, owner) => repo.addToWishlist(owner, templateId));

  Future<void> removeFromWishlist(String templateId) =>
      _mutate((repo, owner) => repo.removeFromWishlist(owner, templateId));

  /// "Bunu istemiyorum".
  Future<void> hide(String templateId) => _mutate((repo, owner) =>
      repo.setFeedback(owner, templateId, StyleBoxFeedbackType.notInterested));

  /// Brings a hidden or "owned" suggestion back.
  Future<void> restore(String templateId) =>
      _mutate((repo, owner) => repo.clearFeedback(owner, templateId));

  /// "Zaten sahibim", optionally linked to one of the user's garments.
  Future<void> markOwned(String templateId, {String? clothingItemId}) =>
      _mutate((repo, owner) => repo.setFeedback(
            owner,
            templateId,
            StyleBoxFeedbackType.alreadyOwned,
            linkedClothingItemId: clothingItemId,
          ));

  /// The user saved a real garment from a suggestion: include it and record
  /// the suggestion as fulfilled. If recording fails the garment stays.
  Future<void> garmentAdded(String templateId, ClothingItem item) async {
    final owner = _ownerId;
    if (owner == null || item.ownerId != owner) return;
    _wardrobe = [
      for (final existing in _wardrobe)
        if (existing.id != item.id) existing,
      item,
    ];
    await markOwned(templateId, clothingItemId: item.id);
  }

  Future<void> setIncludeDressesAndSkirts(bool value) async {
    final owner = _ownerId;
    if (owner == null) return;
    _includeDressesAndSkirts = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(settingsKey(owner), value);
    await schedule();
  }

  bool _notifyScheduled = false;

  void _notify() {
    if (_disposed) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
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
    _debounceTimer?.cancel();
    if (_listening) {
      _saved.removeListener(_onInputChanged);
      _weather.removeListener(_onInputChanged);
      _wear.removeListener(_onWearChanged);
      _wear.removeGarmentListener(_onGarmentsChanged);
    }
    super.dispose();
  }
}

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:smartclothes/features/outfits/services/usage_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository_factory.dart';
import 'package:smartclothes/features/wear_history/services/wardrobe_usage_statistics_service.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';

enum WearHistoryStatus { unavailable, loading, ready, error }

/// Turkish message for any wear-history failure.
String wearErrorMessage(Object error) {
  if (error is DuplicateWearException) return error.message;
  if (error is WearBlockedException) return error.message;
  if (error is WearEntryNotFoundException) return error.message;
  if (error is WearValidationException) return error.message;
  if (error is FirebaseException &&
      (error.code == 'unavailable' || error.code == 'deadline-exceeded')) {
    return 'İnternet bağlantısı yok; kayıt yapılmadı. Bağlanınca tekrar dene.';
  }
  return 'İşlem tamamlanamadı; hiçbir değişiklik yapılmadı. Tekrar dene.';
}

/// Shared wear-history state (home summary, history screen, garment usage,
/// recommendation scoring).
///
/// Per account it reads, once: the garments (for counters) and a bounded
/// window of recent entries (last 30 days + current month) plus the entry
/// count. Longer history is paged in the history screen. Mutations update
/// these caches in place; another account resets everything and late
/// results for the old account are ignored.
class WearHistoryController extends ChangeNotifier {
  WearHistoryController({
    WearHistoryRepository Function()? repositoryResolver,
    WardrobeRepository Function()? wardrobeResolver,
    DateTime Function()? clock,
  })  : _repositoryResolver = repositoryResolver ??
            WearHistoryRepositoryFactory.forCurrentSession,
        _wardrobeResolver =
            wardrobeResolver ?? WardrobeRepositoryFactory.forCurrentSession,
        _clock = clock ?? DateTime.now;

  static WearHistoryController? _instance;

  static WearHistoryController get instance =>
      _instance ??= WearHistoryController();

  @visibleForTesting
  static set instance(WearHistoryController controller) =>
      _instance = controller;

  final WearHistoryRepository Function() _repositoryResolver;
  final WardrobeRepository Function() _wardrobeResolver;
  final DateTime Function() _clock;
  static const _tracking = WearTrackingService();
  static const _statistics = WardrobeUsageStatisticsService();

  WearHistoryRepository? _repository;
  WardrobeRepository? _wardrobeRepository;
  String? _ownerId;
  int _generation = 0;
  bool _disposed = false;
  Future<void>? _loading;

  WearHistoryStatus _status = WearHistoryStatus.unavailable;
  String? _error;
  List<WearHistoryEntry> _recent = const <WearHistoryEntry>[];
  String _windowStart = '';
  int _total = 0;
  Map<String, ClothingItem>? _wardrobe;
  WardrobeUsageStatistics? _statisticsCache;
  final Map<String, Future<RecordWearResult>> _inFlight =
      <String, Future<RecordWearResult>>{};
  final Map<String, List<WearHistoryEntry>> _monthCache =
      <String, List<WearHistoryEntry>>{};
  final Map<String, List<WearHistoryEntry>> _garmentCache =
      <String, List<WearHistoryEntry>>{};

  /// Listeners for garment changes made by wear operations (laundry and
  /// counters), so other screens can update without re-reading.
  final List<void Function(List<ClothingItem>)> _garmentListeners = [];

  WearHistoryStatus get status => _status;
  String? get error => _error;
  String? get ownerId => _ownerId;
  bool get isReady => _status == WearHistoryStatus.ready;
  WearHistoryRepository? get repository => _repository;
  DateTime now() => _clock();

  /// Recent entries (window), newest first.
  List<WearHistoryEntry> get recentEntries => _recent;
  int get totalEntries => _total;
  Map<String, ClothingItem>? get wardrobeById => _wardrobe;

  String get todayLocalDate => localDateOf(_clock().toLocal());

  List<WearHistoryEntry> get todaysEntries =>
      _recent.where((entry) => entry.localDate == todayLocalDate).toList();

  WearHistoryEntry? get latestEntry => _recent.isEmpty ? null : _recent.first;

  WardrobeUsageStatistics get statistics =>
      _statisticsCache ??= _statistics.compute(
        wardrobe: (_wardrobe ?? const <String, ClothingItem>{}).values.toList(),
        recentEntries: _recent,
        totalEntries: _total,
        now: _clock(),
      );

  /// For recommendation scoring; `null` without history (keeps #15 order).
  WearUsageContext? get usageContext => _status == WearHistoryStatus.ready &&
          _total > 0
      ? WearUsageContext.fromEntries(_recent, now: _clock(), hasHistory: true)
      : null;

  bool isRecording(String dedupeKey) => _inFlight.containsKey(dedupeKey);

  void addGarmentListener(void Function(List<ClothingItem>) listener) =>
      _garmentListeners.add(listener);

  void removeGarmentListener(void Function(List<ClothingItem>) listener) =>
      _garmentListeners.remove(listener);

  Future<void> initialize(
    String? ownerId, {
    WearHistoryRepository? repository,
    WardrobeRepository? wardrobe,
    List<ClothingItem>? wardrobeItems,
  }) {
    if (ownerId == _ownerId &&
        _status != WearHistoryStatus.unavailable &&
        _status != WearHistoryStatus.error) {
      if (wardrobeItems != null && ownerId != null) {
        updateWardrobe(ownerId, wardrobeItems);
      }
      return _loading ?? Future<void>.value();
    }
    if (ownerId == null &&
        _ownerId == null &&
        _status == WearHistoryStatus.unavailable) {
      return Future<void>.value();
    }
    final generation = ++_generation;
    _ownerId = ownerId;
    _reset();
    if (ownerId == null) {
      _repository = null;
      _status = WearHistoryStatus.unavailable;
      _notify();
      return Future<void>.value();
    }
    try {
      _repository = repository ?? _repositoryResolver();
      _wardrobeRepository = wardrobe ?? _wardrobeResolver();
    } catch (_) {
      _repository = null;
      _status = WearHistoryStatus.unavailable;
      _notify();
      return Future<void>.value();
    }
    return _loading = _load(generation, wardrobeItems: wardrobeItems);
  }

  void _reset() {
    _recent = const <WearHistoryEntry>[];
    _total = 0;
    _wardrobe = null;
    _error = null;
    _statisticsCache = null;
    _inFlight.clear();
    _monthCache.clear();
    _garmentCache.clear();
  }

  Future<void> refresh() {
    if (_repository == null || _ownerId == null) return Future<void>.value();
    _monthCache.clear();
    _garmentCache.clear();
    return _loading = _load(++_generation);
  }

  Future<void> _load(int generation,
      {List<ClothingItem>? wardrobeItems}) async {
    final owner = _ownerId;
    final repository = _repository;
    final wardrobeRepository = _wardrobeRepository;
    if (owner == null || repository == null) return;
    _status = WearHistoryStatus.loading;
    _error = null;
    _notify();
    final nowLocal = _clock().toLocal();
    final start = WardrobeUsageStatisticsService.windowStart(nowLocal);
    try {
      final results = await Future.wait<Object>([
        repository.getWearHistoryByDate(owner,
            fromLocalDate: start, toLocalDate: localDateOf(nowLocal)),
        repository.countWearEntries(owner),
        if (wardrobeItems == null && wardrobeRepository != null)
          wardrobeRepository.listItems(owner),
      ]);
      if (generation != _generation) return;
      _recent = List.unmodifiable(
          (results[0] as List<WearHistoryEntry>)..sort(compareWearNewestFirst));
      _windowStart = start;
      _total = results[1] as int;
      final items = wardrobeItems ??
          (results.length > 2 ? results[2] as List<ClothingItem> : null);
      _wardrobe = items == null
          ? null
          : {
              for (final item in items)
                if (item.ownerId == owner) item.id: item,
            };
      _statisticsCache = null;
      _status = WearHistoryStatus.ready;
    } catch (_) {
      if (generation != _generation) return;
      _status = WearHistoryStatus.error;
      _error = 'Kullanım geçmişi yüklenemedi.';
    }
    _notify();
  }

  /// Uses a wardrobe the caller already read (no extra read).
  void updateWardrobe(String ownerId, List<ClothingItem> items) {
    if (ownerId != _ownerId) return;
    _wardrobe = {
      for (final item in items)
        if (item.ownerId == ownerId) item.id: item,
    };
    _statisticsCache = null;
    _notify();
  }

  void _mergeGarments(List<ClothingItem> garments) {
    if (garments.isEmpty) return;
    final wardrobe = {...?_wardrobe};
    for (final item in garments) {
      wardrobe[item.id] = item;
    }
    _wardrobe = wardrobe;
    for (final listener in List.of(_garmentListeners)) {
      listener(garments);
    }
  }

  /// Records a wear. Repeated calls for the same garments and day while one
  /// is running share it (double taps); [entryId] is reused on retry.
  Future<RecordWearResult> recordWear({
    required WearDraft draft,
    required String entryId,
    DateTime? day,
    Set<String> dirtyItemIds = const <String>{},
    String? notes,
  }) {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null) {
      return Future.error(
          StateError('Kullanım geçmişi için giriş yap veya demo modunu aç.'));
    }
    final WearHistoryEntry entry;
    try {
      entry = _tracking.buildEntry(
        id: entryId,
        ownerId: owner,
        draft: draft,
        now: _clock(),
        day: day,
        dirtyItemIds: dirtyItemIds,
        notes: notes,
      );
    } on WearValidationException catch (error) {
      return Future.error(error);
    }
    final pending = _inFlight[entry.dedupeKey];
    if (pending != null) return pending;
    for (final existing in _recent) {
      if (existing.dedupeKey == entry.dedupeKey && existing.id != entry.id) {
        return Future.error(DuplicateWearException(existing));
      }
    }
    final isToday = entry.localDate == todayLocalDate;
    final generation = _generation;
    final future =
        repository.recordWear(entry, requireClean: isToday).then((result) {
      if (generation == _generation) {
        if (!result.alreadyRecorded) {
          _total += 1;
          if (result.entry.localDate.compareTo(_windowStart) >= 0) {
            _recent = List.unmodifiable(<WearHistoryEntry>[
              result.entry,
              ..._recent
            ]..sort(compareWearNewestFirst));
          }
        }
        _invalidateFor(result.entry);
        _mergeGarments(result.garments);
      }
      return result;
    });
    _inFlight[entry.dedupeKey] = future;
    _notify();
    future.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (generation != _generation) return;
      _inFlight.remove(entry.dedupeKey);
      _statisticsCache = null;
      _notify();
    });
    return future;
  }

  /// "Geri Al": idempotent; only garments still dirtied by this entry go
  /// back to clean.
  Future<RemoveWearResult> undoWear(String entryId) =>
      _remove(entryId, undo: true);

  /// Removes a record from history; laundry stays as it is.
  Future<RemoveWearResult> deleteEntry(String entryId) =>
      _remove(entryId, undo: false);

  Future<RemoveWearResult> _remove(String entryId, {required bool undo}) async {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null) {
      throw StateError('Kullanım geçmişi kullanılamıyor.');
    }
    final generation = _generation;
    final removed = _recent.where((entry) => entry.id == entryId).firstOrNull;
    final result = undo
        ? await repository.undoWear(owner, entryId)
        : await repository.deleteWearEntry(owner, entryId);
    if (generation != _generation) return result;
    if (result.wasPresent) {
      _total = _total > 0 ? _total - 1 : 0;
    }
    _recent = List.unmodifiable(_recent.where((entry) => entry.id != entryId));
    if (removed != null) _invalidateFor(removed);
    _monthCache.removeWhere(
        (_, entries) => entries.any((entry) => entry.id == entryId));
    _garmentCache.clear();
    _mergeGarments(result.garments);
    _statisticsCache = null;
    _notify();
    return result;
  }

  Future<WearHistoryEntry> updateNotes(String entryId, String? notes) async {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null) {
      throw StateError('Kullanım geçmişi kullanılamıyor.');
    }
    final generation = _generation;
    final updated = await repository.updateWearNotes(owner, entryId, notes);
    if (generation != _generation) return updated;
    _recent = List.unmodifiable([
      for (final entry in _recent) entry.id == entryId ? updated : entry,
    ]);
    for (final key in _monthCache.keys.toList()) {
      _monthCache[key] = [
        for (final entry in _monthCache[key]!)
          entry.id == entryId ? updated : entry,
      ];
    }
    _garmentCache.clear();
    _notify();
    return updated;
  }

  /// Entries of a calendar month (`yyyy-MM`), cached per account.
  Future<List<WearHistoryEntry>> entriesForMonth(int year, int month) async {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null) return const [];
    final key = '$year-${month.toString().padLeft(2, '0')}';
    final cached = _monthCache[key];
    if (cached != null) return cached;
    final first = DateTime(year, month);
    final last = DateTime(year, month + 1, 0);
    final generation = _generation;
    final entries = await repository.getWearHistoryByDate(owner,
        fromLocalDate: localDateOf(first), toLocalDate: localDateOf(last));
    if (generation == _generation) _monthCache[key] = entries;
    return entries;
  }

  /// Latest records of one garment (one query, cached until a change).
  Future<List<WearHistoryEntry>> entriesForGarment(String itemId,
      {int limit = 5}) async {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null) return const [];
    final cached = _garmentCache[itemId];
    if (cached != null) return cached;
    final generation = _generation;
    final entries =
        await repository.getWearHistoryByGarment(owner, itemId, limit: limit);
    if (generation == _generation) _garmentCache[itemId] = entries;
    return entries;
  }

  void _invalidateFor(WearHistoryEntry entry) {
    _monthCache.remove(entry.localDate.substring(0, 7));
    for (final id in entry.clothingItemIds) {
      _garmentCache.remove(id);
    }
    _statisticsCache = null;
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
    super.dispose();
  }
}

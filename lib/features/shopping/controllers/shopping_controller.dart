import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:smartclothes/features/shopping/models/shopping_budget.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/models/shopping_preferences.dart';
import 'package:smartclothes/features/shopping/models/shopping_recommendation.dart';
import 'package:smartclothes/features/shopping/repositories/shopping_repository.dart';
import 'package:smartclothes/features/shopping/repositories/shopping_repository_factory.dart';
import 'package:smartclothes/features/shopping/services/shopping_budget_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_priority_service.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

enum ShoppingLoadStatus { unavailable, loading, ready, error }

/// Shopping list, preferences and the monthly budget of the signed-in
/// account (or demo). Wardrobe signals come from [StyleBoxController].
class ShoppingController extends ChangeNotifier {
  ShoppingController({
    ShoppingRepository Function()? repositoryResolver,
    StyleBoxController? styleBox,
    DateTime Function()? clock,
    this.purchasePageSize = 20,
  })  : _repositoryResolver =
            repositoryResolver ?? ShoppingRepositoryFactory.forCurrentSession,
        _styleBoxOverride = styleBox,
        _clock = clock ?? DateTime.now;

  static ShoppingController? _instance;

  static ShoppingController get instance => _instance ??= ShoppingController();

  @visibleForTesting
  static set instance(ShoppingController controller) => _instance = controller;

  final ShoppingRepository Function() _repositoryResolver;
  final StyleBoxController? _styleBoxOverride;
  final DateTime Function() _clock;
  final int purchasePageSize;

  static const _budgetService = ShoppingBudgetService();
  static const _priority = ShoppingPriorityService();

  StyleBoxController get styleBox =>
      _styleBoxOverride ?? StyleBoxController.instance;

  ShoppingRepository? _repository;
  String? _ownerId;
  int _generation = 0;
  Future<void>? _loading;
  bool _disposed = false;
  bool _listening = false;

  ShoppingLoadStatus _status = ShoppingLoadStatus.unavailable;
  String? _error;
  ShoppingData _data = ShoppingData.empty;
  String _month = '';
  final Map<String, Future<ShoppingListItem>> _purchasesInFlight = {};
  final Set<String> _busy = <String>{};

  List<ShoppingListItem> _purchases = const [];
  (int, String)? _purchaseCursor;
  bool _purchasesLoaded = false;
  bool _loadingPurchases = false;

  ShoppingLoadStatus get status => _status;
  String? get error => _error;
  String? get ownerId => _ownerId;
  List<ShoppingListItem> get items => _data.items;
  ShoppingPreferences get preferences => _data.preferences;
  MonthlyBudget? get monthBudget => _data.monthBudget;
  String get month => _month;
  DateTime now() => _clock();
  bool isBusy(String itemId) => _busy.contains(itemId);

  List<ShoppingListItem> get purchaseHistory => _purchases;
  bool get hasMorePurchases => _purchaseCursor != null;
  bool get purchasesLoaded => _purchasesLoaded;

  ShoppingListItem? itemById(String id) =>
      _data.items.where((item) => item.id == id).firstOrNull;

  List<ShoppingListItem> itemsWith(ShoppingStatus status) => [
        for (final item in _data.items)
          if (item.status == status) item
      ];

  List<ShoppingListItem> get activeItems => [
        for (final item in _data.items)
          if (item.status.isActive) item
      ];

  BudgetSummary get summary => _budgetService.summarize(
        items: _data.items,
        now: _clock(),
        monthBudget: _data.monthBudget,
        defaultMonthlyBudgetMinor: _data.preferences.monthlyBudgetMinor,
      );

  Map<String, ClothingItem> get _wardrobeById => {
        for (final garment in styleBox.wardrobe)
          if (garment.ownerId == _ownerId) garment.id: garment,
      };

  /// Every active item, evaluated (unsorted).
  List<ShoppingRecommendation> recommendations() {
    final budget = summary;
    final result = styleBox.ownerId == _ownerId ? styleBox.result : null;
    final wardrobe = _wardrobeById;
    return [
      for (final item in activeItems)
        _priority.evaluate(
          item,
          styleBox: item.templateId == null
              ? null
              : result?.byTemplate(item.templateId!),
          budget: budget,
          maxItemPriceMinor: _data.preferences.maxItemPriceMinor,
          wardrobe: wardrobe,
          analysis: result?.analysis,
        ),
    ];
  }

  List<ShoppingRecommendation> sorted(ShoppingSort sort) =>
      ShoppingPriorityService.sort(recommendations(), sort);

  /// Evaluation of any item (also purchased ones, for cost per wear).
  ShoppingRecommendation evaluate(ShoppingListItem item) {
    final result = styleBox.ownerId == _ownerId ? styleBox.result : null;
    return _priority.evaluate(
      item,
      styleBox:
          item.templateId == null ? null : result?.byTemplate(item.templateId!),
      budget: summary,
      maxItemPriceMinor: _data.preferences.maxItemPriceMinor,
      wardrobe: _wardrobeById,
      analysis: result?.analysis,
    );
  }

  /// Active items whose known target price fits the budget limits.
  int get itemsWithinBudget {
    final s = summary;
    return activeItems
        .where((item) =>
            ShoppingBudgetService.fitsBudget(item, s,
                maxItemPriceMinor: _data.preferences.maxItemPriceMinor) ==
            true)
        .length;
  }

  ShoppingListItem? itemForTemplate(String templateId) => itemById(templateId);

  // Loading ----------------------------------------------------------------

  Future<void> initialize(String? ownerId) {
    final month = monthKeyOf(_clock().toLocal());
    if (ownerId == _ownerId &&
        month == _month &&
        _status != ShoppingLoadStatus.unavailable &&
        _status != ShoppingLoadStatus.error) {
      return _loading ?? Future<void>.value();
    }
    if (ownerId == null &&
        _ownerId == null &&
        _status == ShoppingLoadStatus.unavailable) {
      return Future<void>.value();
    }
    final generation = ++_generation;
    _ownerId = ownerId;
    _month = month;
    _reset();
    _listen();
    if (ownerId == null) {
      _status = ShoppingLoadStatus.unavailable;
      _notify();
      return Future<void>.value();
    }
    try {
      _repository = _repositoryResolver();
    } catch (_) {
      _repository = null;
      _status = ShoppingLoadStatus.unavailable;
      _notify();
      return Future<void>.value();
    }
    return _loading = _load(generation);
  }

  Future<void> refresh() {
    if (_ownerId == null || _repository == null) return Future<void>.value();
    _month = monthKeyOf(_clock().toLocal());
    return _loading = _load(++_generation);
  }

  void _reset() {
    _seenStyleBoxData = null;
    _data = ShoppingData.empty;
    _error = null;
    _purchases = const [];
    _purchaseCursor = null;
    _purchasesLoaded = false;
    _purchasesInFlight.clear();
    _busy.clear();
  }

  Future<void> _load(int generation) async {
    final owner = _ownerId!;
    _status = ShoppingLoadStatus.loading;
    _error = null;
    _notify();
    try {
      final data = await _repository!.load(owner, month: _month);
      if (generation != _generation) return;
      _data = ShoppingData(
        items: [
          for (final item in data.items)
            if (item.ownerId == owner) item,
        ],
        preferences: data.preferences,
        monthBudget: data.monthBudget,
      );
      _status = ShoppingLoadStatus.ready;
      _seenStyleBoxData = styleBox.userData;
      _notify();
    } catch (_) {
      if (generation != _generation) return;
      _status = ShoppingLoadStatus.error;
      _error = 'Alışveriş listesi yüklenemedi.';
      _notify();
    }
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    styleBox.addListener(_onStyleBoxChanged);
  }

  Object? _seenStyleBoxData;

  /// Stil Kutusu writes the same wishlist records (add/remove/hide): reload
  /// the list quietly when its data changed, otherwise just repaint.
  void _onStyleBoxChanged() {
    final data = styleBox.userData;
    if (styleBox.ownerId == _ownerId &&
        _status == ShoppingLoadStatus.ready &&
        _seenStyleBoxData != null &&
        !identical(data, _seenStyleBoxData)) {
      _seenStyleBoxData = data;
      _quietReload(_generation);
    } else {
      _seenStyleBoxData ??= data;
    }
    _notify();
  }

  Future<void> _quietReload(int generation) async {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null) return;
    try {
      final data = await repository.load(owner, month: _month);
      if (generation != _generation) return;
      _data = data;
      _notify();
    } catch (_) {
      // Keep the last good data; the next action or refresh retries.
    }
  }

  // Mutations ----------------------------------------------------------------

  Future<T> _mutate<T>(
      Future<T> Function(ShoppingRepository repo, String owner) action,
      {bool styleBoxChanged = true}) async {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null) {
      throw StateError('Alışveriş listesi için giriş yap veya demo modunu aç.');
    }
    final generation = _generation;
    final value = await action(repository, owner);
    if (generation == _generation) {
      final data = await repository.load(owner, month: _month);
      if (generation == _generation) {
        _data = data;
        if (_purchasesLoaded) await _reloadPurchases(generation);
        _notify();
        // Stil Kutusu reads the same records for its wishlist.
        if (styleBoxChanged && styleBox.ownerId == owner) {
          await styleBox.refresh();
          _seenStyleBoxData = styleBox.userData;
        }
      }
    }
    return value;
  }

  Future<T> _guard<T>(String itemId, Future<T> Function() action) async {
    _busy.add(itemId);
    _notify();
    try {
      return await action();
    } finally {
      _busy.remove(itemId);
      _notify();
    }
  }

  Future<ShoppingListItem> addTemplate(String templateId) =>
      _mutate((repo, owner) => repo.addTemplateItem(owner, templateId));

  Future<ShoppingListItem> addManual({
    required String name,
    ClothingCategory? category,
    String? preferredColor,
    String? preferredSize,
    String? preferredBrand,
    String? preferredRetailerId,
    int? targetPriceMinor,
    ShoppingPriority priority = ShoppingPriority.normal,
    String? notes,
  }) {
    final owner = _ownerId;
    if (owner == null) {
      return Future.error(
          StateError('Alışveriş listesi için giriş yap veya demo modunu aç.'));
    }
    final now = _clock().toUtc();
    final stamp = DateTime.fromMillisecondsSinceEpoch(
        now.millisecondsSinceEpoch,
        isUtc: true);
    final item = ShoppingListItem(
      id: newManualItemId(),
      ownerId: owner,
      name: name.trim(),
      category: category,
      preferredColor: preferredColor,
      preferredSize: preferredSize,
      preferredBrand: preferredBrand,
      preferredRetailerId: preferredRetailerId,
      targetPriceMinor: targetPriceMinor,
      priority: priority,
      notes: notes,
      createdAt: stamp,
      updatedAt: stamp,
    );
    return _mutate((repo, _) => repo.addManualItem(item),
        styleBoxChanged: false);
  }

  Future<ShoppingListItem> updateItem(ShoppingListItem item) => _guard(
      item.id,
      () =>
          _mutate((repo, _) => repo.updateItem(item), styleBoxChanged: false));

  Future<ShoppingListItem> setStatus(String itemId, ShoppingStatus status) =>
      _guard(
          itemId,
          () =>
              _mutate((repo, owner) => repo.setStatus(owner, itemId, status)));

  /// A double tap or a retry returns the same in-flight / stored purchase.
  Future<ShoppingListItem> markPurchased(
      String itemId, PurchaseDetails details) {
    final running = _purchasesInFlight[itemId];
    if (running != null) return running;
    final future = _guard(
        itemId,
        () => _mutate(
            (repo, owner) => repo.markPurchased(owner, itemId, details)));
    _purchasesInFlight[itemId] = future;
    future.whenComplete(() {
      if (identical(_purchasesInFlight[itemId], future)) {
        _purchasesInFlight.remove(itemId);
      }
    }).ignore();
    return future;
  }

  Future<ShoppingListItem> cancelPurchase(String itemId) => _guard(itemId,
      () => _mutate((repo, owner) => repo.cancelPurchase(owner, itemId)));

  /// After the garment was saved in the editor. The purchase stays even if
  /// this fails; the garment is never removed.
  Future<ShoppingListItem> garmentAdded(
      ShoppingListItem item, ClothingItem garment) async {
    final linked = await _mutate(
        (repo, owner) => repo.linkGarment(owner, item.id, garment.id),
        styleBoxChanged: false);
    final templateId = item.templateId;
    if (templateId != null && styleBox.ownerId == _ownerId) {
      // Fulfils the Stil Kutusu suggestion and re-analyzes the wardrobe.
      await styleBox.garmentAdded(templateId, garment);
    } else if (styleBox.ownerId == _ownerId) {
      styleBox.updateWardrobe(_ownerId!,
          [...styleBox.wardrobe.where((g) => g.id != garment.id), garment]);
    }
    return linked;
  }

  /// Removes the list entry; a linked garment is kept.
  Future<void> deleteItem(String itemId) =>
      _mutate((repo, owner) => repo.deleteItem(owner, itemId));

  Future<ShoppingPreferences> savePreferences(ShoppingPreferences value) =>
      _mutate((repo, owner) => repo.savePreferences(owner, value),
          styleBoxChanged: false);

  Future<MonthlyBudget?> setMonthlyBudget(int? limitMinor) =>
      _mutate((repo, owner) => repo.setMonthlyBudget(owner, _month, limitMinor),
          styleBoxChanged: false);

  // Purchase history (paged) -------------------------------------------------

  Future<void> loadPurchases() async {
    final owner = _ownerId;
    final repository = _repository;
    if (owner == null || repository == null || _loadingPurchases) return;
    final generation = _generation;
    _loadingPurchases = true;
    try {
      final page =
          await repository.listPurchases(owner, limit: purchasePageSize);
      if (generation != _generation) return;
      _purchases = page.items;
      _purchaseCursor = page.nextCursor;
      _purchasesLoaded = true;
      _notify();
    } finally {
      _loadingPurchases = false;
    }
  }

  Future<void> loadMorePurchases() async {
    final owner = _ownerId;
    final repository = _repository;
    final cursor = _purchaseCursor;
    if (owner == null ||
        repository == null ||
        cursor == null ||
        _loadingPurchases) {
      return;
    }
    final generation = _generation;
    _loadingPurchases = true;
    try {
      final page = await repository.listPurchases(owner,
          limit: purchasePageSize, after: cursor);
      if (generation != _generation) return;
      final seen = {for (final item in _purchases) item.id};
      _purchases = [
        ..._purchases,
        for (final item in page.items)
          if (seen.add(item.id)) item,
      ];
      _purchaseCursor = page.nextCursor;
      _notify();
    } finally {
      _loadingPurchases = false;
    }
  }

  Future<void> _reloadPurchases(int generation) async {
    final page = await _repository!.listPurchases(_ownerId!,
        limit: _purchases.length < purchasePageSize
            ? purchasePageSize
            : _purchases.length);
    if (generation != _generation) return;
    _purchases = page.items;
    _purchaseCursor = page.nextCursor;
  }

  // Notifications --------------------------------------------------------------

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
    if (_listening) styleBox.removeListener(_onStyleBoxChanged);
    super.dispose();
  }
}

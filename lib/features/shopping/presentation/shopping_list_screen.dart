import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/data/retailer_catalog.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/models/shopping_recommendation.dart';
import 'package:smartclothes/features/shopping/presentation/retailer_selection_screen.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_actions.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_item_form_screen.dart';
import 'package:smartclothes/features/shopping/presentation/widgets/shopping_widgets.dart';
import 'package:smartclothes/features/shopping/services/shopping_link_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_priority_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_budget_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';

extension ShoppingSortLabel on ShoppingSort {
  String get label => switch (this) {
        ShoppingSort.smart => 'Akıllı öncelik',
        ShoppingSort.manualPriority => 'Benim önceliğim',
        ShoppingSort.priceLowToHigh => 'Hedef fiyat (artan)',
        ShoppingSort.priceHighToLow => 'Hedef fiyat (azalan)',
        ShoppingSort.newest => 'En yeni',
      };
}

/// The one shopping list: active items, purchases and dropped items.
class ShoppingListScreen extends StatefulWidget {
  const ShoppingListScreen({
    super.key,
    required this.controller,
    this.linkService = const ShoppingLinkService(),
    this.images,
    this.wardrobeRepository,
    this.initialTab = 0,
  });

  final ShoppingController controller;
  final ShoppingLinkService linkService;
  final WardrobeImageStore? images;
  final WardrobeRepository? wardrobeRepository;
  final int initialTab;

  @override
  State<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends State<ShoppingListScreen> {
  final _search = TextEditingController();
  ShoppingSort _sort = ShoppingSort.smart;
  ClothingCategory? _category;

  ShoppingController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _search.dispose();
    super.dispose();
  }

  bool _matches(ShoppingListItem item) {
    final q = _search.text.trim().toLowerCase();
    if (_category != null && item.category != _category) return false;
    if (q.isEmpty) return true;
    return [item.name, item.preferredBrand, item.preferredColor, item.notes]
        .whereType<String>()
        .any((text) => text.toLowerCase().contains(q));
  }

  Future<void> _addManual() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ShoppingItemFormScreen(controller: _controller)));

  Future<void> _edit(ShoppingListItem item) =>
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              ShoppingItemFormScreen(controller: _controller, item: item)));

  Future<void> _searchStores(ShoppingListItem item) =>
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => RetailerSelectionScreen(
                controller: _controller,
                itemId: item.id,
                linkService: widget.linkService,
              )));

  Future<void> _purchase(ShoppingListItem item) => confirmPurchase(
        context,
        controller: _controller,
        item: item,
        images: widget.images,
        wardrobeRepository: widget.wardrobeRepository,
      );

  Future<void> _delete(ShoppingListItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Listeden silinsin mi?'),
        content: Text(item.linkedClothingItemId != null
            ? 'Liste kaydı silinir; dolabındaki kıyafet silinmez.'
            : 'Bu kayıt listenden silinecek.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Vazgeç')),
          FilledButton(
              key: const ValueKey('shopping-delete-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Sil')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await runShoppingAction(context, () => _controller.deleteItem(item.id),
        success: 'Kayıt silindi.');
  }

  Future<void> _onMenu(ShoppingListItem item, String action) async {
    switch (action) {
      case 'edit':
        await _edit(item);
      case 'search':
        await _searchStores(item);
      case 'researching':
        await runShoppingAction(context,
            () => _controller.setStatus(item.id, ShoppingStatus.researching));
      case 'wishlist':
        await runShoppingAction(context,
            () => _controller.setStatus(item.id, ShoppingStatus.wishlist));
      case 'purchase':
        await _purchase(item);
      case 'drop':
        await runShoppingAction(context,
            () => _controller.setStatus(item.id, ShoppingStatus.dropped),
            success: 'Vazgeçilenlere taşındı.');
      case 'undo-purchase':
        await runShoppingAction(
            context, () => _controller.cancelPurchase(item.id),
            success: 'Satın alma geri alındı. Dolabındaki kıyafet silinmedi.');
      case 'add-wardrobe':
        await addPurchaseToWardrobe(context,
            controller: _controller,
            item: item,
            images: widget.images,
            wardrobeRepository: widget.wardrobeRepository);
      case 'delete':
        await _delete(item);
    }
  }

  List<PopupMenuEntry<String>> _menu(ShoppingListItem item) {
    PopupMenuItem<String> entry(String value, String text) => PopupMenuItem(
        key: ValueKey('shopping-menu-$value'), value: value, child: Text(text));
    return [
      entry('edit', 'Düzenle'),
      if (item.status.isActive) ...[
        entry('search', 'Mağazada ara'),
        if (item.status == ShoppingStatus.wishlist)
          entry('researching', 'Araştırılıyor olarak işaretle'),
        if (item.status == ShoppingStatus.researching)
          entry('wishlist', 'İstek listesine geri al'),
        entry('purchase', 'Satın aldım'),
        entry('drop', 'Vazgeçtim'),
      ],
      if (item.status == ShoppingStatus.purchased) ...[
        if (item.linkedClothingItemId == null)
          entry('add-wardrobe', 'Gardırobuma ekle'),
        entry('undo-purchase', 'Satın almayı geri al'),
      ],
      if (item.status == ShoppingStatus.dropped)
        entry('wishlist', 'Tekrar listeye al'),
      entry('delete', 'Listeden sil'),
    ];
  }

  Widget _tile(ShoppingListItem item, {ShoppingRecommendation? rec}) {
    final retailer = item.preferredRetailerId == null
        ? null
        : retailersById[item.preferredRetailerId!];
    final lines = <String>[
      if (item.category != null) item.category!.label,
      if (priceLine(item) case final price?) price,
      if (item.status.isActive && item.targetPriceMinor == null)
        'Fiyat henüz belirtilmedi',
      if (retailer != null) 'Mağaza: ${retailer.displayName}',
      if (item.purchasedAt != null)
        'Satın alındı: ${formatDate(item.purchasedAt!)}',
      if (item.status == ShoppingStatus.purchased)
        item.linkedClothingItemId != null
            ? 'Gardırobunda'
            : 'Henüz gardıroba eklenmedi',
      if (rec != null) ...rec.reasons.take(2),
      if (rec?.value.costPerNewOutfitMinor case final c?)
        'Yeni kombin başına ~${money(c)} (hedef fiyat ÷ '
            '${rec!.value.newOutfits} yeni kombin)',
    ];
    return Card(
      key: ValueKey('shopping-item-${item.id}'),
      child: ListTile(
        title: Text(item.name),
        subtitle: Text(lines.join('\n')),
        isThreeLine: lines.length > 1,
        leading: rec == null
            ? null
            : CircleAvatar(
                child: Text('${rec.score}',
                    key: ValueKey('shopping-score-${item.id}'))),
        trailing: _controller.isBusy(item.id)
            ? const SizedBox.square(
                dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : PopupMenuButton<String>(
                key: ValueKey('shopping-menu-${item.id}'),
                tooltip: 'İşlemler',
                onSelected: (action) => _onMenu(item, action),
                itemBuilder: (_) => _menu(item),
              ),
      ),
    );
  }

  Widget _filters() => Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
        child: Column(
          children: [
            TextField(
              key: const ValueKey('shopping-search'),
              controller: _search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Listede ara',
              ),
              onChanged: (_) => setState(() {}),
            ),
            Row(
              children: [
                Expanded(
                  child: DropdownButton<ClothingCategory?>(
                    key: const ValueKey('shopping-filter-category'),
                    value: _category,
                    isExpanded: true,
                    items: [
                      const DropdownMenuItem<ClothingCategory?>(
                          value: null, child: Text('Tüm kategoriler')),
                      for (final c in ClothingCategory.values)
                        DropdownMenuItem<ClothingCategory?>(
                            value: c, child: Text(c.label)),
                    ],
                    onChanged: (value) => setState(() => _category = value),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: DropdownButton<ShoppingSort>(
                    key: const ValueKey('shopping-sort'),
                    value: _sort,
                    isExpanded: true,
                    items: [
                      for (final s in ShoppingSort.values)
                        DropdownMenuItem(value: s, child: Text(s.label)),
                    ],
                    onChanged: (value) =>
                        setState(() => _sort = value ?? ShoppingSort.smart),
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _activeTab() {
    final recs =
        _controller.sorted(_sort).where((r) => _matches(r.item)).toList();
    final summary = _controller.summary;
    return ListView(
      key: const ValueKey('shopping-active-list'),
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text(ShoppingBudgetService.plannedSentence(summary),
            key: const ValueKey('shopping-active-planned')),
        const SizedBox(height: AppSpacing.sm),
        if (recs.isEmpty)
          const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Text(
                'Aktif listende ürün yok. Stil Kutusu önerilerinden '
                'ekleyebilir ya da "Ürün ekle" ile kendin yazabilirsin.',
                key: ValueKey('shopping-active-empty'),
                textAlign: TextAlign.center),
          ),
        for (final r in recs) _tile(r.item, rec: r),
      ],
    );
  }

  Widget _statusTab(ShoppingStatus status, String empty) {
    final items = _controller.itemsWith(status).where(_matches).toList()
      ..sort((a, b) {
        final da = a.purchasedAt ?? a.updatedAt;
        final db = b.purchasedAt ?? b.updatedAt;
        final byDate = db.compareTo(da);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      });
    return ListView(
      key: ValueKey('shopping-${status.name}-list'),
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Text(empty, textAlign: TextAlign.center),
          ),
        for (final item in items) _tile(item),
      ],
    );
  }

  Widget _body() {
    switch (_controller.status) {
      case ShoppingLoadStatus.unavailable:
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Text('Alışveriş listesi için giriş yap veya demo modunu aç.',
                textAlign: TextAlign.center),
          ),
        );
      case ShoppingLoadStatus.error:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_controller.error ?? 'Liste yüklenemedi.',
                  key: const ValueKey('shopping-list-error')),
              const SizedBox(height: AppSpacing.sm),
              FilledButton(
                key: const ValueKey('shopping-list-retry'),
                onPressed: _controller.refresh,
                child: const Text('Tekrar dene'),
              ),
            ],
          ),
        );
      case ShoppingLoadStatus.loading:
        return const Center(
            child:
                CircularProgressIndicator(key: ValueKey('shopping-loading')));
      case ShoppingLoadStatus.ready:
        return Column(
          children: [
            _filters(),
            Expanded(
              child: TabBarView(
                children: [
                  _activeTab(),
                  _statusTab(
                      ShoppingStatus.purchased, 'Henüz satın alma kaydın yok.'),
                  _statusTab(ShoppingStatus.dropped, 'Vazgeçtiğin ürün yok.'),
                ],
              ),
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        initialIndex: widget.initialTab,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Alışveriş Listem'),
            bottom: const TabBar(
              isScrollable: true,
              tabs: [
                Tab(key: ValueKey('shopping-tab-active'), text: 'Aktif'),
                Tab(
                    key: ValueKey('shopping-tab-purchased'),
                    text: 'Satın alınanlar'),
                Tab(
                    key: ValueKey('shopping-tab-dropped'),
                    text: 'Vazgeçilenler'),
              ],
            ),
          ),
          floatingActionButton: _controller.status == ShoppingLoadStatus.ready
              ? FloatingActionButton.extended(
                  key: const ValueKey('shopping-add-manual'),
                  onPressed: _addManual,
                  icon: const Icon(Icons.add),
                  label: const Text('Ürün ekle'),
                )
              : null,
          body: SafeArea(child: _body()),
        ),
      );
}

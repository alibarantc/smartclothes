import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/data/retailer_catalog.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/models/shopping_search_query.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_actions.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_list_screen.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_preferences_screen.dart';
import 'package:smartclothes/features/shopping/presentation/widgets/shopping_widgets.dart';
import 'package:smartclothes/features/shopping/services/shopping_budget_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_link_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_priority_service.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';

/// Opens the budget dialog and saves the answer.
Future<void> editMonthlyBudget(
    BuildContext context, ShoppingController controller) async {
  final value = await showBudgetDialog(context,
      current: controller.monthBudget?.limitMinor);
  if (value == null || !context.mounted) return;
  await runShoppingAction(
    context,
    () => controller.setMonthlyBudget(value < 0 ? null : value),
    success: value < 0 ? 'Bu ayın bütçesi kaldırıldı.' : 'Bütçe kaydedildi.',
  );
}

/// "Alışveriş Asistanı": budget, the most useful needs, the list, favourite
/// stores, recent purchases and what to use before buying. Nothing has to be
/// set up first.
class ShoppingAssistantScreen extends StatefulWidget {
  const ShoppingAssistantScreen({
    super.key,
    this.controller,
    this.ownerId,
    this.linkService = const ShoppingLinkService(),
    this.images,
    this.wardrobeRepository,
  });

  final ShoppingController? controller;
  final String? ownerId;
  final ShoppingLinkService linkService;
  final WardrobeImageStore? images;
  final WardrobeRepository? wardrobeRepository;

  @override
  State<ShoppingAssistantScreen> createState() =>
      _ShoppingAssistantScreenState();
}

class _ShoppingAssistantScreenState extends State<ShoppingAssistantScreen> {
  late final ShoppingController _controller =
      widget.controller ?? ShoppingController.instance;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final auth = AuthService.instance;
      final owner = widget.ownerId ??
          (auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid);
      await _controller.initialize(owner);
      if (mounted && _controller.status == ShoppingLoadStatus.ready) {
        await _controller.loadPurchases().catchError((Object _) {});
      }
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    super.dispose();
  }

  void _openList([int tab = 0]) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ShoppingListScreen(
          controller: _controller,
          linkService: widget.linkService,
          images: widget.images,
          wardrobeRepository: widget.wardrobeRepository,
          initialTab: tab,
        ),
      ));

  void _openPreferences() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ShoppingPreferencesScreen(controller: _controller)));

  Widget _section(String title, Key key, List<Widget> children,
          {Widget? trailing}) =>
      Card(
        key: key,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title,
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  if (trailing != null) trailing,
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              ...children,
            ],
          ),
        ),
      );

  List<Widget> _content() {
    final summary = _controller.summary;
    final recs = _controller.sorted(ShoppingSort.smart);
    final active = _controller.activeItems;
    final favourites = [
      for (final id in _controller.preferences.preferredRetailerIds)
        if (retailersById[id] case final r? when r.isEnabled) r,
    ];
    final purchases = _controller.purchasesLoaded
        ? _controller.purchaseHistory.take(3).toList()
        : (_controller.itemsWith(ShoppingStatus.purchased)
              ..sort((a, b) => b.purchasedAt!.compareTo(a.purchasedAt!)))
            .take(3)
            .toList();
    final analysis = _controller.styleBox.ownerId == _controller.ownerId
        ? _controller.styleBox.result?.analysis
        : null;
    final similar = [
      for (final r in recs)
        if (r.similarOwned.isNotEmpty) r,
    ];
    return [
      BudgetSummaryCard(
        summary: summary,
        onEdit: () => editMonthlyBudget(context, _controller),
      ),
      _section(
        'Öncelikli ihtiyaçların',
        const ValueKey('shopping-top-needs'),
        [
          if (recs.isEmpty)
            const Text('Listende henüz ürün yok. Stil Kutusu önerilerinden '
                'birini listene ekleyebilirsin.'),
          for (final r in recs.take(3))
            ListTile(
              key: ValueKey('shopping-top-${r.item.id}'),
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text('${r.score}')),
              title: Text(r.item.name),
              subtitle: Text([
                ...r.reasons.take(2),
                if (r.lowConfidence) 'Değerlendirme için bilgi az.',
              ].join('\n')),
            ),
        ],
      ),
      _section(
        'Alışveriş listem',
        const ValueKey('shopping-list-summary'),
        [
          Text('${active.length} aktif ürün',
              key: const ValueKey('shopping-active-count')),
          Text(ShoppingBudgetService.plannedSentence(summary)),
        ],
        trailing: TextButton(
          key: const ValueKey('shopping-see-all'),
          onPressed: _openList,
          child: const Text('Tümünü Gör'),
        ),
      ),
      _section(
        'Favori mağazaların',
        const ValueKey('shopping-favourite-retailers'),
        [
          if (favourites.isEmpty)
            const Text('Henüz favori mağazan yok. "Alışveriş Tercihlerim" '
                'ekranından seçebilirsin.'),
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              for (final r in favourites)
                ActionChip(
                  key: ValueKey('shopping-shortcut-${r.id}'),
                  avatar: Icon(retailerIcon(r), size: 18),
                  label: Text(r.displayName),
                  onPressed: () => openRetailer(context,
                      retailer: r,
                      query: const ShoppingSearchQuery(''),
                      linkService: widget.linkService),
                ),
            ],
          ),
        ],
      ),
      _section(
        'Son satın alımlar',
        const ValueKey('shopping-recent-purchases'),
        [
          if (purchases.isEmpty) const Text('Henüz satın alma kaydın yok.'),
          for (final item in purchases)
            ListTile(
              key: ValueKey('shopping-recent-${item.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(item.name),
              subtitle: Text([
                item.actualPriceMinor == null
                    ? 'Satın alma fiyatı belirtilmedi'
                    : 'Satın alma fiyatı: '
                        '${money(item.actualPriceMinor!, item.currencyCode)}',
                formatDate(item.purchasedAt!),
                item.linkedClothingItemId != null
                    ? 'Gardırobunda'
                    : 'Henüz gardıroba eklenmedi',
              ].join(' · ')),
            ),
          if (purchases.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _openList(1),
                child: const Text('Tüm satın alımlar'),
              ),
            ),
        ],
      ),
      _section(
        'Satın almadan değerlendirebileceklerin',
        const ValueKey('shopping-use-first'),
        [
          for (final r in similar.take(3))
            Text('${r.item.name}: gardırobunda benzer bir parça var '
                '(${r.similarOwned.first.name}).'),
          for (final gap in (analysis?.laundryGaps ?? const []).take(2))
            Text('${gap.item.name} temizlenirse '
                '${gap.outfitsWhenClean} kombin daha açılır.'),
          for (final item in (analysis?.underusedItems ?? const []).take(2))
            Text('${item.name} bir süredir giyilmedi; yeniden '
                'değerlendirebilirsin.'),
          if (similar.isEmpty &&
              (analysis == null ||
                  (analysis.laundryGaps.isEmpty &&
                      analysis.underusedItems.isEmpty)))
            const Text('Şu an öne çıkan bir öneri yok.'),
        ],
      ),
    ];
  }

  Widget _body() {
    switch (_controller.status) {
      case ShoppingLoadStatus.unavailable:
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Text(
                'Alışveriş asistanı için giriş yap veya demo modunu '
                'aç.',
                key: ValueKey('shopping-unavailable'),
                textAlign: TextAlign.center),
          ),
        );
      case ShoppingLoadStatus.loading:
        return const Center(
            child: CircularProgressIndicator(
                key: ValueKey('shopping-assistant-loading')));
      case ShoppingLoadStatus.error:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_controller.error ?? 'Yüklenemedi.',
                  key: const ValueKey('shopping-assistant-error')),
              const SizedBox(height: AppSpacing.sm),
              FilledButton(
                key: const ValueKey('shopping-assistant-retry'),
                onPressed: _controller.refresh,
                child: const Text('Tekrar dene'),
              ),
            ],
          ),
        );
      case ShoppingLoadStatus.ready:
        return RefreshIndicator(
          onRefresh: _controller.refresh,
          child: ListView(
            key: const ValueKey('shopping-assistant'),
            padding: const EdgeInsets.all(AppSpacing.md),
            children: _content(),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Alışveriş Asistanı'),
          actions: [
            IconButton(
              key: const ValueKey('shopping-open-preferences'),
              tooltip: 'Alışveriş Tercihlerim',
              onPressed: _openPreferences,
              icon: const Icon(Icons.tune),
            ),
          ],
        ),
        body: SafeArea(child: _body()),
      );
}

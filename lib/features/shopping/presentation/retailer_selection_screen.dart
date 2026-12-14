import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/models/retailer.dart';
import 'package:smartclothes/features/shopping/models/shopping_search_query.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_actions.dart';
import 'package:smartclothes/features/shopping/presentation/widgets/shopping_widgets.dart';
import 'package:smartclothes/features/shopping/services/retailer_search_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_link_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_query_builder.dart';
import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';

/// "Mağazalarda Ara": an editable search text and the retailers that sell
/// this kind of garment. Opens the store only after the user confirms.
class RetailerSelectionScreen extends StatefulWidget {
  const RetailerSelectionScreen({
    super.key,
    required this.controller,
    this.templateId,
    this.itemId,
    this.linkService = const ShoppingLinkService(),
  }) : assert(templateId != null || itemId != null);

  final ShoppingController controller;

  /// A Stil Kutusu suggestion…
  final String? templateId;

  /// …or a list item (manual or from a suggestion).
  final String? itemId;
  final ShoppingLinkService linkService;

  @override
  State<RetailerSelectionScreen> createState() =>
      _RetailerSelectionScreenState();
}

class _RetailerSelectionScreenState extends State<RetailerSelectionScreen> {
  static const _builder = ShoppingQueryBuilder();
  static const _search = RetailerSearchService();
  late final TextEditingController _query;
  bool _savingFavourite = false;

  ShoppingController get _controller => widget.controller;

  String? get _templateId =>
      widget.templateId ??
      _controller.itemById(widget.itemId ?? '')?.templateId;

  @override
  void initState() {
    super.initState();
    _query = TextEditingController(text: _initialQuery().text);
    _controller.addListener(_changed);
  }

  ShoppingSearchQuery _initialQuery() {
    final prefs = _controller.preferences;
    final item = _controller.itemById(widget.itemId ?? widget.templateId ?? '');
    final template =
        _templateId == null ? null : clothingTemplatesById[_templateId!];
    if (template != null) {
      return _builder.forTemplate(template,
          preferences: prefs, brand: item?.preferredBrand);
    }
    if (item != null) {
      return _builder.forText(item.name,
          preferences: prefs,
          brand: item.preferredBrand,
          color: item.preferredColor);
    }
    return const ShoppingSearchQuery('');
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _query.dispose();
    super.dispose();
  }

  Future<void> _toggleFavourite(Retailer retailer) async {
    if (_savingFavourite) return;
    setState(() => _savingFavourite = true);
    final prefs = _controller.preferences;
    final ids = [...prefs.preferredRetailerIds];
    final added = !ids.remove(retailer.id);
    if (added) ids.add(retailer.id);
    await runShoppingAction(
      context,
      () => _controller
          .savePreferences(prefs.copyWith(preferredRetailerIds: ids)),
      success: added
          ? '${retailer.displayName} favori mağazalarına eklendi.'
          : '${retailer.displayName} favorilerden çıkarıldı.',
    );
    if (mounted) setState(() => _savingFavourite = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final template =
        _templateId == null ? null : clothingTemplatesById[_templateId!];
    final item = _controller.itemById(widget.itemId ?? widget.templateId ?? '');
    final category = template?.category ?? item?.category;
    final rec = template == null
        ? null
        : _controller.styleBox.result?.byTemplate(template.id);
    final retailers =
        _search.retailersFor(category, preferences: _controller.preferences);
    final summary = _controller.summary;
    final favourites = _controller.preferences.preferredRetailerIds;
    final queryText = ShoppingQueryBuilder.normalize(_query.text);
    return Scaffold(
      appBar: AppBar(title: const Text('Mağazalarda Ara')),
      body: SafeArea(
        child: ListView(
          key: const ValueKey('retailer-selection'),
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Text(template?.name ?? item?.name ?? '',
                style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Text([
              if (category != null) category.label,
              if ((template?.color ?? item?.preferredColor) != null)
                'Renk: ${template?.color ?? item?.preferredColor}',
            ].join(' · ')),
            if (rec != null && rec.potential.newOutfits > 0)
              Text('${rec.potential.newOutfits} yeni kombin potansiyeli',
                  key: const ValueKey('retailer-potential')),
            if (item?.targetPriceMinor != null)
              Text('Hedef fiyat: ${money(item!.targetPriceMinor!)}'),
            if (summary.remainingMinor != null)
              Text('Bu ay kalan bütçe: ${money(summary.remainingMinor!)}'),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const ValueKey('retailer-query'),
              controller: _query,
              maxLength: ShoppingSearchQuery.maxLength,
              decoration: const InputDecoration(
                labelText: 'Arama metni',
                helperText: 'Mağazaya gitmeden önce düzenleyebilirsin.',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Bağlantılar mağazaların kendi arama sayfalarını açar. '
              'SmartClothes ürün, fiyat veya stok bilgisi göstermez ve bu '
              'mağazaların iş ortağı değildir.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            if (retailers.isEmpty)
              const Text('Bu kategori için uygun mağaza bulunamadı.'),
            for (final retailer in retailers)
              Card(
                key: ValueKey('retailer-${retailer.id}'),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(retailerIcon(retailer)),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(retailer.displayName,
                                style: theme.textTheme.titleMedium),
                          ),
                          IconButton(
                            key: ValueKey('retailer-favourite-${retailer.id}'),
                            tooltip: favourites.contains(retailer.id)
                                ? 'Favorilerden çıkar'
                                : 'Favori mağaza yap',
                            onPressed: _savingFavourite
                                ? null
                                : () => _toggleFavourite(retailer),
                            icon: Icon(favourites.contains(retailer.id)
                                ? Icons.star
                                : Icons.star_border),
                          ),
                        ],
                      ),
                      Text(
                        retailer.supportsSearch
                            ? 'Mağaza içi arama · Filtre desteklenmiyor'
                            : 'Yalnızca ana sayfa (arama bağlantısı '
                                'doğrulanamadı)',
                        style: theme.textTheme.bodySmall,
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonalIcon(
                          key: ValueKey('retailer-open-${retailer.id}'),
                          onPressed:
                              queryText.isEmpty && retailer.supportsSearch
                                  ? null
                                  : () => openRetailer(
                                        context,
                                        retailer: retailer,
                                        query: ShoppingSearchQuery(queryText),
                                        linkService: widget.linkService,
                                      ),
                          icon: const Icon(Icons.open_in_new),
                          label: Text(retailer.supportsSearch
                              ? 'Mağazada Ara'
                              : 'Mağazayı Aç'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

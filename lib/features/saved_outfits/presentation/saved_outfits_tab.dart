import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/presentation/create_outfit_screen.dart';
import 'package:smartclothes/features/saved_outfits/presentation/saved_outfit_detail_screen.dart';
import 'package:smartclothes/features/saved_outfits/presentation/wear_saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/presentation/widgets/outfit_widgets.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_confirm_sheet.dart';

enum SavedOutfitSort {
  newest('En yeni'),
  oldest('En eski'),
  name('İsme göre');

  const SavedOutfitSort(this.label);

  final String label;
}

/// "Kaydedilenler" and "Favoriler" tabs. Both filter the controller's
/// in-memory list, so switching tabs never reads Firestore again.
class SavedOutfitsTab extends StatefulWidget {
  const SavedOutfitsTab({
    super.key,
    required this.controller,
    this.favoritesOnly = false,
    this.images,
    this.wearHistoryController,
  });

  final SavedOutfitsController controller;
  final bool favoritesOnly;
  final WardrobeImageStore? images;

  /// Defaults to [WearHistoryController.instance].
  final WearHistoryController? wearHistoryController;

  @override
  State<SavedOutfitsTab> createState() => _SavedOutfitsTabState();
}

class _SavedOutfitsTabState extends State<SavedOutfitsTab>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  SavedOutfitSort _sort = SavedOutfitSort.newest;
  late final WearHistoryController _wear =
      widget.wearHistoryController ?? WearHistoryController.instance;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    _wear.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant SavedOutfitsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    _wear.removeListener(_onChanged);
    _search.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  List<SavedOutfit> _visible() {
    final query = _query.trim().toLowerCase();
    final source = widget.favoritesOnly
        ? widget.controller.favorites
        : widget.controller.outfits;
    final list = source.where((outfit) {
      if (query.isEmpty) return true;
      if (outfit.name.toLowerCase().contains(query)) return true;
      if (outfit.notes?.toLowerCase().contains(query) ?? false) return true;
      final wardrobe = widget.controller.wardrobeById;
      return outfit.clothingItemIds.any(
          (id) => wardrobe?[id]?.name.toLowerCase().contains(query) ?? false);
    }).toList();
    switch (_sort) {
      case SavedOutfitSort.newest:
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case SavedOutfitSort.oldest:
        list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      case SavedOutfitSort.name:
        list.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return list;
  }

  Future<void> _create() async {
    await Navigator.of(context).push<SavedOutfit>(MaterialPageRoute(
      builder: (_) => CreateOutfitScreen(
        controller: widget.controller,
        images: widget.images,
      ),
    ));
  }

  void _open(SavedOutfit outfit) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SavedOutfitDetailScreen(
        controller: widget.controller,
        outfitId: outfit.id,
        images: widget.images,
      ),
    ));
  }

  Future<void> _toggleFavorite(SavedOutfit outfit) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.controller.setFavorite(outfit, !outfit.isFavorite);
    } catch (error) {
      messenger.showSnackBar(
          SnackBar(content: Text(savedOutfitErrorMessage(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final controller = widget.controller;
    final prefix = widget.favoritesOnly ? 'favorites' : 'saved';

    switch (controller.status) {
      case SavedOutfitsStatus.unavailable:
        return ListView(
          children: const [
            _Message(
              icon: Icons.lock_outline,
              title: 'Kombin kaydetmek için giriş yap',
              body: 'Kayıtlı kombinler giriş yaptığında veya demo modunda '
                  'kullanılabilir.',
            ),
          ],
        );
      case SavedOutfitsStatus.loading:
        if (controller.outfits.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
      case SavedOutfitsStatus.error:
        return ListView(children: [
          _Message(
            key: ValueKey('$prefix-error'),
            icon: Icons.cloud_off_outlined,
            title: controller.error ?? 'Kayıtlı kombinler yüklenemedi.',
            body: 'Bağlantını kontrol edip tekrar dene.',
            action: OutlinedButton.icon(
              key: ValueKey('$prefix-retry'),
              onPressed: controller.refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Tekrar dene'),
            ),
          ),
        ]);
      case SavedOutfitsStatus.ready:
        break;
    }

    final all =
        widget.favoritesOnly ? controller.favorites : controller.outfits;
    final visible = _visible();

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView(
        key: ValueKey('$prefix-list'),
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          if (!widget.favoritesOnly)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                key: const ValueKey('create-outfit-button'),
                onPressed: _create,
                icon: const Icon(Icons.add),
                label: const Text('Kendi kombinini oluştur'),
              ),
            ),
          if (all.isEmpty)
            _Message(
              key: ValueKey('$prefix-empty'),
              icon: widget.favoritesOnly
                  ? Icons.favorite_border
                  : Icons.bookmark_border,
              title: widget.favoritesOnly
                  ? 'Henüz favori kombinin yok'
                  : 'Henüz kayıtlı kombinin yok',
              body: widget.favoritesOnly
                  ? 'Beğendiğin kombinlerdeki kalp simgesine dokunarak '
                      'burada toplayabilirsin.'
                  : 'Önerilerdeki yer imi simgesiyle kombin kaydedebilir veya '
                      'kendi kombinini oluşturabilirsin.',
            )
          else ...[
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: ValueKey('$prefix-search'),
              controller: _search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Kombin veya parça ara',
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${visible.length} kombin',
                    key: ValueKey('$prefix-count'),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                DropdownButton<SavedOutfitSort>(
                  key: ValueKey('$prefix-sort'),
                  value: _sort,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final sort in SavedOutfitSort.values)
                      DropdownMenuItem(value: sort, child: Text(sort.label)),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _sort = value);
                  },
                ),
              ],
            ),
            if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Text('Aramana uygun kombin bulunamadı.',
                    textAlign: TextAlign.center),
              ),
            for (final outfit in visible)
              SavedOutfitCard(
                key: ValueKey('$prefix-card-${outfit.id}'),
                controller: controller,
                outfit: outfit,
                images: widget.images,
                onTap: () => _open(outfit),
                onToggleFavorite: () => _toggleFavorite(outfit),
                wornToday: wornToday(_wear, outfit),
                onWear: () => wearSavedOutfit(
                  context,
                  saved: controller,
                  outfit: outfit,
                  images: widget.images,
                  wear: _wear,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// List card: collage, name, favourite, date and availability.
class SavedOutfitCard extends StatelessWidget {
  const SavedOutfitCard({
    super.key,
    required this.controller,
    required this.outfit,
    required this.onTap,
    this.onToggleFavorite,
    this.images,
    this.compact = false,
    this.onWear,
    this.wornToday = false,
  });

  final SavedOutfitsController controller;
  final SavedOutfit outfit;
  final VoidCallback onTap;
  final VoidCallback? onToggleFavorite;

  /// "Bugün Giydim"; hidden when `null`.
  final VoidCallback? onWear;
  final bool wornToday;
  final WardrobeImageStore? images;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final wardrobe = controller.wardrobeById;
    final report = controller.availabilityOf(outfit);
    final busy = controller.isFavoriteBusy(outfit.id);
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              OutfitCollage(
                items: [
                  for (final id in outfit.clothingItemIds) wardrobe?[id],
                ],
                images: images,
                size: compact ? 52 : 64,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      outfit.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${outfit.clothingItemIds.length} parça · '
                      '${formatSavedDate(outfit.createdAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    AvailabilityBadge(status: report.status),
                  ],
                ),
              ),
              if (onWear != null)
                WearTodayButton(
                  key: ValueKey('wear-saved-${outfit.id}'),
                  compact: true,
                  worn: wornToday,
                  onPressed: canStartWear(report.status) ? onWear : null,
                ),
              if (onToggleFavorite != null)
                IconButton(
                  key: ValueKey('saved-favorite-${outfit.id}'),
                  tooltip: outfit.isFavorite
                      ? 'Favorilerden çıkar'
                      : 'Favorilere ekle',
                  onPressed: busy ? null : onToggleFavorite,
                  icon: Icon(
                    outfit.isFavorite ? Icons.favorite : Icons.favorite_border,
                    color: outfit.isFavorite ? colors.error : null,
                  ),
                )
              else if (outfit.isFavorite)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Icon(Icons.favorite, color: colors.error, size: 20),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: theme.colorScheme.primary),
          const SizedBox(height: AppSpacing.md),
          Text(title,
              textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          Text(body, textAlign: TextAlign.center),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.md),
            action!,
          ],
        ],
      ),
    );
  }
}

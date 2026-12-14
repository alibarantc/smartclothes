import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_assistant_screen.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_list_screen.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_preferences_screen.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/models/style_box_recommendation.dart';
import 'package:smartclothes/features/style_box/models/wardrobe_analysis.dart';
import 'package:smartclothes/features/style_box/models/wardrobe_gap.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_actions.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_detail_screen.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_wishlist_screen.dart';
import 'package:smartclothes/features/style_box/presentation/widgets/style_box_widgets.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';

enum StyleBoxSort { score, potential, category }

extension StyleBoxSortLabel on StyleBoxSort {
  String get label => switch (this) {
        StyleBoxSort.score => 'Öneri puanı',
        StyleBoxSort.potential => 'Yeni kombin potansiyeli',
        StyleBoxSort.category => 'Kategori',
      };
}

/// Stil Kutusu: wardrobe summary, personal suggestions, "use what you have"
/// and the wishlist.
class StyleBoxScreen extends StatefulWidget {
  const StyleBoxScreen({
    super.key,
    this.controller,
    this.ownerId,
    this.images,
    this.wardrobeRepository,
    this.onAddClothes,
    this.shoppingController,
  });

  /// Defaults to [ShoppingController.instance].
  final ShoppingController? shoppingController;

  final StyleBoxController? controller;
  final String? ownerId;
  final WardrobeImageStore? images;
  final WardrobeRepository? wardrobeRepository;

  /// Opens the wardrobe (empty-wardrobe call to action).
  final VoidCallback? onAddClothes;

  @override
  State<StyleBoxScreen> createState() => _StyleBoxScreenState();
}

class _StyleBoxScreenState extends State<StyleBoxScreen> {
  late final StyleBoxController _controller =
      widget.controller ?? StyleBoxController.instance;
  late final WardrobeImageStore? _images = widget.images ?? currentImageStore();
  ShoppingController get _shopping =>
      widget.shoppingController ?? ShoppingController.instance;
  final TextEditingController _search = TextEditingController();
  ClothingCategory? _filter;
  StyleBoxSort _sort = StyleBoxSort.score;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    _search.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = AuthService.instance;
      final owner = widget.ownerId ??
          (auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid);
      if (_controller.ownerId == owner &&
          _controller.status == StyleBoxStatus.ready) {
        // Profile or other inputs may have changed since the last visit.
        _controller.refresh();
      } else {
        _controller.initialize(owner);
      }
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _search.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _open(String templateId) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StyleBoxDetailScreen(
            controller: _controller,
            templateId: templateId,
            images: _images,
            wardrobeRepository: widget.wardrobeRepository,
            shoppingController: widget.shoppingController,
          ),
        ),
      );

  /// Alışveriş Asistanı, list, budget and preferences.
  Future<void> _openShopping(String target) async {
    final shopping = _shopping;
    final owner = _controller.ownerId;
    if (target == 'assistant') {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ShoppingAssistantScreen(
          controller: shopping,
          ownerId: owner,
          images: _images,
          wardrobeRepository: widget.wardrobeRepository,
        ),
      ));
      return;
    }
    await shopping.initialize(owner);
    if (!mounted) return;
    switch (target) {
      case 'list':
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ShoppingListScreen(
            controller: shopping,
            images: _images,
            wardrobeRepository: widget.wardrobeRepository,
          ),
        ));
      case 'budget':
        if (shopping.status != ShoppingLoadStatus.ready) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Bütçe şu an açılamıyor. Tekrar dene.')));
          return;
        }
        await editMonthlyBudget(context, shopping);
      case 'preferences':
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ShoppingPreferencesScreen(controller: shopping),
        ));
    }
  }

  void _openWishlist() => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StyleBoxWishlistScreen(
            controller: _controller,
            images: _images,
            wardrobeRepository: widget.wardrobeRepository,
          ),
        ),
      );

  List<StyleBoxRecommendation> _visible(
      List<StyleBoxRecommendation> ranked, List<StyleBoxRecommendation> top) {
    final query = normalizeTurkish(_search.text);
    final filtered = _filter == null && query.isEmpty
        ? [...top]
        : ranked
            .where((r) => _filter == null || r.template.category == _filter)
            .where((r) =>
                query.isEmpty ||
                normalizeTurkish(r.template.name).contains(query) ||
                normalizeTurkish(r.template.color).contains(query))
            .take(10)
            .toList();
    switch (_sort) {
      case StyleBoxSort.score:
        break;
      case StyleBoxSort.potential:
        filtered.sort((a, b) {
          int value(StyleBoxRecommendation r) =>
              r.potential.newOutfits + r.potential.completableOutfits;
          final byValue = value(b).compareTo(value(a));
          return byValue != 0
              ? byValue
              : a.template.id.compareTo(b.template.id);
        });
      case StyleBoxSort.category:
        filtered.sort((a, b) {
          final byCategory =
              a.template.category.index.compareTo(b.template.category.index);
          return byCategory != 0 ? byCategory : b.score.compareTo(a.score);
        });
    }
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Stil Kutusu'),
        actions: [
          IconButton(
            key: const ValueKey('style-box-open-wishlist'),
            tooltip: 'İstek listem',
            onPressed: _openWishlist,
            icon: Badge(
              isLabelVisible: _controller.wishlist.isNotEmpty,
              label: Text('${_controller.wishlist.length}'),
              child: const Icon(Icons.bookmarks_outlined),
            ),
          ),
          PopupMenuButton<String>(
            key: const ValueKey('style-box-shopping-menu'),
            tooltip: 'Alışveriş',
            icon: const Icon(Icons.shopping_bag_outlined),
            onSelected: _openShopping,
            itemBuilder: (_) => const [
              PopupMenuItem(
                  key: ValueKey('style-box-shop-assistant'),
                  value: 'assistant',
                  child: Text('Alışveriş Asistanı')),
              PopupMenuItem(
                  key: ValueKey('style-box-shop-list'),
                  value: 'list',
                  child: Text('Alışveriş Listem')),
              PopupMenuItem(
                  key: ValueKey('style-box-shop-budget'),
                  value: 'budget',
                  child: Text('Bütçem')),
              PopupMenuItem(
                  key: ValueKey('style-box-shop-preferences'),
                  value: 'preferences',
                  child: Text('Alışveriş Tercihlerim')),
            ],
          ),
          IconButton(
            key: const ValueKey('style-box-refresh'),
            tooltip: 'Yenile',
            onPressed: _controller.refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(child: _body()),
    );
  }

  Widget _message({
    required Key key,
    required IconData icon,
    required String title,
    required String text,
    Widget? action,
  }) =>
      Center(
        key: key,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 56, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: AppSpacing.sm),
              Text(title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Text(text, textAlign: TextAlign.center),
              if (action != null) ...[
                const SizedBox(height: AppSpacing.md),
                action,
              ],
            ],
          ),
        ),
      );

  Widget _body() {
    final status = _controller.status;
    final result = _controller.result;
    if (status == StyleBoxStatus.unavailable) {
      return _message(
        key: const ValueKey('style-box-unavailable'),
        icon: Icons.lock_outline,
        title: 'Stil Kutusu kullanılamıyor',
        text: 'Kişisel öneriler için giriş yap veya demo modunu aç.',
      );
    }
    if (status == StyleBoxStatus.error && result == null) {
      return _message(
        key: const ValueKey('style-box-error'),
        icon: Icons.cloud_off_outlined,
        title: _controller.error ?? 'Stil Kutusu yüklenemedi.',
        text: 'Bağlantını kontrol edip tekrar dene.',
        action: FilledButton.icon(
          key: const ValueKey('style-box-retry'),
          onPressed: _controller.refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Tekrar dene'),
        ),
      );
    }
    if (result == null) {
      return const Center(
        key: ValueKey('style-box-loading'),
        child: CircularProgressIndicator(),
      );
    }
    final analysis = result.analysis;
    if (analysis.isEmpty) {
      return _message(
        key: const ValueKey('style-box-empty-wardrobe'),
        icon: Icons.checkroom_outlined,
        title: 'Önce dolabını tanıyalım',
        text: 'Kişiselleştirilmiş analiz için dolabında kıyafet olması '
            'gerekiyor. Birkaç üst, alt ve ayakkabı ekledikçe Stil Kutusu '
            'eksik parçaları ve kombin potansiyelini gösterebilir.',
        action: widget.onAddClothes == null
            ? null
            : FilledButton.icon(
                key: const ValueKey('style-box-add-clothes'),
                onPressed: widget.onAddClothes,
                icon: const Icon(Icons.add),
                label: const Text('Kıyafet ekle'),
              ),
      );
    }
    final visible = _visible(result.ranked, result.top);
    return RefreshIndicator(
      onRefresh: _controller.refresh,
      child: ListView(
        key: const ValueKey('style-box-list'),
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          if (_controller.isComputing) const LinearProgressIndicator(),
          _summary(analysis),
          if (analysis.allDirty)
            Card(
              key: const ValueKey('style-box-all-dirty'),
              color: Theme.of(context).colorScheme.tertiaryContainer,
              child: const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: Text(
                  'Tüm kıyafetlerin şu anda kirli. Yeni parça düşünmeden '
                  'önce çamaşırları yıkamak bugünkü kombin seçeneklerini '
                  'geri getirir. Aşağıdaki öneriler uzun vadeli dolap '
                  'ihtiyaçlarına göre hazırlandı.',
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          Text('Sana özel öneriler',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          _filters(),
          const SizedBox(height: AppSpacing.sm),
          if (visible.isEmpty)
            Card(
              key: const ValueKey('style-box-no-gaps'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  _filter == null && _search.text.isEmpty
                      ? 'Gardırobun mevcut ihtiyaçlarını iyi karşılıyor.'
                      : 'Bu filtreye uygun öneri yok.',
                ),
              ),
            )
          else
            for (final recommendation in visible)
              StyleBoxRecommendationCard(
                recommendation: recommendation,
                wishlisted:
                    _controller.isWishlisted(recommendation.template.id),
                onToggleWishlist: () => runStyleBoxAction(
                  context,
                  () => _controller.toggleWishlist(recommendation.template.id),
                ),
                onOpen: () => _open(recommendation.template.id),
              ),
          _useWhatYouHave(analysis, result.ranked),
          _wishlistPreview(),
          _hiddenSection(),
          _settings(),
        ],
      ),
    );
  }

  Widget _summary(WardrobeAnalysis analysis) {
    final theme = Theme.of(context);
    final important = analysis.gaps
        .where((gap) => gap.severity != GapSeverity.minor)
        .take(3)
        .toList();
    return Card(
      key: const ValueKey('style-box-summary'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Gardırop özeti', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '${analysis.totalItems} kıyafet · '
              '${analysis.baseOutfits} olası temel kombin',
              key: const ValueKey('style-box-summary-counts'),
              style: theme.textTheme.bodyLarge,
            ),
            Text(
              'Şu an temiz parçalarla ${analysis.baseOutfitsToday} kombin '
              '(üst + alt + ayakkabı veya elbise + ayakkabı).',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final category in ClothingCategory.values)
                  if ((analysis.categoryCounts[category] ?? 0) > 0)
                    Chip(
                      avatar: Icon(categoryIcon(category), size: 16),
                      label: Text(
                          '${category.label}: ${analysis.categoryCounts[category]}'),
                      visualDensity: VisualDensity.compact,
                    ),
              ],
            ),
            if (important.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text('Önemli eksikler', style: theme.textTheme.titleSmall),
              for (final gap in important)
                ListTile(
                  key: ValueKey('style-box-gap-${gap.id}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(gap.severity == GapSeverity.critical
                      ? Icons.error_outline
                      : Icons.info_outline),
                  title: Text(gap.title),
                  subtitle: Text(gap.evidence),
                ),
            ],
            if (analysis.dataLevel == WardrobeDataLevel.limited)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'Dolabında az parça olduğu için temel eksiklere öncelik '
                  'verildi; öneriler daha fazla kıyafet ekledikçe netleşir.',
                  key: const ValueKey('style-box-limited'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _filters() {
    final filters = <(String, ClothingCategory?)>[
      ('Tümü', null),
      ('Üst giyim', ClothingCategory.tops),
      ('Alt giyim', ClothingCategory.bottoms),
      ('Ayakkabı', ClothingCategory.shoes),
      ('Dış giyim', ClothingCategory.outerwear),
      ('Elbise', ClothingCategory.dresses),
      ('Aksesuar', ClothingCategory.accessories),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (label, category) in filters)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: ChoiceChip(
                    key:
                        ValueKey('style-box-filter-${category?.name ?? 'all'}'),
                    label: Text(label),
                    selected: _filter == category,
                    onSelected: (_) => setState(() => _filter = category),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('style-box-search'),
                controller: _search,
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Öneri ara',
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 170),
              child: DropdownButton<StyleBoxSort>(
                key: const ValueKey('style-box-sort'),
                isExpanded: true,
                value: _sort,
                items: [
                  for (final sort in StyleBoxSort.values)
                    DropdownMenuItem(
                      value: sort,
                      child: Text(sort.label, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) =>
                    setState(() => _sort = value ?? StyleBoxSort.score),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _useWhatYouHave(
      WardrobeAnalysis analysis, List<StyleBoxRecommendation> ranked) {
    final theme = Theme.of(context);
    final alternatives =
        ranked.where((r) => r.similar.isNotEmpty).take(3).toList();
    if (analysis.laundryGaps.isEmpty &&
        analysis.underusedItems.isEmpty &&
        alternatives.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Card(
        key: const ValueKey('style-box-use-what-you-have'),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Gardırobunu daha iyi kullan',
                  style: theme.textTheme.titleMedium),
              for (final gap in analysis.laundryGaps.take(3))
                ListTile(
                  key: ValueKey('style-box-laundry-${gap.item.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading:
                      GarmentPhoto(item: gap.item, images: _images, size: 40),
                  title: Text(gap.message),
                ),
              for (final item in analysis.underusedItems.take(3))
                ListTile(
                  key: ValueKey('style-box-underused-${item.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: GarmentPhoto(item: item, images: _images, size: 40),
                  title: Text(item.name),
                  subtitle: const Text(
                      'Uzun süredir giymedin; temiz ve kombinlere uygun.'),
                ),
              for (final r in alternatives)
                ListTile(
                  key: ValueKey('style-box-alternative-${r.template.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: GarmentPhoto(
                      item: r.similar.first.item, images: _images, size: 40),
                  title: Text(
                      '${r.template.name} yerine ${r.similar.first.item.name}'),
                  subtitle: const Text(
                      'Satın almadan önce dolabındaki benzer parçayı dene.'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wishlistPreview() {
    final theme = Theme.of(context);
    final wishlist = _controller.wishlist;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Card(
        key: const ValueKey('style-box-wishlist-preview'),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('İstek listem',
                        style: theme.textTheme.titleMedium),
                  ),
                  TextButton(
                    key: const ValueKey('style-box-wishlist-all'),
                    onPressed: _openWishlist,
                    child: const Text('Tümünü Gör'),
                  ),
                ],
              ),
              if (wishlist.isEmpty)
                Text('Kaydettiğin öneriler burada görünür.',
                    style: theme.textTheme.bodySmall)
              else
                for (final template in wishlist.take(3))
                  ListTile(
                    key: ValueKey('style-box-wishlist-item-${template.id}'),
                    contentPadding: EdgeInsets.zero,
                    leading: TemplateTile(template: template, size: 40),
                    title: Text(template.name),
                    onTap: () => _open(template.id),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hiddenSection() {
    final hidden = _controller.hiddenTemplates;
    if (hidden.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      key: const ValueKey('style-box-hidden'),
      tilePadding: EdgeInsets.zero,
      title: Text('Gizlenen öneriler (${hidden.length})'),
      children: [
        for (final template in hidden)
          ListTile(
            key: ValueKey('style-box-hidden-${template.id}'),
            leading: TemplateTile(template: template, size: 36),
            title: Text(template.name),
            trailing: TextButton(
              key: ValueKey('style-box-restore-${template.id}'),
              onPressed: () => runStyleBoxAction(
                context,
                () => _controller.restore(template.id),
                success: 'Öneri geri getirildi.',
              ),
              child: const Text('Geri getir'),
            ),
          ),
      ],
    );
  }

  Widget _settings() => SwitchListTile(
        key: const ValueKey('style-box-include-dresses'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Elbise ve etek önerilerini göster'),
        subtitle: const Text(
            'Dolabında elbise veya etek varsa bunlar zaten önerilir.'),
        value: _controller.includeDressesAndSkirts,
        onChanged: (value) => _controller.setIncludeDressesAndSkirts(value),
      );
}

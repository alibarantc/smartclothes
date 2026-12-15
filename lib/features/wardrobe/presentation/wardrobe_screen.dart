import 'package:flutter/material.dart';
import 'package:smartclothes/features/wardrobe/widgets/laundry_status_badge.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/core/widgets/state_views.dart';
import 'package:smartclothes/features/notifications/controllers/notification_controller.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';

/// Asks the wardrobe to show one laundry state (e.g. from a notification).
/// A new [serial] applies it again.
class LaundryFilterRequest {
  const LaundryFilterRequest({required this.serial, required this.status});

  final int serial;
  final LaundryStatus status;
}

/// The user's wardrobe: view, filter, search, edit and delete owned garments.
class WardrobeScreen extends StatefulWidget {
  const WardrobeScreen({
    super.key,
    this.ownerId,
    this.repository,
    this.images,
    this.pickPhoto,
    this.laundryFilterRequest,
  });

  final LaundryFilterRequest? laundryFilterRequest;

  /// Optional injected dependencies make UI tests independent of Firebase.
  final String? ownerId;
  final WardrobeRepository? repository;
  final WardrobeImageStore? images;
  final Future<PickedWardrobePhoto?> Function()? pickPhoto;

  @override
  State<WardrobeScreen> createState() => _WardrobeScreenState();
}

class _WardrobeScreenState extends State<WardrobeScreen> {
  List<ClothingItem> _items = [];
  String? _ownerId;
  WardrobeRepository? _repository;
  WardrobeImageStore? _images;
  ClothingCategory? _selectedCategory;
  LaundryStatus? _laundryFilter;
  bool _onlyFavorites = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _search = '';

  @override
  void initState() {
    super.initState();
    WearHistoryController.instance.addGarmentListener(_onGarmentsChanged);
    _applyFilterRequest();
    _reload();
  }

  void _applyFilterRequest() {
    final request = widget.laundryFilterRequest;
    if (request == null) return;
    // Show exactly that laundry state: other filters are cleared.
    _laundryFilter = request.status;
    _selectedCategory = null;
    _onlyFavorites = false;
  }

  @override
  void dispose() {
    WearHistoryController.instance.removeGarmentListener(_onGarmentsChanged);
    super.dispose();
  }

  /// A wear (or its undo) changed laundry state / counters elsewhere.
  void _onGarmentsChanged(List<ClothingItem> changed) {
    if (!mounted) return;
    final byId = {for (final item in changed) item.id: item};
    setState(() {
      _items = [for (final item in _items) byId[item.id] ?? item];
    });
  }

  @override
  void didUpdateWidget(covariant WardrobeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ownerId != widget.ownerId ||
        oldWidget.repository != widget.repository ||
        oldWidget.images != widget.images) {
      _reload();
    }
    if (widget.laundryFilterRequest?.serial !=
        oldWidget.laundryFilterRequest?.serial) {
      setState(_applyFilterRequest);
    }
  }

  /// Bumped by every reload; an older read that finishes later (for example
  /// the previous account's, after an account switch) is discarded before it
  /// touches shared controllers or the list on screen.
  int _reloadGeneration = 0;

  bool _isCurrentReload(int generation) =>
      mounted && generation == _reloadGeneration;

  Future<void> _reload() async {
    final generation = ++_reloadGeneration;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final auth = AuthService.instance;
      final owner = widget.ownerId ??
          (auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid);
      final repo = widget.repository ??
          (owner == null
              ? null
              : WardrobeRepositoryFactory.forCurrentSession());
      final images = widget.images ??
          (owner == null
              ? null
              : WardrobeImageStoreFactory.forCurrentSession());
      final garments = repo == null || owner == null
          ? <ClothingItem>[]
          : await repo.listItems(owner);
      if (!_isCurrentReload(generation)) return;
      // Keeps wear checks and usage statistics in step with edits made
      // here (no extra read).
      if (owner != null && widget.repository == null) {
        WearHistoryController.instance.updateWardrobe(
            owner, garments.where((item) => item.ownerId == owner).toList());
      }
      // Laundry reminders depend on dirty garments (debounced, only when on).
      NotificationController.instance.dataChanged();
      setState(() {
        _ownerId = owner;
        _repository = repo;
        _images = images;
        _items = garments;
        _loading = false;
      });
    } catch (_) {
      if (!_isCurrentReload(generation)) return;
      setState(() {
        _loading = false;
        _error = 'Dolabın yüklenemedi. Tekrar dene.';
      });
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openEditor([ClothingItem? item]) async {
    final repo = _repository;
    final images = _images;
    final owner = _ownerId;
    if (repo == null || images == null || owner == null || _busy) return;
    // A success snackbar from the previous save otherwise covers the editor's
    // fixed bottom action when the user opens another item immediately.
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ClothingItemEditorScreen(
          ownerId: owner,
          repository: repo,
          images: images,
          existing: item,
          pickPhoto: widget.pickPhoto,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _reload();
      _message(
          item == null ? 'Kıyafet dolabına eklendi.' : 'Kıyafet güncellendi.');
    }
  }

  Future<void> _deleteItem(ClothingItem item) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Kıyafet silinsin mi?'),
        content: Text('${item.name} dolabından kaldırılacak.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final repo = _repository;
    final images = _images;
    if (repo == null || images == null) return;
    setState(() => _busy = true);
    try {
      await repo.deleteItem(item.ownerId, item.id);
      var photoCleanupFailed = false;
      if (item.photoPath != null) {
        try {
          await images.delete(ownerId: item.ownerId, itemId: item.id);
        } catch (_) {
          photoCleanupFailed = true;
        }
      }
      await _reload();
      _message(photoCleanupFailed
          ? 'Kıyafet silindi; fotoğraf temizlenemedi.'
          : 'Kıyafet silindi.');
    } catch (_) {
      _message('Kıyafet silinemedi. Tekrar dene.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleFavorite(ClothingItem item) async {
    if (_busy || _repository == null) return;
    setState(() => _busy = true);
    try {
      await _repository!.saveItem(item.copyWith(
        isFavorite: !item.isFavorite,
        updatedAt: DateTime.now().toUtc(),
      ));
      await _reload();
    } catch (_) {
      _message('Favori değişikliği kaydedilemedi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleLaundryStatus(ClothingItem item) async {
    if (_busy || _repository == null) return;
    setState(() => _busy = true);
    try {
      final next = item.laundryStatus == LaundryStatus.clean
          ? LaundryStatus.dirty
          : LaundryStatus.clean;
      await _repository!.saveItem(item.copyWith(
        laundryStatus: next,
        updatedAt: DateTime.now().toUtc(),
      ));
      await _reload();
    } catch (_) {
      _message('Çamaşır durumu kaydedilemedi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<ClothingItem> get _filtered {
    final query = _search.trim().toLowerCase();
    return _items.where((item) {
      if (_selectedCategory != null && item.category != _selectedCategory) {
        return false;
      }
      if (_onlyFavorites && !item.isFavorite) return false;
      if (_laundryFilter != null && item.laundryStatus != _laundryFilter) {
        return false;
      }
      return query.isEmpty ||
          item.name.toLowerCase().contains(query) ||
          item.color.toLowerCase().contains(query) ||
          (item.brand?.toLowerCase().contains(query) ?? false);
    }).toList();
  }

  Widget _emptyState() {
    final canAdd = _repository != null && _ownerId != null;
    return SmartEmptyState(
      icon: Icons.checkroom_rounded,
      title: 'Dolabın henüz boş',
      message: canAdd
          ? 'İlk kıyafetini ekleyerek dijital gardırobunu oluşturmaya başla.'
          : 'Dolabını kullanmak için giriş yap veya demo modunu aç.',
      actionLabel: canAdd ? 'İlk Kıyafetini Ekle' : null,
      onAction: canAdd && !_busy ? () => _openEditor() : null,
    );
  }

  Widget _filterChips() {
    final cleanCount = _items
        .where((item) => item.laundryStatus == LaundryStatus.clean)
        .length;
    final dirtyCount = _items.length - cleanCount;
    Widget gap() => const SizedBox(width: AppSpacing.sm);
    return SizedBox(
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        children: [
          FilterChip(
            label: const Text('Favoriler'),
            avatar: _onlyFavorites
                ? null
                : const Icon(Icons.favorite_border_rounded, size: 18),
            selected: _onlyFavorites,
            onSelected: (value) => setState(() => _onlyFavorites = value),
          ),
          gap(),
          ChoiceChip(
            key: const ValueKey('laundry-filter-clean'),
            label: const Text('Temiz'),
            tooltip: '$cleanCount temiz parça',
            selected: _laundryFilter == LaundryStatus.clean,
            onSelected: (value) => setState(() {
              _laundryFilter = value ? LaundryStatus.clean : null;
            }),
          ),
          gap(),
          ChoiceChip(
            key: const ValueKey('laundry-filter-dirty'),
            label: const Text('Kirli'),
            avatar: _laundryFilter == LaundryStatus.dirty
                ? null
                : const Icon(Icons.local_laundry_service_outlined, size: 18),
            tooltip: '$dirtyCount kirli parça',
            selected: _laundryFilter == LaundryStatus.dirty,
            onSelected: (value) => setState(() {
              _laundryFilter = value ? LaundryStatus.dirty : null;
            }),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(
                horizontal: AppSpacing.sm, vertical: AppSpacing.md),
            child: VerticalDivider(width: 1),
          ),
          ChoiceChip(
            label: const Text('Tümü'),
            selected: _selectedCategory == null,
            onSelected: (_) => setState(() => _selectedCategory = null),
          ),
          for (final category in ClothingCategory.values) ...[
            gap(),
            ChoiceChip(
              label: Text(category.label),
              selected: _selectedCategory == category,
              onSelected: (_) => setState(() => _selectedCategory = category),
            ),
          ],
        ],
      ),
    );
  }

  Widget _garmentTile(ClothingItem item) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      key: ValueKey('wardrobe-item-${item.id}'),
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: _busy ? null : () => _openEditor(item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm, AppSpacing.sm, 0, AppSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GarmentPhoto(item: item, images: _images, size: 84, radius: 12),
              const SizedBox(width: AppSpacing.mdSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      '${item.category.label} · ${item.color}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                    Tooltip(
                      key: ValueKey('toggle-laundry-${item.id}'),
                      message: item.laundryStatus == LaundryStatus.clean
                          ? 'Kirli İşaretle'
                          : 'Temiz İşaretle',
                      child: LaundryStatusBadge(
                        status: item.laundryStatus,
                        onTap: _busy ? null : () => _toggleLaundryStatus(item),
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: item.isFavorite
                        ? 'Favorilerden çıkar'
                        : 'Favorilere ekle',
                    onPressed: _busy ? null : () => _toggleFavorite(item),
                    icon: Icon(
                      item.isFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: item.isFavorite ? colors.primary : null,
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Kıyafet işlemleri',
                    enabled: !_busy,
                    onSelected: (choice) {
                      if (choice == 'edit') {
                        _openEditor(item);
                      } else if (choice == 'delete') {
                        _deleteItem(item);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Düzenle')),
                      PopupMenuItem(value: 'delete', child: Text('Sil')),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visible = _filtered;
    final dirty = _items
        .where((item) => item.laundryStatus == LaundryStatus.dirty)
        .length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dolabım'),
        actions: [
          IconButton(
            tooltip: 'Dolabı yenile',
            onPressed: _loading ? null : _reload,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: _repository == null || _ownerId == null
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('add-garment'),
              onPressed: _busy ? null : () => _openEditor(),
              icon: const Icon(Icons.add),
              label: const Text('Kıyafet Ekle'),
            ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? SmartErrorState(message: _error!, onRetry: _reload)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_items.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                              AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                          // Wraps instead of overflowing with large text.
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: AppSpacing.sm,
                            children: [
                              Text(
                                '${_items.length} parça',
                                style: theme.textTheme.titleSmall,
                              ),
                              Text(
                                'Temiz: ${_items.length - dirty} · '
                                'Kirli: $dirty',
                                key: const ValueKey('laundry-counts'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md),
                          child: TextField(
                            key: const ValueKey('wardrobe-search'),
                            onChanged: (value) =>
                                setState(() => _search = value),
                            textInputAction: TextInputAction.search,
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              hintText: 'Kıyafet, renk veya marka ara',
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        _filterChips(),
                      ],
                      Expanded(
                        child: _items.isEmpty
                            ? _emptyState()
                            : visible.isEmpty
                                ? const SmartEmptyState(
                                    icon: Icons.filter_alt_off_outlined,
                                    title:
                                        'Filtrelere uygun kıyafet bulunamadı.',
                                    message: 'Filtreleri veya aramayı '
                                        'değiştirmeyi dene.',
                                  )
                                : ListView.separated(
                                    // Room for the add button below the last
                                    // garment.
                                    padding: const EdgeInsets.fromLTRB(
                                      AppSpacing.md,
                                      AppSpacing.xs,
                                      AppSpacing.md,
                                      104,
                                    ),
                                    keyboardDismissBehavior:
                                        ScrollViewKeyboardDismissBehavior
                                            .onDrag,
                                    itemCount: visible.length,
                                    separatorBuilder: (_, __) =>
                                        const SizedBox(height: AppSpacing.sm),
                                    itemBuilder: (context, index) =>
                                        _garmentTile(visible[index]),
                                  ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

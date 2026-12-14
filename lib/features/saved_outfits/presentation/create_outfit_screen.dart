import 'package:flutter/material.dart';
import 'package:smartclothes/core/navigation/unsaved_changes_guard.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/services/outfit_composition.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';

/// Builds a new outfit from the user's own garments, or edits a saved one
/// when [existing] is given.
///
/// Dirty garments can be picked (with a warning); such an outfit is saved
/// but shown as not ready to wear. Automatic recommendations still never
/// use dirty garments.
class CreateOutfitScreen extends StatefulWidget {
  const CreateOutfitScreen({
    super.key,
    required this.controller,
    this.existing,
    this.images,
  });

  final SavedOutfitsController controller;
  final SavedOutfit? existing;
  final WardrobeImageStore? images;

  @override
  State<CreateOutfitScreen> createState() => _CreateOutfitScreenState();
}

class _CreateOutfitScreenState extends State<CreateOutfitScreen>
    with UnsavedChangesGuard {
  static const _composition = OutfitComposition();

  /// Categories offered as filters, in the order of a typical outfit.
  static const _filters = <ClothingCategory>[
    ClothingCategory.tops,
    ClothingCategory.bottoms,
    ClothingCategory.dresses,
    ClothingCategory.shoes,
    ClothingCategory.outerwear,
    ClothingCategory.accessories,
  ];

  late final TextEditingController _name;
  late final TextEditingController _notes;
  final TextEditingController _search = TextEditingController();
  late bool _favorite;

  /// Selected garment IDs in order (may include deleted garments when
  /// editing; those must be removed before the garment list can change).
  late List<String> _selectedIds;
  ClothingCategory? _filter;
  String _query = '';
  bool _saving = false;
  late final WardrobeImageStore? _images;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.name ?? '');
    _notes = TextEditingController(text: existing?.notes ?? '');
    _favorite = existing?.isFavorite ?? false;
    _selectedIds = [...?existing?.clothingItemIds];
    _images = widget.images ?? currentImageStore();
    widget.controller.addListener(_onControllerChanged);
    _name.addListener(_onTextChanged);
    _notes.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _name.dispose();
    _notes.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  Map<String, ClothingItem>? get _wardrobe => widget.controller.wardrobeById;

  List<ClothingItem> get _selectedItems {
    final wardrobe = _wardrobe ?? const <String, ClothingItem>{};
    return [
      for (final id in _selectedIds)
        if (wardrobe[id] != null) wardrobe[id]!,
    ];
  }

  List<String> get _missingIds {
    final wardrobe = _wardrobe;
    if (wardrobe == null) return const <String>[];
    return _selectedIds.where((id) => wardrobe[id] == null).toList();
  }

  bool get _itemsChanged {
    final existing = widget.existing;
    if (existing == null) return true;
    return SavedOutfit.fingerprintOf(existing.clothingItemIds) !=
        SavedOutfit.fingerprintOf(_selectedIds);
  }

  @override
  bool get hasUnsavedChanges => _hasChanges && !_saving;

  @override
  Future<bool> confirmDiscard() => _confirmDiscard();

  bool get _hasChanges {
    final existing = widget.existing;
    if (existing == null) {
      return _selectedIds.isNotEmpty ||
          _name.text.trim().isNotEmpty ||
          _notes.text.trim().isNotEmpty ||
          _favorite;
    }
    return _itemsChanged ||
        _selectedIds.join(',') != existing.clothingItemIds.join(',') ||
        _name.text.trim() != existing.name ||
        _notes.text.trim() != (existing.notes ?? '') ||
        _favorite != existing.isFavorite;
  }

  /// Problem that blocks saving, or `null`.
  String? get _blocker {
    if (_wardrobe == null) return 'Dolabın okunamadı.';
    final missing = _missingIds;
    if (missing.isNotEmpty && (_itemsChanged || !_editing)) {
      return 'Eksik parçaları çıkar veya yerine yenisini seç.';
    }
    if (missing.isEmpty || _itemsChanged) {
      final message = _composition.check(_selectedItems).message;
      if (message != null) return message;
    }
    if (_name.text.trim().isEmpty) return 'Kombin adı gir.';
    return null;
  }

  void _toggle(ClothingItem item) {
    setState(() {
      if (_selectedIds.contains(item.id)) {
        _selectedIds = _selectedIds.where((id) => id != item.id).toList();
        return;
      }
      final missing = _missingIds;
      final kept = _composition.select(_selectedItems, item);
      // Keep deleted garments visible until the user removes them.
      _selectedIds = [...missing, ...kept.map((entry) => entry.id)];
      if (_name.text.trim().isEmpty && !_editing) {
        _name.text =
            '${item.name} kombini'.length > SavedOutfitLimits.maxNameLength
                ? item.name
                : '${item.name} kombini';
      }
    });
  }

  void _remove(String id) {
    setState(() {
      _selectedIds = _selectedIds.where((entry) => entry != id).toList();
    });
  }

  Future<void> _save() async {
    if (_saving || _blocker != null) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final SavedOutfit result;
      final existing = widget.existing;
      final notes = _notes.text.trim();
      if (existing == null) {
        result = await widget.controller.saveOutfit(
          clothingItemIds: _selectedIds,
          name: _name.text,
          notes: notes.isEmpty ? null : notes,
          isFavorite: _favorite,
        );
      } else {
        result = await widget.controller.updateOutfit(existing.copyWith(
          name: _name.text,
          clothingItemIds: _selectedIds,
          isFavorite: _favorite,
          notes: notes.isEmpty ? null : notes,
          clearNotes: notes.isEmpty,
        ));
      }
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(_editing ? 'Kombin güncellendi.' : 'Kombin kaydedildi.'),
      ));
      Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
          SnackBar(content: Text(savedOutfitErrorMessage(error))));
    }
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Değişiklikler kaydedilmedi'),
        content: const Text('Çıkarsan yaptığın değişiklikler kaybolacak.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Düzenlemeye dön'),
          ),
          TextButton(
            key: const ValueKey('discard-outfit-changes'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Çık'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  List<ClothingItem> _candidates() {
    final wardrobe = _wardrobe;
    if (wardrobe == null) return const <ClothingItem>[];
    final owner = widget.controller.ownerId;
    final query = _query.trim().toLowerCase();
    final items = wardrobe.values.where((item) {
      if (item.ownerId != owner) return false;
      if (_filter != null && item.category != _filter) return false;
      if (query.isEmpty) return true;
      return item.name.toLowerCase().contains(query) ||
          item.color.toLowerCase().contains(query) ||
          (item.brand?.toLowerCase().contains(query) ?? false);
    }).toList()
      ..sort((a, b) {
        final byCategory = a.category.index.compareTo(b.category.index);
        return byCategory != 0 ? byCategory : a.name.compareTo(b.name);
      });
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final wardrobe = _wardrobe;
    final selected = _selectedItems;
    final missing = _missingIds;
    final dirty = selected
        .where((item) => item.laundryStatus == LaundryStatus.dirty)
        .toList();
    final blocker = _blocker;
    final candidates = _candidates();

    return PopScope(
      canPop: !_hasChanges || _saving,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _confirmDiscard() && mounted) navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_editing ? 'Kombini Düzenle' : 'Yeni Kombin'),
        ),
        body: SafeArea(
          child: wardrobe == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Dolabın okunamadı.'),
                      const SizedBox(height: AppSpacing.sm),
                      OutlinedButton.icon(
                        onPressed: widget.controller.refreshWardrobe,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Tekrar dene'),
                      ),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    Text('Seçilen parçalar', style: theme.textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.sm),
                    if (_selectedIds.isEmpty)
                      Text(
                        'Aşağıdan üst + alt + ayakkabı veya elbise + ayakkabı '
                        'seç. Dış giyim ve aksesuar isteğe bağlı.',
                        style: theme.textTheme.bodySmall,
                      )
                    else
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final id in _selectedIds)
                            InputChip(
                              key: ValueKey('selected-$id'),
                              avatar: GarmentPhoto(
                                item: wardrobe[id],
                                images: _images,
                                size: 24,
                                radius: 12,
                              ),
                              label: Text(
                                wardrobe[id]?.name ?? 'Silinmiş parça',
                                overflow: TextOverflow.ellipsis,
                              ),
                              onDeleted: _saving ? null : () => _remove(id),
                              deleteButtonTooltipMessage: 'Çıkar',
                            ),
                        ],
                      ),
                    if (dirty.isNotEmpty)
                      _Notice(
                        key: const ValueKey('create-outfit-dirty-warning'),
                        icon: Icons.local_laundry_service_outlined,
                        color: colors.tertiary,
                        text: 'Kirli parça seçtin: '
                            '${dirty.map((item) => item.name).join(', ')}. '
                            'Kombin kaydedilir ama giyilmeye hazır görünmez.',
                      ),
                    if (missing.isNotEmpty)
                      _Notice(
                        key: const ValueKey('create-outfit-missing-warning'),
                        icon: Icons.report_problem_outlined,
                        color: colors.error,
                        text: '${missing.length} parça dolabından silinmiş. '
                            'Çıkarıp yerine yenisini seçebilirsin.',
                      ),
                    if (blocker != null && _selectedIds.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Text(
                          blocker,
                          key: const ValueKey('create-outfit-blocker'),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: colors.error),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      key: const ValueKey('create-outfit-name'),
                      controller: _name,
                      enabled: !_saving,
                      maxLength: SavedOutfitLimits.maxNameLength,
                      decoration:
                          const InputDecoration(labelText: 'Kombin adı'),
                    ),
                    TextField(
                      key: const ValueKey('create-outfit-notes'),
                      controller: _notes,
                      enabled: !_saving,
                      maxLength: SavedOutfitLimits.maxNotesLength,
                      minLines: 1,
                      maxLines: 3,
                      decoration: const InputDecoration(
                          labelText: 'Not (isteğe bağlı)'),
                    ),
                    SwitchListTile(
                      key: const ValueKey('create-outfit-favorite'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Favorilere ekle'),
                      value: _favorite,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _favorite = value),
                    ),
                    const Divider(),
                    Text('Dolabından seç', style: theme.textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      key: const ValueKey('create-outfit-search'),
                      controller: _search,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Ad, renk veya marka ara',
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          Padding(
                            padding:
                                const EdgeInsets.only(right: AppSpacing.xs),
                            child: ChoiceChip(
                              key: const ValueKey('create-filter-all'),
                              label: const Text('Tümü'),
                              selected: _filter == null,
                              onSelected: (_) => setState(() => _filter = null),
                            ),
                          ),
                          for (final category in _filters)
                            Padding(
                              padding:
                                  const EdgeInsets.only(right: AppSpacing.xs),
                              child: ChoiceChip(
                                key: ValueKey('create-filter-${category.name}'),
                                label: Text(category.label),
                                selected: _filter == category,
                                onSelected: (_) =>
                                    setState(() => _filter = category),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (candidates.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Text(
                          wardrobe.isEmpty
                              ? 'Dolabın boş. Önce Dolabım ekranından kıyafet ekle.'
                              : 'Bu filtreye uygun kıyafet yok.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    else
                      for (final item in candidates)
                        _GarmentOption(
                          key: ValueKey('pick-${item.id}'),
                          item: item,
                          images: _images,
                          selected: _selectedIds.contains(item.id),
                          enabled: !_saving,
                          onTap: () => _toggle(item),
                        ),
                    const SizedBox(height: 80),
                  ],
                ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.all(AppSpacing.md),
          child: FilledButton.icon(
            key: const ValueKey('create-outfit-save'),
            onPressed: blocker == null && !_saving ? _save : null,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.bookmark_add_outlined),
            label: Text(_editing ? 'Değişiklikleri kaydet' : 'Kombini kaydet'),
          ),
        ),
      ),
    );
  }
}

class _GarmentOption extends StatelessWidget {
  const _GarmentOption({
    super.key,
    required this.item,
    required this.images,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final ClothingItem item;
  final WardrobeImageStore? images;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dirty = item.laundryStatus == LaundryStatus.dirty;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: enabled,
      onTap: onTap,
      leading: GarmentPhoto(item: item, images: images, size: 48),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        dirty
            ? '${item.category.label} · ${item.color} · Kirli'
            : '${item.category.label} · ${item.color}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: dirty
            ? theme.textTheme.bodySmall?.copyWith(color: colors.tertiary)
            : null,
      ),
      trailing: Icon(
        selected ? Icons.check_circle : Icons.add_circle_outline,
        color: selected ? colors.primary : colors.onSurfaceVariant,
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: AppRadius.roundedSm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

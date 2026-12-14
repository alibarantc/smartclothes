import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/presentation/create_outfit_screen.dart';
import 'package:smartclothes/features/saved_outfits/presentation/widgets/outfit_widgets.dart';
import 'package:smartclothes/features/saved_outfits/services/outfit_availability_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_confirm_sheet.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_formatting.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';

/// One saved outfit with its current garments (live from the wardrobe),
/// availability, and favourite / edit / delete actions.
class SavedOutfitDetailScreen extends StatefulWidget {
  const SavedOutfitDetailScreen({
    super.key,
    required this.controller,
    required this.outfitId,
    this.images,
    this.wardrobeRepository,
    this.wearHistoryController,
  });

  final SavedOutfitsController controller;

  /// Defaults to [WearHistoryController.instance].
  final WearHistoryController? wearHistoryController;
  final String outfitId;
  final WardrobeImageStore? images;

  /// Used to open a garment's editor; defaults to the current session's.
  final WardrobeRepository? wardrobeRepository;

  @override
  State<SavedOutfitDetailScreen> createState() =>
      _SavedOutfitDetailScreenState();
}

class _SavedOutfitDetailScreenState extends State<SavedOutfitDetailScreen> {
  late final WardrobeImageStore? _images;
  late final WearHistoryController _wear =
      widget.wearHistoryController ?? WearHistoryController.instance;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _images = widget.images ?? currentImageStore();
    widget.controller.addListener(_onChanged);
    _wear.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    _wear.removeListener(_onChanged);
    super.dispose();
  }

  Future<void> _wearToday(
          SavedOutfit outfit, OutfitAvailabilityReport report) =>
      startWearFlow(
        context,
        controller: _wear,
        images: _images,
        draft: WearDraft(
          items: report.items,
          outfitName: outfit.name,
          outfitId: outfit.id,
          source: WearSource.saved,
        ),
      );

  /// Most recent record of this outfit within the loaded window.
  WearHistoryEntry? _lastWear(SavedOutfit outfit) {
    final fingerprint = WearHistoryEntry.fingerprintOf(outfit.clothingItemIds);
    for (final entry in _wear.recentEntries) {
      if (entry.outfitId == outfit.id || entry.fingerprint == fingerprint) {
        return entry;
      }
    }
    return null;
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _show(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleFavorite(SavedOutfit outfit) async {
    try {
      await widget.controller.setFavorite(outfit, !outfit.isFavorite);
      if (!mounted) return;
      _show(outfit.isFavorite
          ? 'Favorilerden çıkarıldı.'
          : 'Favorilere eklendi.');
    } catch (error) {
      if (mounted) _show(savedOutfitErrorMessage(error));
    }
  }

  Future<void> _edit(SavedOutfit outfit) async {
    await Navigator.of(context).push<SavedOutfit>(MaterialPageRoute(
      builder: (_) => CreateOutfitScreen(
        controller: widget.controller,
        existing: outfit,
        images: _images,
      ),
    ));
  }

  Future<void> _delete(SavedOutfit outfit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Kombin silinsin mi?'),
        content: Text(
          '"${outfit.name}" kayıtlı kombinlerinden silinecek. '
          'Dolabındaki kıyafetler ve fotoğrafları silinmez.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            key: const ValueKey('confirm-delete-outfit'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.controller.deleteOutfit(outfit);
      messenger.showSnackBar(const SnackBar(content: Text('Kombin silindi.')));
      if (mounted) navigator.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _show(savedOutfitErrorMessage(error));
    }
  }

  Future<void> _openGarment(ClothingItem item) async {
    final owner = widget.controller.ownerId;
    WardrobeRepository? repository = widget.wardrobeRepository;
    try {
      repository ??= WardrobeRepositoryFactory.forCurrentSession();
    } catch (_) {
      repository = null;
    }
    final images = _images;
    if (owner == null || repository == null || images == null) {
      _show('Kıyafet detayı şu an açılamıyor.');
      return;
    }
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ClothingItemEditorScreen(
        ownerId: owner,
        repository: repository!,
        images: images,
        existing: item,
      ),
    ));
    // The garment's new name, photo or laundry state shows up here.
    if (changed == true) await widget.controller.refreshWardrobe();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final outfit = widget.controller.byId(widget.outfitId);
    if (outfit == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Kombin')),
        body: const Center(child: Text('Bu kombin artık kayıtlı değil.')),
      );
    }
    final report = widget.controller.availabilityOf(outfit);
    final wardrobe = widget.controller.wardrobeById;
    final busyFavorite = widget.controller.isFavoriteBusy(outfit.id);

    return Scaffold(
      appBar: AppBar(
        title: Text(outfit.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const ValueKey('detail-favorite'),
            tooltip:
                outfit.isFavorite ? 'Favorilerden çıkar' : 'Favorilere ekle',
            onPressed:
                busyFavorite || _busy ? null : () => _toggleFavorite(outfit),
            icon: Icon(
              outfit.isFavorite ? Icons.favorite : Icons.favorite_border,
              color: outfit.isFavorite ? colors.error : null,
            ),
          ),
          IconButton(
            key: const ValueKey('detail-edit'),
            tooltip: 'Düzenle',
            onPressed: _busy ? null : () => _edit(outfit),
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            key: const ValueKey('detail-delete'),
            tooltip: 'Sil',
            onPressed: _busy ? null : () => _delete(outfit),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AvailabilityBadge(status: report.status),
                Text(
                  outfit.source == SavedOutfitSource.manual
                      ? 'Manuel kombin'
                      : 'Önerilerden kaydedildi',
                  key: const ValueKey('detail-source'),
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  'Kayıt: ${formatSavedDate(outfit.createdAt)}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            if (report.status == OutfitAvailability.dirty)
              _Hint(
                key: const ValueKey('detail-dirty-warning'),
                text: 'Kirli parçalar: '
                    '${report.dirtyItems.map((item) => item.name).join(', ')}. '
                    'Yıkandıklarında kombin yeniden hazır görünür.',
              ),
            if (report.status == OutfitAvailability.missing)
              _Hint(
                key: const ValueKey('detail-missing-warning'),
                text: '${report.missingIds.length} parça dolabından silinmiş. '
                    'Kombini düzenleyip yerine yenisini seçebilirsin.',
              ),
            if (report.status == OutfitAvailability.unknown)
              const _Hint(
                key: ValueKey('detail-unknown-warning'),
                text: 'Dolabın okunamadığı için parçaların durumu '
                    'doğrulanamadı.',
              ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('detail-wear-today'),
                // Missing or unverifiable pieces cannot be recorded; dirty
                // ones are explained in the sheet (an earlier day works).
                onPressed: _busy ||
                        report.status == OutfitAvailability.missing ||
                        report.status == OutfitAvailability.unknown
                    ? null
                    : () => _wearToday(outfit, report),
                icon: const Icon(Icons.checkroom),
                label: const Text('Bugün Giydim'),
              ),
            ),
            if (_lastWear(outfit) case final last?)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'Son giyilme: ${formatDayLabel(last.localDate, _wear.now())}',
                  key: const ValueKey('detail-last-worn'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (outfit.notes != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text('Not', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Text(outfit.notes!, key: const ValueKey('detail-notes')),
            ],
            const SizedBox(height: AppSpacing.md),
            Text('Parçalar', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            for (final id in outfit.clothingItemIds)
              _GarmentRow(
                key: ValueKey('detail-item-$id'),
                item: wardrobe?[id],
                known: wardrobe != null,
                images: _images,
                onTap: wardrobe?[id] == null
                    ? null
                    : () => _openGarment(wardrobe![id]!),
              ),
          ],
        ),
      ),
    );
  }
}

class _GarmentRow extends StatelessWidget {
  const _GarmentRow({
    super.key,
    required this.item,
    required this.known,
    required this.images,
    required this.onTap,
  });

  final ClothingItem? item;

  /// `false` when the wardrobe could not be read.
  final bool known;
  final WardrobeImageStore? images;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final garment = item;
    if (garment == null) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: GarmentPhoto(item: null, images: images, size: 52),
        title: Text(known ? 'Silinmiş parça' : 'Parça doğrulanamadı'),
        subtitle: Text(known
            ? 'Bu kıyafet artık dolabında yok.'
            : 'Dolap bilgisi okunamadı.'),
      );
    }
    final dirty = garment.laundryStatus == LaundryStatus.dirty;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: GarmentPhoto(item: garment, images: images, size: 52),
      title: Text(garment.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${garment.category.label} · ${garment.color} · '
        '${garment.laundryStatus.label}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: dirty
            ? theme.textTheme.bodySmall?.copyWith(color: colors.tertiary)
            : null,
      ),
      trailing: const Icon(Icons.chevron_right),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({super.key, required this.text});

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
          Icon(Icons.info_outline, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

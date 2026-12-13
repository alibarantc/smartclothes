import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_formatting.dart';

extension WearSourceLabel on WearSource {
  String get label => switch (this) {
        WearSource.recommended => 'Önerilerden',
        WearSource.saved => 'Kayıtlı kombin',
        WearSource.manual => 'Manuel',
        WearSource.singleItem => 'Tek parça',
      };
}

/// One wear record: pieces (as they were), date, note editing and delete.
/// Garments that were deleted later still show from the record's snapshot.
class WearEntryDetailScreen extends StatefulWidget {
  const WearEntryDetailScreen({
    super.key,
    required this.controller,
    required this.entry,
    this.images,
    this.wardrobeRepository,
  });

  final WearHistoryController controller;
  final WearHistoryEntry entry;
  final WardrobeImageStore? images;
  final WardrobeRepository? wardrobeRepository;

  @override
  State<WearEntryDetailScreen> createState() => _WearEntryDetailScreenState();
}

class _WearEntryDetailScreenState extends State<WearEntryDetailScreen> {
  late WearHistoryEntry _entry = widget.entry;
  bool _busy = false;

  void _show(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editNotes() async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => _NotesDialog(initial: _entry.notes ?? ''),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated = await widget.controller.updateNotes(_entry.id, result);
      if (!mounted) return;
      setState(() => _entry = updated);
      _show('Not kaydedildi.');
    } catch (error) {
      if (mounted) _show(wearErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kaydı sil'),
        content: const Text(
          'Bu kullanım kaydı geçmişten silinecek. Kıyafetlerin ve kombinin '
          'silinmez; çamaşır durumları değişmez.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            key: const ValueKey('wear-detail-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.controller.deleteEntry(_entry.id);
      if (!mounted) return;
      _show('Kayıt silindi.');
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _show(wearErrorMessage(error));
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
    final images = widget.images;
    if (owner == null || repository == null || images == null) {
      _show('Kıyafet detayı şu an açılamıyor.');
      return;
    }
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ClothingItemEditorScreen(
        ownerId: owner,
        repository: repository!,
        images: images,
        existing: item,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entry = _entry;
    final wardrobe = widget.controller.wardrobeById;
    final local = entry.wornAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final dirty = entry.dirtyItemIds.toSet();

    return Scaffold(
      appBar: AppBar(
        title: Text(entry.outfitName,
            maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const ValueKey('wear-detail-edit-notes'),
            tooltip: 'Notu düzenle',
            onPressed: _busy ? null : _editNotes,
            icon: const Icon(Icons.edit_note),
          ),
          IconButton(
            key: const ValueKey('wear-detail-delete'),
            tooltip: 'Kaydı sil',
            onPressed: _busy ? null : _delete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            if (_busy) const LinearProgressIndicator(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(
                '${formatDayLabel(entry.localDate, widget.controller.now())}'
                ', ${two(local.hour)}:${two(local.minute)}',
                key: const ValueKey('wear-detail-date'),
              ),
              subtitle: Text(entry.source.label),
            ),
            Text('Not', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            Text(
              entry.notes ?? 'Not eklenmemiş.',
              key: const ValueKey('wear-detail-notes'),
              style: entry.notes == null
                  ? theme.textTheme.bodyMedium
                      ?.copyWith(color: colors.onSurfaceVariant)
                  : null,
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Parçalar', style: theme.textTheme.titleSmall),
            for (final snapshot in entry.garmentSnapshots)
              Builder(builder: (context) {
                final current = wardrobe?[snapshot.clothingItemId];
                final deleted = wardrobe != null && current == null;
                return ListTile(
                  key: ValueKey('wear-detail-item-${snapshot.clothingItemId}'),
                  contentPadding: EdgeInsets.zero,
                  leading: GarmentPhoto(
                    item: deleted
                        ? null
                        : current ?? snapshotAsItem(snapshot, entry.ownerId),
                    images: widget.images,
                    size: 44,
                  ),
                  title: Text(current?.name ?? snapshot.name),
                  subtitle: Text([
                    snapshot.category.label,
                    snapshot.color,
                    if (dirty.contains(snapshot.clothingItemId))
                      'kirli sepetine atıldı',
                    if (deleted) 'Bu parça dolabından silinmiş',
                  ].join(' · ')),
                  trailing:
                      current == null ? null : const Icon(Icons.chevron_right),
                  onTap: current == null ? null : () => _openGarment(current),
                );
              }),
          ],
        ),
      ),
    );
  }
}

/// Owns its text controller so it is disposed only with the dialog (after
/// the closing animation).
class _NotesDialog extends StatefulWidget {
  const _NotesDialog({required this.initial});

  final String initial;

  @override
  State<_NotesDialog> createState() => _NotesDialogState();
}

class _NotesDialogState extends State<_NotesDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Notu düzenle'),
      content: TextField(
        key: const ValueKey('wear-detail-notes-field'),
        controller: _controller,
        autofocus: true,
        maxLength: WearHistoryLimits.maxNotesLength,
        maxLines: 3,
        decoration: const InputDecoration(hintText: 'Not'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          key: const ValueKey('wear-detail-notes-save'),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Kaydet'),
        ),
      ],
    );
  }
}

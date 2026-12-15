import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/saved_outfits/presentation/widgets/outfit_widgets.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_formatting.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';

/// "Bugün Giydim" flow shared by recommendation cards, saved outfits,
/// favourites, the home screen and garment details.
///
/// 1. Checks the garments against the current wardrobe (missing, foreign or
///    dirty pieces are explained, never recorded).
/// 2. Shows the confirmation sheet (date, note, laundry selection).
/// 3. On success shows a SnackBar with "Geri Al".
Future<RecordWearResult?> startWearFlow(
  BuildContext context, {
  required WearDraft draft,
  WearHistoryController? controller,
  WardrobeImageStore? images,
}) async {
  final wear = controller ?? WearHistoryController.instance;
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final auth = AuthService.instance;
  final owner =
      wear.ownerId ?? (auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid);
  if (owner == null) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Kayıt için giriş yap veya demo modunu aç.')));
    return null;
  }
  if (!wear.isReady || wear.wardrobeById == null) {
    await wear.initialize(owner);
  }
  if (!context.mounted) return null;
  if (!wear.isReady || wear.ownerId != owner) {
    messenger.showSnackBar(SnackBar(
        content: Text(wear.error ?? 'Kullanım geçmişi şu an açılamıyor.')));
    return null;
  }
  // The caller's garments are the freshest copy (its own wardrobe read);
  // the shared cache fills in the rest. The transaction checks again.
  final wardrobe = {
    ...wear.wardrobeById!,
    for (final item in draft.items)
      if (item.ownerId == owner) item.id: item,
  };
  // Missing or foreign pieces can never be recorded; dirty ones only block
  // today (the sheet still allows an earlier day).
  const tracking = WearTrackingService();
  final blocker = tracking.blocker(draft,
      ownerId: owner, wardrobe: wardrobe, isToday: false);
  if (blocker != null) {
    messenger.showSnackBar(SnackBar(content: Text(blocker)));
    return null;
  }
  final current = [for (final item in draft.items) wardrobe[item.id]!];
  final fresh = WearDraft(
    items: current,
    outfitName: draft.outfitName,
    source: draft.source,
    outfitId: draft.outfitId,
  );
  final result = await showModalBottomSheet<RecordWearResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => WearConfirmSheet(
      draft: fresh,
      controller: wear,
      images: images,
    ),
  );
  if (result == null || !context.mounted) return result;
  final isToday = result.entry.localDate == wear.todayLocalDate;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      key: const ValueKey('wear-success-snackbar'),
      duration: const Duration(seconds: 6),
      content: Text(result.alreadyRecorded
          ? 'Bu kayıt zaten yapılmıştı.'
          : isToday
              ? '"${result.entry.outfitName}" bugün giyildi olarak kaydedildi.'
              : '"${result.entry.outfitName}" '
                  '${formatDayLabel(result.entry.localDate, wear.now())} '
                  'için kaydedildi.'),
      action: SnackBarAction(
        key: const ValueKey('wear-undo'),
        label: 'Geri Al',
        onPressed: () => _undo(messenger, wear, result.entry.id),
      ),
    ));
  return result;
}

Future<void> _undo(ScaffoldMessengerState messenger, WearHistoryController wear,
    String entryId) async {
  try {
    final removed = await wear.undoWear(entryId);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(removed.wasPresent
            ? 'Kayıt geri alındı.'
            : 'Kayıt zaten geri alınmıştı.'),
      ));
  } catch (error) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(wearErrorMessage(error))));
  }
}

/// Confirmation sheet. It performs the write itself so that errors are
/// shown in place and a retry reuses the same record ID (idempotent).
class WearConfirmSheet extends StatefulWidget {
  const WearConfirmSheet({
    super.key,
    required this.draft,
    required this.controller,
    this.images,
  });

  final WearDraft draft;
  final WearHistoryController controller;
  final WardrobeImageStore? images;

  @override
  State<WearConfirmSheet> createState() => _WearConfirmSheetState();
}

class _WearConfirmSheetState extends State<WearConfirmSheet> {
  late final String _entryId =
      WearTrackingService.newEntryId(widget.controller.now());
  late Set<String> _dirty =
      WearTrackingService.defaultDirtySelection(widget.draft.items);
  final TextEditingController _notes = TextEditingController();
  DateTime? _day; // null = today
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  DateTime get _today => dateOnly(widget.controller.now().toLocal());
  bool get _isToday => _day == null || _day == _today;

  List<ClothingItem> get _dirtyNow => widget.draft.items
      .where((item) => item.laundryStatus == LaundryStatus.dirty)
      .toList();

  Future<void> _pickDay() async {
    final today = _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _day ?? today,
      firstDate: DateTime(today.year - 2),
      lastDate: today, // no future records
      helpText: 'Hangi gün giydin?',
      cancelText: 'Vazgeç',
      confirmText: 'Seç',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _day = dateOnly(picked) == today ? null : dateOnly(picked);
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return; // double tap
    if (_isToday && _dirtyNow.isNotEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await widget.controller.recordWear(
        draft: widget.draft,
        entryId: _entryId,
        day: _day,
        dirtyItemIds: _isToday ? _dirty : const <String>{},
        notes: _notes.text,
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = wearErrorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final items = widget.draft.items;
    final dirtyNow = _dirtyNow;
    final blockedToday = _isToday && dirtyNow.isNotEmpty;
    final dayText =
        _isToday ? 'Bugün, ${formatLongDate(_today)}' : formatLongDate(_day!);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        key: const ValueKey('wear-sheet'),
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Bugün Giydim', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                OutfitCollage(items: items, images: widget.images, size: 64),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.draft.outfitName,
                        key: const ValueKey('wear-sheet-name'),
                        style: theme.textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text('${items.length} parça',
                          style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            ListTile(
              key: const ValueKey('wear-sheet-date'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(dayText),
              subtitle: _isToday
                  ? null
                  : const Text('Geçmiş tarihli kayıt çamaşır durumunu '
                      'değiştirmez.'),
              trailing: TextButton(
                key: const ValueKey('wear-sheet-change-date'),
                onPressed: _saving ? null : _pickDay,
                child: const Text('Değiştir'),
              ),
            ),
            if (blockedToday)
              Container(
                key: const ValueKey('wear-sheet-dirty-warning'),
                padding: const EdgeInsets.all(AppSpacing.sm),
                margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: AppRadius.roundedSm,
                ),
                child: Text(
                  'Kirli parça var: '
                  '${dirtyNow.map((item) => item.name).join(', ')}. '
                  'Bugün için kaydedilemez; temiz olarak işaretle veya '
                  'geçmiş bir gün seç.',
                  style: TextStyle(color: colors.onErrorContainer),
                ),
              ),
            Text(
              _isToday ? 'Kirli sepetine atılacak parçalar' : 'Parçalar',
              style: theme.textTheme.titleSmall,
            ),
            for (final item in items)
              CheckboxListTile(
                key: ValueKey('wear-dirty-${item.id}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.trailing,
                secondary:
                    GarmentPhoto(item: item, images: widget.images, size: 40),
                title: Text(item.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(item.laundryStatus == LaundryStatus.dirty
                    ? '${item.category.label} · şu an kirli'
                    : item.category.label),
                value: _isToday && _dirty.contains(item.id),
                onChanged: !_isToday || _saving
                    ? null
                    : (value) => setState(() {
                          _dirty = {..._dirty};
                          value == true
                              ? _dirty.add(item.id)
                              : _dirty.remove(item.id);
                        }),
              ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const ValueKey('wear-sheet-notes'),
              controller: _notes,
              enabled: !_saving,
              maxLength: WearHistoryLimits.maxNotesLength,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Not (isteğe bağlı)',
                hintText: 'Örn. iş toplantısı',
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(
                  _error!,
                  key: const ValueKey('wear-sheet-error'),
                  style: TextStyle(color: colors.error),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('wear-sheet-cancel'),
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('Vazgeç'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    key: const ValueKey('wear-sheet-save'),
                    onPressed: _saving || blockedToday ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const FittedBox(child: Text('Giyildi Olarak Kaydet')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact "Bugün Giydim" button used on outfit cards.
class WearTodayButton extends StatelessWidget {
  const WearTodayButton({
    super.key,
    required this.onPressed,
    this.compact = false,
    this.worn = false,
  });

  final VoidCallback? onPressed;

  /// Icon only (tight card rows).
  final bool compact;

  /// Already recorded today.
  final bool worn;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(worn ? Icons.check_circle : Icons.checkroom);
    if (compact) {
      return IconButton(
        tooltip: worn ? 'Bugün giyildi' : 'Bugün Giydim',
        onPressed: onPressed,
        icon: icon,
        color: worn ? Theme.of(context).colorScheme.primary : null,
      );
    }
    if (worn) {
      return TextButton.icon(
        onPressed: onPressed,
        icon: icon,
        label: const Text('Bugün giyildi'),
      );
    }
    // The main daily action: a filled (tonal) button.
    return FilledButton.tonalIcon(
      onPressed: onPressed,
      icon: icon,
      label: const Text('Bugün Giydim'),
    );
  }
}

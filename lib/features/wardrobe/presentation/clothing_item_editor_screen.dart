import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smartclothes/core/navigation/unsaved_changes_guard.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_photo_service.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/garment_usage_section.dart';

/// One selected, validated photo. No image bytes enter SharedPreferences.
class PickedWardrobePhoto {
  const PickedWardrobePhoto({required this.bytes, required this.contentType});
  final Uint8List bytes;
  final String contentType;
}

/// Form for adding or updating wardrobe items. The storage implementation is
/// injected so demo items persist locally while authenticated items use cloud.
class ClothingItemEditorScreen extends StatefulWidget {
  const ClothingItemEditorScreen({
    super.key,
    required this.ownerId,
    required this.repository,
    required this.images,
    this.existing,
    this.pickPhoto,
    this.wearHistoryController,
    this.prefill,
    this.onSaved,
    this.newItemId,
  });

  /// Fixed ID for a NEW garment, so a retried save (e.g. after a purchase)
  /// updates the same record instead of creating a duplicate. Ignored when
  /// [existing] is set.
  final String? newItemId;

  /// Suggested values for a NEW garment (e.g. from Stil Kutusu). Only the
  /// descriptive fields are copied; nothing is saved until the user taps
  /// save. Ignored when [existing] is set.
  final ClothingItem? prefill;

  /// Called with the stored garment right after a successful save.
  final ValueChanged<ClothingItem>? onSaved;

  /// Usage section and single-item "Bugün Giydim" for existing garments.
  /// Defaults to [WearHistoryController.instance].
  final WearHistoryController? wearHistoryController;

  final String ownerId;
  final WardrobeRepository repository;
  final WardrobeImageStore images;
  final ClothingItem? existing;
  final Future<PickedWardrobePhoto?> Function()? pickPhoto;

  @override
  State<ClothingItemEditorScreen> createState() =>
      _ClothingItemEditorScreenState();
}

class _ClothingItemEditorScreenState extends State<ClothingItemEditorScreen>
    with UnsavedChangesGuard {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _colorController;
  late final TextEditingController _brandController;
  late final TextEditingController _notesController;
  late ClothingCategory _category;
  late Set<ClothingSeason> _seasons;
  late Set<ClothingOccasion> _occasions;
  late bool _isFavorite;
  late LaundryStatus _laundryStatus;

  /// The stored garment; follows wears recorded while this screen is open
  /// so saving never overwrites newer counters or laundry state.
  late ClothingItem? _base = widget.existing;
  late final WearHistoryController _wear =
      widget.wearHistoryController ?? WearHistoryController.instance;
  late Set<ClothingStyle> _styles;
  // Optional weather metadata. null = unknown (never assumed false).
  ClothingSubtype? _subtype;
  int? _warmthLevel;
  bool? _isWaterproof;
  bool? _isWindproof;
  bool? _isBreathable;
  bool _saving = false;
  bool _removePhoto = false;
  PickedWardrobePhoto? _newPhoto;
  Future<Uint8List?>? _existingPhoto;

  @override
  void initState() {
    super.initState();
    final old = widget.existing;
    // Field values: the stored garment, or suggested values for a new one.
    final seed = old ?? widget.prefill;
    _nameController = TextEditingController(text: seed?.name ?? '');
    _colorController = TextEditingController(text: seed?.color ?? '');
    _brandController = TextEditingController(text: old?.brand ?? '');
    _notesController = TextEditingController(text: old?.notes ?? '');
    _category = seed?.category ?? ClothingCategory.tops;
    _seasons = {...?seed?.seasons};
    _occasions = {...?seed?.occasions};
    _isFavorite = old?.isFavorite ?? false;
    _laundryStatus = old?.laundryStatus ?? LaundryStatus.clean;
    _styles = {...?seed?.styles};
    _subtype = seed?.validSubtype;
    _warmthLevel = seed?.warmthLevel;
    _isWaterproof = seed?.isWaterproof;
    _isWindproof = seed?.isWindproof;
    _isBreathable = seed?.isBreathable;
    if (old?.photoPath != null) {
      _existingPhoto = widget.images.read(
        ownerId: widget.ownerId, itemId: old!.id,
      );
    }
    if (old != null) _wear.addGarmentListener(_onGarmentsChanged);
    _initialSignature = _signature();
    _initialLaundry = _laundryStatus;
    for (final controller in [
      _nameController,
      _colorController,
      _brandController,
      _notesController,
    ]) {
      controller.addListener(_onTextEdited);
    }
  }

  late String _initialSignature;
  late LaundryStatus _initialLaundry;
  bool _textDirty = false;

  /// Keeps the back-button guard (PopScope.canPop) in step with typing.
  void _onTextEdited() {
    final dirty = hasUnsavedChanges;
    if (dirty != _textDirty && mounted) setState(() => _textDirty = dirty);
  }

  /// Every editable value except laundry (which may follow wears).
  String _signature() => [
        _nameController.text.trim(),
        _colorController.text.trim(),
        _brandController.text.trim(),
        _notesController.text.trim(),
        _category.name,
        (_seasons.map((e) => e.name).toList()..sort()).join(','),
        (_occasions.map((e) => e.name).toList()..sort()).join(','),
        (_styles.map((e) => e.name).toList()..sort()).join(','),
        _isFavorite,
        _subtype?.name,
        _warmthLevel,
        _isWaterproof,
        _isWindproof,
        _isBreathable,
      ].join('|');

  @override
  bool get hasUnsavedChanges =>
      !_saving &&
      (_newPhoto != null ||
          _removePhoto ||
          _laundryStatus != _initialLaundry ||
          _signature() != _initialSignature);

  @override
  Future<bool> confirmDiscard() => confirmDiscardChanges(context,
      discardKey: const ValueKey('discard-garment-changes'));

  /// A wear (or undo) changed this garment: take the new counters, and the
  /// new laundry state unless the user already changed the switch here.
  void _onGarmentsChanged(List<ClothingItem> changed) {
    final base = _base;
    if (base == null || !mounted) return;
    for (final item in changed) {
      if (item.id != base.id || item.ownerId != base.ownerId) continue;
      setState(() {
        if (_laundryStatus == base.laundryStatus) {
          _laundryStatus = item.laundryStatus;
          // Followed a wear, not a user change.
          if (_initialLaundry == base.laundryStatus) {
            _initialLaundry = item.laundryStatus;
          }
        }
        _base = item;
      });
    }
  }

  @override
  void dispose() {
    _wear.removeGarmentListener(_onGarmentsChanged);
    _nameController.dispose();
    _colorController.dispose();
    _brandController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  String? _required(String? value, {int maxLength = 120}) {
    if (value == null || value.trim().isEmpty) return 'Bu alan zorunlu';
    if (value.trim().length > maxLength) return 'En fazla $maxLength karakter';
    return null;
  }

  Future<void> _choosePhoto() async {
    if (_saving) return;
    try {
      PickedWardrobePhoto? photo;
      if (widget.pickPhoto != null) {
        photo = await widget.pickPhoto!();
      } else {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 85,
          // Only the picked image is needed. Without full metadata iOS
          // (PHPicker) does not ask for photo library permission and the
          // photo's EXIF location is not read.
          requestFullMetadata: false,
        );
        if (picked == null) return;
        final filename = picked.name.toLowerCase();
        final mime = filename.endsWith('.png')
            ? 'image/png'
            : filename.endsWith('.webp')
                ? 'image/webp'
                : filename.endsWith('.jpg') || filename.endsWith('.jpeg')
                    ? 'image/jpeg'
                    : '';
        if (mime.isEmpty) {
          if (mounted) _message('Yalnızca JPG, PNG veya WebP fotoğraf seç.');
          return;
        }
        photo = PickedWardrobePhoto(
          bytes: await picked.readAsBytes(), contentType: mime,
        );
      }
      if (photo == null || !mounted) return;
      if (photo.bytes.isEmpty ||
          photo.bytes.lengthInBytes > WardrobePhotoService.maxPhotoBytes ||
          !const {'image/jpeg', 'image/png', 'image/webp'}
              .contains(photo.contentType)) {
        _message('Fotoğraf JPG, PNG veya WebP olmalı ve 8 MB\'ı aşmamalı.');
        return;
      }
      setState(() {
        _newPhoto = photo;
        _removePhoto = false;
      });
    } catch (_) {
      if (mounted) _message('Fotoğraf seçilemedi. Tekrar dene.');
    }
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final previous = _base;
    final now = DateTime.now().toUtc();
    final id = previous?.id ??
        widget.newItemId ??
        'item_${now.microsecondsSinceEpoch}';
    String? photoPath = _removePhoto ? null : previous?.photoPath;
    bool newPhotoStored = false;
    try {
      if (_newPhoto != null) {
        photoPath = await widget.images.save(
          ownerId: widget.ownerId,
          itemId: id,
          bytes: _newPhoto!.bytes,
          contentType: _newPhoto!.contentType,
        );
        newPhotoStored = true;
      }

      final garment = ClothingItem(
        id: id,
        ownerId: widget.ownerId,
        name: _nameController.text.trim(),
        category: _category,
        color: _colorController.text.trim(),
        brand: _brandController.text.trim().isEmpty
            ? null : _brandController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? null : _notesController.text.trim(),
        photoPath: photoPath,
        seasons: _seasons,
        occasions: _occasions,
        isFavorite: _isFavorite,
        laundryStatus: _laundryStatus,
        styles: _styles,
        subtype: _subtype?.category == _category ? _subtype : null,
        warmthLevel: _warmthLevel,
        isWaterproof: _isWaterproof,
        isWindproof: _isWindproof,
        isBreathable: _isBreathable,
        // Usage counters belong to the wear history; editing never resets
        // them. A laundry change here detaches the garment from the wear
        // that dirtied it, so undoing that wear will not revert this edit.
        wearCount: previous?.wearCount ?? 0,
        lastWornAt: previous?.lastWornAt,
        lastWearEntryId: previous?.lastWearEntryId,
        laundryMutationId: previous != null &&
                previous.laundryStatus == _laundryStatus
            ? previous.laundryMutationId
            : null,
        createdAt: previous?.createdAt ?? now,
        updatedAt: now,
      );
      await widget.repository.saveItem(garment);
      if (_removePhoto && previous?.photoPath != null && _newPhoto == null) {
        try {
          await widget.images.delete(ownerId: widget.ownerId, itemId: id);
        } catch (_) {
          // Metadata has been saved; orphan cleanup can be retried on delete.
        }
      }
      widget.onSaved?.call(garment);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      // Only a newly created record can safely be rolled back; replacement
      // photos retain their existing owner-scoped path and may have changed.
      if (previous == null && newPhotoStored) {
        try {
          await widget.images.delete(ownerId: widget.ownerId, itemId: id);
        } catch (_) {
          // Best-effort cleanup for a failed initial metadata write.
        }
      }
      if (mounted) _message('Kıyafet kaydedilemedi. Tekrar dene.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _photoPreview() {
    if (_newPhoto != null) {
      return Image.memory(_newPhoto!.bytes,
          width: 104, height: 104, fit: BoxFit.cover);
    }
    if (_removePhoto || _existingPhoto == null) {
      return const Icon(Icons.add_a_photo_outlined, size: 44);
    }
    return FutureBuilder<Uint8List?>(
      future: _existingPhoto,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(bytes, width: 104, height: 104, fit: BoxFit.cover);
        }
        return const Icon(Icons.photo_outlined, size: 44);
      },
    );
  }

  /// Optional weather properties, collapsed by default. Nothing here is
  /// required and nothing is inferred from the garment name.
  Widget _weatherDetails() {
    final subtypes = ClothingSubtype.forCategory(_category);
    final selectedSubtype =
        _subtype != null && subtypes.contains(_subtype) ? _subtype : null;
    final hasDetails = selectedSubtype != null ||
        _warmthLevel != null ||
        _isWaterproof == true ||
        _isWindproof == true ||
        _isBreathable == true;

    Widget propertyChip(
      String key,
      String label,
      bool? value,
      ValueChanged<bool?> update,
    ) {
      return FilterChip(
        key: ValueKey('garment-$key'),
        label: Text(label),
        selected: value == true,
        // Unselecting means "unknown", not a verified "no".
        onSelected: _saving ? null : (selected) {
          setState(() => update(selected ? true : null));
        },
      );
    }

    return ExpansionTile(
      key: const ValueKey('garment-weather-details'),
      tilePadding: EdgeInsets.zero,
      initiallyExpanded: hasDetails,
      title: const Text('Hava durumu özellikleri (isteğe bağlı)'),
      subtitle: const Text(
        'Bilmediğin alanları boş bırak; kombin önerileri yine çalışır.',
      ),
      childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (subtypes.isNotEmpty) ...[
          DropdownButtonFormField<ClothingSubtype?>(
            key: const ValueKey('garment-subtype'),
            value: selectedSubtype,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Tür'),
            items: [
              const DropdownMenuItem<ClothingSubtype?>(
                value: null,
                child: Text('Belirtilmedi'),
              ),
              ...subtypes.map((subtype) => DropdownMenuItem<ClothingSubtype?>(
                    value: subtype,
                    child: Text(subtype.label),
                  )),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _subtype = value),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        DropdownButtonFormField<int?>(
          key: const ValueKey('garment-warmth'),
          value: _warmthLevel,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Sıcak tutma'),
          items: [
            const DropdownMenuItem<int?>(
              value: null,
              child: Text('Belirtilmedi'),
            ),
            for (var level = minWarmthLevel; level <= maxWarmthLevel; level++)
              DropdownMenuItem<int?>(
                value: level,
                child: Text('$level · ${warmthLevelLabel(level)}'),
              ),
          ],
          onChanged: _saving
              ? null
              : (value) => setState(() => _warmthLevel = value),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            propertyChip('waterproof', 'Su geçirmez', _isWaterproof,
                (value) => _isWaterproof = value),
            propertyChip('windproof', 'Rüzgar geçirmez', _isWindproof,
                (value) => _isWindproof = value),
            propertyChip('breathable', 'Nefes alır', _isBreathable,
                (value) => _isBreathable = value),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Leaving with unsaved input asks first (back button, gesture, and
    // routes closed for a notification).
    return PopScope(
      canPop: !hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await confirmDiscard() && mounted) navigator.pop();
      },
      child: Scaffold(
      appBar: AppBar(title: Text(widget.existing == null
          ? 'Kıyafet Ekle' : 'Kıyafeti Düzenle')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: AppRadius.roundedLg,
                              child: SizedBox(
                                width: 104, height: 104,
                                child: ColoredBox(
                                  color: theme.colorScheme.primaryContainer,
                                  child: Center(child: _photoPreview()),
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _saving ? null : _choosePhoto,
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('Fotoğraf Seç'),
                            ),
                            if (_newPhoto != null ||
                                (widget.existing?.photoPath != null &&
                                    !_removePhoto))
                              TextButton(
                                onPressed: _saving ? null : () {
                                  setState(() {
                                    _newPhoto = null;
                                    _removePhoto = true;
                                  });
                                },
                                child: const Text('Fotoğrafı Kaldır'),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        key: const ValueKey('garment-name'),
                        controller: _nameController,
                        maxLength: 120,
                        decoration: const InputDecoration(
                          labelText: 'Kıyafet adı *',
                          hintText: 'Beyaz pamuklu tişört',
                        ),
                        validator: (value) => _required(value),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      DropdownButtonFormField<ClothingCategory>(
                        key: const ValueKey('garment-category'),
                        value: _category,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Kategori'),
                        items: ClothingCategory.values.map((category) =>
                            DropdownMenuItem(
                              value: category, child: Text(category.label),
                            )).toList(),
                        onChanged: _saving ? null : (value) {
                          if (value == null) return;
                          setState(() {
                            _category = value;
                            // A subtype from another category is dropped.
                            if (_subtype?.category != value) _subtype = null;
                          });
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        key: const ValueKey('garment-color'),
                        controller: _colorController,
                        maxLength: 60,
                        decoration: const InputDecoration(
                          labelText: 'Renk *', hintText: 'Ekru',
                        ),
                        validator: (value) => _required(value, maxLength: 60),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextFormField(
                        controller: _brandController,
                        maxLength: 120,
                        decoration: const InputDecoration(
                          labelText: 'Marka (isteğe bağlı)',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextFormField(
                        controller: _notesController,
                        maxLength: 1000,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Not (isteğe bağlı)',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text('Stil etiketleri', style: theme.textTheme.titleSmall),
                      const SizedBox(height: AppSpacing.xs),
                      const Text('Kıyafetine uygun tarzları seçebilirsin.'),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: ClothingStyle.values.map((style) =>
                            FilterChip(
                              key: ValueKey('garment-style-${style.name}'),
                              label: Text(style.label),
                              selected: _styles.contains(style),
                              onSelected: _saving ? null : (selected) {
                                setState(() {
                                  if (selected) {
                                    _styles.add(style);
                                  } else {
                                    _styles.remove(style);
                                  }
                                });
                              },
                            )).toList(),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text('Mevsim', style: theme.textTheme.titleSmall),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm, runSpacing: AppSpacing.xs,
                        children: ClothingSeason.values.map((season) =>
                            FilterChip(
                              label: Text(season.label),
                              selected: _seasons.contains(season),
                              onSelected: _saving ? null : (chosen) {
                                setState(() {
                                  if (chosen) {
                                    _seasons.add(season);
                                  } else {
                                    _seasons.remove(season);
                                  }
                                });
                              },
                            )).toList(),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text('Kullanım alanı', style: theme.textTheme.titleSmall),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm, runSpacing: AppSpacing.xs,
                        children: ClothingOccasion.values.map((occasion) =>
                            FilterChip(
                              label: Text(occasion.label),
                              selected: _occasions.contains(occasion),
                              onSelected: _saving ? null : (chosen) {
                                setState(() {
                                  if (chosen) {
                                    _occasions.add(occasion);
                                  } else {
                                    _occasions.remove(occasion);
                                  }
                                });
                              },
                            )).toList(),
                      ),
                      SwitchListTile(
                        key: const ValueKey('garment-laundry-status'),
                        title: const Text('Bu kıyafet kirli'),
                        subtitle: const Text(
                          'Kirli kıyafetler kombin adaylarında kullanılmaz.',
                        ),
                        value: _laundryStatus == LaundryStatus.dirty,
                        onChanged: _saving ? null : (value) => setState(() {
                          _laundryStatus =
                              value ? LaundryStatus.dirty : LaundryStatus.clean;
                        }),
                      ),
                      SwitchListTile(
                        title: const Text('Favorilerime ekle'),
                        value: _isFavorite,
                        onChanged: _saving ? null
                            : (value) => setState(() => _isFavorite = value),
                      ),
                      _weatherDetails(),
                      if (_base != null)
                        GarmentUsageSection(
                          item: _base!,
                          controller: _wear,
                          images: widget.images,
                          enabled: !_saving,
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('save-garment'),
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(width: 20, height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(widget.existing == null
                            ? 'Kıyafeti Kaydet' : 'Değişiklikleri Kaydet'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}

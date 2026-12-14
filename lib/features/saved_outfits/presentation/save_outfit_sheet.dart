import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';

class SaveOutfitInput {
  const SaveOutfitInput({
    required this.name,
    this.notes,
    this.isFavorite = false,
  });

  final String name;
  final String? notes;
  final bool isFavorite;
}

/// Asks for a name (pre-filled, editable), optional notes and favourite.
Future<SaveOutfitInput?> showSaveOutfitSheet(
  BuildContext context, {
  required String defaultName,
  bool initialFavorite = false,
}) {
  return showModalBottomSheet<SaveOutfitInput>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => SaveOutfitSheet(
      defaultName: defaultName,
      initialFavorite: initialFavorite,
    ),
  );
}

/// A reasonable default name, never longer than the limit.
String defaultOutfitName(String firstGarmentName) {
  final base = firstGarmentName.trim().isEmpty
      ? 'Yeni kombin'
      : '${firstGarmentName.trim()} kombini';
  return base.length <= SavedOutfitLimits.maxNameLength
      ? base
      : base.substring(0, SavedOutfitLimits.maxNameLength).trimRight();
}

class SaveOutfitSheet extends StatefulWidget {
  const SaveOutfitSheet({
    super.key,
    required this.defaultName,
    this.initialFavorite = false,
  });

  final String defaultName;
  final bool initialFavorite;

  @override
  State<SaveOutfitSheet> createState() => _SaveOutfitSheetState();
}

class _SaveOutfitSheetState extends State<SaveOutfitSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name =
      TextEditingController(text: widget.defaultName);
  final TextEditingController _notes = TextEditingController();
  late bool _favorite = widget.initialFavorite;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(SaveOutfitInput(
      name: _name.text.trim(),
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      isFavorite: _favorite,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.md,
        right: AppSpacing.md,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.md,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Kombini kaydet', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                key: const ValueKey('save-outfit-name'),
                controller: _name,
                maxLength: SavedOutfitLimits.maxNameLength,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Kombin adı'),
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? 'Kombin adı boş olamaz.'
                    : null,
              ),
              TextFormField(
                key: const ValueKey('save-outfit-notes'),
                controller: _notes,
                maxLength: SavedOutfitLimits.maxNotesLength,
                maxLines: 3,
                minLines: 1,
                decoration:
                    const InputDecoration(labelText: 'Not (isteğe bağlı)'),
              ),
              SwitchListTile(
                key: const ValueKey('save-outfit-favorite'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Favorilere ekle'),
                value: _favorite,
                onChanged: (value) => setState(() => _favorite = value),
              ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton.icon(
                key: const ValueKey('save-outfit-confirm'),
                onPressed: _submit,
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('Kaydet'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

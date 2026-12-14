import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/style_box/services/wardrobe_similarity_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';

void _show(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Runs a wishlist/feedback action and reports the outcome.
Future<bool> runStyleBoxAction(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  try {
    await action();
    if (context.mounted && success != null) _show(context, success);
    return true;
  } catch (error) {
    if (context.mounted) _show(context, styleBoxErrorMessage(error));
    return false;
  }
}

/// "Kıyafet olarak ekle": opens the normal garment editor prefilled from
/// the template. Nothing is stored unless the user saves there.
Future<bool> addTemplateAsGarment(
  BuildContext context, {
  required StyleBoxController controller,
  required ClothingTemplate template,
  WardrobeImageStore? images,
  WardrobeRepository? wardrobeRepository,
}) async {
  final owner = controller.ownerId;
  WardrobeRepository? repository = wardrobeRepository;
  try {
    repository ??= WardrobeRepositoryFactory.forCurrentSession();
  } catch (_) {
    repository = null;
  }
  final store = images ?? currentImageStore();
  if (owner == null || repository == null || store == null) {
    _show(context, 'Kıyafet eklemek için giriş yap veya demo modunu aç.');
    return false;
  }
  ClothingItem? saved;
  final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (_) => ClothingItemEditorScreen(
      ownerId: owner,
      repository: repository!,
      images: store,
      prefill: template.asPrefill(owner),
      onSaved: (item) => saved = item,
    ),
  ));
  final item = saved;
  if (changed != true || item == null || !context.mounted) return false;
  // The garment is saved; marking the suggestion as fulfilled is a bonus.
  await runStyleBoxAction(
    context,
    () => controller.garmentAdded(template.id, item),
    success: '${item.name} dolabına eklendi; öneriler güncellendi.',
  );
  final wear = WearHistoryController.instance;
  if (wear.ownerId == owner) {
    wear.updateWardrobe(owner, controller.wardrobe);
  }
  return true;
}

/// "Zaten sahibim": link one of the user's garments, add a new one, or just
/// mark it. Never creates a garment by itself.
Future<void> markTemplateOwned(
  BuildContext context, {
  required StyleBoxController controller,
  required ClothingTemplate template,
  WardrobeImageStore? images,
  WardrobeRepository? wardrobeRepository,
}) async {
  const similarity = WardrobeSimilarityService();
  final candidates = [
    for (final item in controller.wardrobe)
      if (item.category == template.category)
        (item, similarity.compare(template, item)?.score ?? 0),
  ]..sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      return byScore != 0 ? byScore : a.$1.name.compareTo(b.$1.name);
    });
  final choice = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => ListView(
      key: const ValueKey('style-box-owned-sheet'),
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      children: [
        ListTile(
          title: const Text('Zaten sahibim'),
          subtitle: Text(candidates.isEmpty
              ? 'Dolabında bu kategoride kayıtlı parça yok. Yeni kıyafet '
                  'olarak ekleyebilirsin.'
              : 'Dolabından eşleşen parçayı seç veya yeni kıyafet ekle.'),
        ),
        for (final (item, _) in candidates)
          ListTile(
            key: ValueKey('style-box-owned-item-${item.id}'),
            leading: GarmentPhoto(item: item, images: images, size: 40),
            title: Text(item.name),
            subtitle: Text(item.color),
            onTap: () => Navigator.of(context).pop('item:${item.id}'),
          ),
        ListTile(
          key: const ValueKey('style-box-owned-add'),
          leading: const Icon(Icons.add_circle_outline),
          title: const Text('Yeni kıyafet olarak ekle'),
          onTap: () => Navigator.of(context).pop('add'),
        ),
        ListTile(
          key: const ValueKey('style-box-owned-plain'),
          leading: const Icon(Icons.check),
          title: const Text('Eşleştirmeden işaretle'),
          subtitle: const Text('Bu öneri artık gösterilmez.'),
          onTap: () => Navigator.of(context).pop('plain'),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'add') {
    await addTemplateAsGarment(context,
        controller: controller,
        template: template,
        images: images,
        wardrobeRepository: wardrobeRepository);
    return;
  }
  final itemId = choice.startsWith('item:') ? choice.substring(5) : null;
  await runStyleBoxAction(
    context,
    () => controller.markOwned(template.id, clothingItemId: itemId),
    success: 'Öneri "Zaten sahibim" olarak işaretlendi.',
  );
}

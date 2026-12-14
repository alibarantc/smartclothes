import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/models/retailer.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/models/shopping_search_query.dart';
import 'package:smartclothes/features/shopping/repositories/shopping_repository.dart';
import 'package:smartclothes/features/shopping/services/shopping_budget_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_link_service.dart';
import 'package:smartclothes/features/shopping/presentation/purchase_screen.dart';
import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository_factory.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';

void showShoppingMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String shoppingErrorMessage(Object error) => switch (error) {
      ShoppingValidationException(:final message) => message,
      MoneyFormatException(:final message) => message,
      ShoppingItemNotFoundException() => 'Liste kaydı bulunamadı.',
      StateError(:final message) => message,
      _ => 'İşlem tamamlanamadı. Bağlantını kontrol edip tekrar dene.',
    };

/// Runs an action and shows a Turkish result message.
Future<T?> runShoppingAction<T>(
  BuildContext context,
  Future<T> Function() action, {
  String? success,
}) async {
  try {
    final value = await action();
    if (context.mounted && success != null) {
      showShoppingMessage(context, success);
    }
    return value;
  } catch (error) {
    if (context.mounted) {
      showShoppingMessage(context, shoppingErrorMessage(error));
    }
    return null;
  }
}

/// Asks before leaving the app, opens the retailer in the external browser
/// and offers retry / copy / home page when that fails. Never redirects on
/// its own. Returns whether a page was opened.
Future<bool> openRetailer(
  BuildContext context, {
  required Retailer retailer,
  required ShoppingSearchQuery query,
  ShoppingLinkService linkService = const ShoppingLinkService(),
}) async {
  RetailerLink link;
  try {
    link = linkService.linkFor(retailer, query);
  } on UnsafeLinkException catch (error) {
    showShoppingMessage(context, error.message);
    return false;
  }
  final go = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const ValueKey('retailer-confirm'),
      title: Text('${retailer.displayName} açılsın mı?'),
      content: Text(
        '${link.uri.host} adresine, uygulamanın dışına gideceksin.\n\n'
        '${link.isSearch ? 'Mağazada "${query.text}" aranacak.' : query.isEmpty ? 'Mağazanın ana sayfası açılacak.' : 'Bu mağazada arama bağlantısı doğrulanamadığı için ana sayfası açılacak. Arama metnini kopyalayıp mağazada kendin arayabilirsin.'}\n\n'
        'Ürün, fiyat ve stok bilgisi mağazaya aittir. SmartClothes bu '
        'mağazanın iş ortağı değildir ve senin bilgilerini mağazaya '
        'göndermez.'
        '${link.affiliateDisclosure == null ? '' : '\n\n${link.affiliateDisclosure}'}',
      ),
      actions: [
        if (!link.isSearch && !query.isEmpty)
          TextButton(
            key: const ValueKey('retailer-copy-query'),
            onPressed: () => Clipboard.setData(ClipboardData(text: query.text)),
            child: const Text('Metni kopyala'),
          ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          key: const ValueKey('retailer-confirm-open'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Siteye git'),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return false;
  while (true) {
    if (await linkService.open(link)) return true;
    if (!context.mounted) return false;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey('retailer-open-failed'),
        title: const Text('Bağlantı açılamadı'),
        content: Text('${retailer.displayName} sayfası açılamadı. '
            'İnternet bağlantını veya tarayıcını kontrol edip tekrar '
            'deneyebilirsin.'),
        actions: [
          TextButton(
            key: const ValueKey('retailer-failed-copy'),
            onPressed: () => Navigator.of(dialogContext).pop('copy'),
            child: const Text('Aramayı kopyala'),
          ),
          if (link.isSearch)
            TextButton(
              key: const ValueKey('retailer-failed-home'),
              onPressed: () => Navigator.of(dialogContext).pop('home'),
              child: const Text('Ana sayfayı aç'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Kapat'),
          ),
          FilledButton(
            key: const ValueKey('retailer-failed-retry'),
            onPressed: () => Navigator.of(dialogContext).pop('retry'),
            child: const Text('Tekrar dene'),
          ),
        ],
      ),
    );
    if (!context.mounted) return false;
    switch (choice) {
      case 'retry':
        continue;
      case 'home':
        link = linkService.provider.homeLink(retailer);
        continue;
      case 'copy':
        await Clipboard.setData(ClipboardData(text: query.text));
        if (context.mounted) {
          showShoppingMessage(context, 'Arama metni kopyalandı.');
        }
        return false;
      default:
        return false;
    }
  }
}

/// Values for the garment editor from a purchased list item.
ClothingItem prefillFor(ShoppingListItem item, String ownerId) {
  final template =
      item.templateId == null ? null : clothingTemplatesById[item.templateId!];
  final base = template?.asPrefill(ownerId);
  final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  if (base != null) {
    return base.copyWith(
      name: item.name,
      color: item.preferredColor ?? base.color,
      brand: item.preferredBrand,
    );
  }
  return ClothingItem(
    id: '',
    ownerId: ownerId,
    name: item.name,
    category: item.category ?? ClothingCategory.other,
    color: item.preferredColor ?? '',
    brand: item.preferredBrand,
    createdAt: epoch,
    updatedAt: epoch,
  );
}

/// Opens the normal garment editor (prefilled). Nothing is stored unless
/// the user saves there. The garment ID is fixed per list item, so a retry
/// never creates a second garment.
Future<ClothingItem?> addPurchaseToWardrobe(
  BuildContext context, {
  required ShoppingController controller,
  required ShoppingListItem item,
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
    showShoppingMessage(
        context, 'Kıyafet eklemek için giriş yap veya demo modunu aç.');
    return null;
  }
  ClothingItem? saved;
  final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (_) => ClothingItemEditorScreen(
      ownerId: owner,
      repository: repository!,
      images: store,
      prefill: prefillFor(item, owner),
      newItemId: 'shop-${item.id}',
      onSaved: (garment) => saved = garment,
    ),
  ));
  final garment = saved;
  if (changed != true || garment == null) {
    if (context.mounted && item.status == ShoppingStatus.purchased) {
      showShoppingMessage(context,
          'Satın alma kaydedildi. Kıyafeti daha sonra listeden ekleyebilirsin.');
    }
    return null;
  }
  if (!context.mounted) return null;
  // The garment is saved; linking it is a bonus that can be retried.
  await runShoppingAction(
    context,
    () => controller.garmentAdded(item, garment),
    success: '${garment.name} dolabına eklendi.',
  );
  final wear = WearHistoryController.instance;
  if (wear.ownerId == owner) {
    wear.updateWardrobe(owner, controller.styleBox.wardrobe);
  }
  return garment;
}

/// Confirmation → purchase record → (optionally) the garment editor. The
/// purchase is kept even if adding the garment is cancelled or fails.
Future<ShoppingListItem?> confirmPurchase(
  BuildContext context, {
  required ShoppingController controller,
  required ShoppingListItem item,
  WardrobeImageStore? images,
  WardrobeRepository? wardrobeRepository,
}) async {
  final result = await Navigator.of(context).push<PurchaseResult>(
    MaterialPageRoute(
        builder: (_) => PurchaseScreen(item: item, clock: controller.now)),
  );
  if (result == null || !context.mounted) return null;
  final purchased = await runShoppingAction(
    context,
    () => controller.markPurchased(item.id, result.details),
    // With the editor next, its own result message follows.
    success: result.addToWardrobe ? null : 'Satın alma kaydedildi.',
  );
  if (purchased == null || !context.mounted) return null;
  if (result.addToWardrobe && purchased.linkedClothingItemId == null) {
    await addPurchaseToWardrobe(
      context,
      controller: controller,
      item: purchased,
      images: images,
      wardrobeRepository: wardrobeRepository,
    );
  }
  return purchased;
}

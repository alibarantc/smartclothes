import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/presentation/purchase_screen.dart';
import 'package:smartclothes/features/shopping/presentation/retailer_selection_screen.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_assistant_screen.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_list_screen.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_preferences_screen.dart';
import 'package:smartclothes/features/shopping/repositories/local_shopping_repository.dart';
import 'package:smartclothes/features/shopping/repositories/shopping_repository.dart';
import 'package:smartclothes/features/shopping/services/shopping_link_service.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/presentation/home_style_box_section.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_detail_screen.dart';
import 'package:smartclothes/features/style_box/repositories/local_style_box_repository.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/repositories/local_wear_history_repository.dart';

import '../style_box/style_box_fakes.dart';

class _NoImages implements WardrobeImageStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// Records URLs instead of opening a browser.
class FakeOpener {
  FakeOpener({this.results = const []});

  /// Answers in order; `true` once exhausted.
  final List<bool> results;
  final List<Uri> opened = [];

  Future<bool> call(Uri uri) async {
    opened.add(uri);
    return opened.length <= results.length ? results[opened.length - 1] : true;
  }
}

class _BrokenShoppingRepo extends LocalShoppingRepository {
  _BrokenShoppingRepo(this.broken);

  bool Function() broken;

  @override
  Future<ShoppingData> load(String ownerId, {required String month}) => broken()
      ? Future.error(Exception('offline'))
      : super.load(ownerId, month: month);
}

/// Linking the garment fails once (e.g. offline).
class _LinkFailsOnce extends LocalShoppingRepository {
  _LinkFailsOnce({super.clock});

  bool failed = false;

  @override
  Future<ShoppingListItem> linkGarment(
      String ownerId, String itemId, String clothingItemId) {
    if (!failed) {
      failed = true;
      return Future.error(Exception('offline'));
    }
    return super.linkGarment(ownerId, itemId, clothingItemId);
  }
}

void main() {
  const wardrobeRepo = LocalWardrobeRepository();
  final now = DateTime(2026, 12, 14, 12);
  late StyleBoxController styleBox;
  late ShoppingController shopping;

  StyleBoxController buildStyleBox() => StyleBoxController(
        repositoryResolver: () => LocalStyleBoxRepository(clock: () => now),
        wardrobeResolver: () => wardrobeRepo,
        clock: () => styleNow,
        savedOutfits: SavedOutfitsController(
          repositoryResolver: () => const LocalSavedOutfitRepository(),
          wardrobeResolver: () => wardrobeRepo,
        ),
        weather: WeatherController(),
        wearHistory: WearHistoryController(
          repositoryResolver: () =>
              LocalWearHistoryRepository(clock: () => styleNow),
          wardrobeResolver: () => wardrobeRepo,
          clock: () => styleNow,
        ),
        debounce: Duration.zero,
      );

  ShoppingController buildShopping({LocalShoppingRepository? repo}) =>
      ShoppingController(
        repositoryResolver: () =>
            repo ?? LocalShoppingRepository(clock: () => now),
        styleBox: styleBox,
        clock: () => now,
      );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService();
    styleBox = buildStyleBox();
    shopping = buildShopping();
  });

  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
        for (final i in fullWardrobe()) {
          await wardrobeRepo.saveItem(i);
        }
        await styleBox.initialize('demo');
        await shopping.initialize('demo');
      });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
    }
  }

  Future<void> pump(WidgetTester tester, Widget page,
      {Size size = const Size(800, 2000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Widget selection(FakeOpener opener,
          {String templateId = 'top-white-basic-tee'}) =>
      RetailerSelectionScreen(
        controller: shopping,
        templateId: templateId,
        linkService: ShoppingLinkService(opener: opener.call),
      );

  testWidgets('"Mağazalarda Ara" on the detail screen opens the selection',
      (tester) async {
    await seed(tester);
    final opener = FakeOpener();
    await pump(
        tester,
        StyleBoxDetailScreen(
          controller: styleBox,
          templateId: 'top-white-basic-tee',
          images: _NoImages(),
          wardrobeRepository: wardrobeRepo,
          shoppingController: shopping,
          linkService: ShoppingLinkService(opener: opener.call),
        ));
    await tapKey(tester, 'style-box-detail-shop');
    expect(find.byType(RetailerSelectionScreen), findsOneWidget);
    final field =
        tester.widget<TextField>(find.byKey(const ValueKey('retailer-query')));
    expect(field.controller!.text, 'Beyaz basic tişört');
    expect(find.byKey(const ValueKey('retailer-trendyol')), findsOneWidget);
    expect(find.byKey(const ValueKey('retailer-decathlon')), findsNothing);
    await tapKey(tester, 'retailer-open-trendyol');
    // Nothing opens before the user confirms.
    expect(opener.opened, isEmpty);
    expect(find.byKey(const ValueKey('retailer-confirm')), findsOneWidget);
    expect(find.textContaining('www.trendyol.com'), findsOneWidget);
    await tapKey(tester, 'retailer-confirm-open');
    expect(opener.opened.single.toString(),
        'https://www.trendyol.com/sr?q=Beyaz+basic+ti%C5%9F%C3%B6rt');
  });

  testWidgets('the search text can be edited; cancel opens nothing',
      (tester) async {
    await seed(tester);
    final opener = FakeOpener();
    await pump(tester, selection(opener));
    await tester.enterText(find.byKey(const ValueKey('retailer-query')),
        '  beyaz  oversize tişört ');
    await tester.pump();
    await tapKey(tester, 'retailer-open-hm');
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(opener.opened, isEmpty);
    await tapKey(tester, 'retailer-open-hm');
    await tapKey(tester, 'retailer-confirm-open');
    expect(opener.opened.single.queryParameters['q'], 'beyaz oversize tişört');
    expect(opener.opened.single.host, 'www2.hm.com');
  });

  testWidgets('unverified retailers open the home page and offer copying',
      (tester) async {
    await seed(tester);
    final opener = FakeOpener();
    await pump(tester, selection(opener));
    expect(find.text('Mağazayı Aç'), findsWidgets);
    await tapKey(tester, 'retailer-open-mavi');
    expect(find.byKey(const ValueKey('retailer-copy-query')), findsOneWidget);
    await tapKey(tester, 'retailer-confirm-open');
    expect(opener.opened.single.toString(), 'https://www.mavi.com/');
  });

  testWidgets('a failing link offers retry, copy and the home page',
      (tester) async {
    await seed(tester);
    final opener = FakeOpener(results: [false, false, true]);
    await pump(tester, selection(opener));
    await tapKey(tester, 'retailer-open-koton');
    await tapKey(tester, 'retailer-confirm-open');
    expect(find.byKey(const ValueKey('retailer-open-failed')), findsOneWidget);
    expect(find.text('Bağlantı açılamadı'), findsOneWidget);
    await tapKey(tester, 'retailer-failed-retry');
    expect(opener.opened, hasLength(2));
    await tapKey(tester, 'retailer-failed-home');
    expect(opener.opened.last.toString(), 'https://www.koton.com/');
    expect(find.byKey(const ValueKey('retailer-open-failed')), findsNothing);
  });

  testWidgets('favourite retailers are saved and listed first', (tester) async {
    await seed(tester);
    await pump(tester, selection(FakeOpener()));
    await tapKey(tester, 'retailer-favourite-koton');
    await settle(tester);
    expect(shopping.preferences.preferredRetailerIds, ['koton']);
    final cards = tester
        .widgetList<Card>(find.byWidgetPredicate((w) =>
            w is Card &&
            (w.key as ValueKey?)?.value.toString().startsWith('retailer-') ==
                true))
        .map((c) => (c.key! as ValueKey).value)
        .toList();
    expect(cards.first, 'retailer-koton');
  });

  testWidgets('manual add shows up in the list with its target price',
      (tester) async {
    await seed(tester);
    await pump(tester, ShoppingListScreen(controller: shopping));
    expect(find.byKey(const ValueKey('shopping-active-empty')), findsOneWidget);
    await tapKey(tester, 'shopping-add-manual');
    await tester.enterText(
        find.byKey(const ValueKey('shopping-item-name')), 'Yağmur botu');
    await tester.enterText(
        find.byKey(const ValueKey('shopping-item-price')), '1.250,50');
    await tapKey(tester, 'shopping-item-save');
    await settle(tester);
    expect(find.text('Yağmur botu'), findsOneWidget);
    expect(find.textContaining('Hedef fiyat: 1.250,50 TL'), findsOneWidget);
    expect(
        find.text('1 ürün için toplam 1.250,50 TL planlandı.'), findsOneWidget);
    final item = shopping.items.single;
    expect(item.isManual, isTrue);
    expect(item.targetPriceMinor, 125050);
  });

  testWidgets('invalid amounts are explained in Turkish', (tester) async {
    await seed(tester);
    await pump(tester, ShoppingListScreen(controller: shopping));
    await tapKey(tester, 'shopping-add-manual');
    await tester.enterText(
        find.byKey(const ValueKey('shopping-item-name')), 'Bere');
    await tester.enterText(
        find.byKey(const ValueKey('shopping-item-price')), '-50');
    await tapKey(tester, 'shopping-item-save');
    expect(find.text('Tutar negatif olamaz.'), findsOneWidget);
    expect(shopping.items, isEmpty);
  });

  testWidgets('budget can be set; over-budget is only a warning',
      (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await shopping.addManual(name: 'Mont', targetPriceMinor: 300000);
    });
    await pump(
        tester, ShoppingAssistantScreen(controller: shopping, ownerId: 'demo'));
    await settle(tester);
    expect(find.byKey(const ValueKey('shopping-over-budget')), findsNothing);
    await tapKey(tester, 'shopping-budget-edit');
    await tester.enterText(
        find.byKey(const ValueKey('shopping-budget-field')), '2.000');
    await tapKey(tester, 'shopping-budget-save');
    await settle(tester);
    expect(find.text('Bütçe: 2.000 TL'), findsOneWidget);
    expect(find.byKey(const ValueKey('shopping-over-budget')), findsOneWidget);
    expect(find.textContaining('1.000 TL aşıyor'), findsOneWidget);
    // The item is still on the list.
    expect(shopping.activeItems, hasLength(1));
  });

  testWidgets('purchase → editor prefilled → garment linked once',
      (tester) async {
    await seed(tester);
    await tester.runAsync(() => shopping.addTemplate('top-polo'));
    await pump(
        tester,
        ShoppingListScreen(
          controller: shopping,
          images: _NoImages(),
          wardrobeRepository: wardrobeRepo,
        ));
    await tapKey(tester, 'shopping-menu-top-polo');
    await tester.tap(find.byKey(const ValueKey('shopping-menu-purchase')));
    await tester.pumpAndSettle();
    expect(find.byType(PurchaseScreen), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('purchase-price')), '799,90');
    await tapKey(tester, 'purchase-save');
    await settle(tester);
    // The garment editor opens prefilled; nothing is stored yet.
    expect(find.byType(ClothingItemEditorScreen), findsOneWidget);
    final name = tester
        .widget<TextFormField>(find.byKey(const ValueKey('garment-name')));
    expect(name.controller!.text, isNotEmpty);
    var stored = await tester.runAsync(() => wardrobeRepo.listItems('demo'));
    expect(stored!.length, fullWardrobe().length);
    expect(shopping.itemById('top-polo')!.status, ShoppingStatus.purchased);
    expect(shopping.summary.spentMinor, 79990);
    final save = find.byKey(const ValueKey('save-garment'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await settle(tester);
    stored = await tester.runAsync(() => wardrobeRepo.listItems('demo'));
    expect(stored!.where((g) => g.id == 'shop-top-polo'), hasLength(1));
    expect(
        shopping.itemById('top-polo')!.linkedClothingItemId, 'shop-top-polo');
    // Stil Kutusu treats the suggestion as fulfilled.
    expect(styleBox.userData.feedback['top-polo']?.linkedClothingItemId,
        'shop-top-polo');
  });

  testWidgets('cancelling the editor keeps the purchase without a garment',
      (tester) async {
    await seed(tester);
    await tester.runAsync(() => shopping.addTemplate('acc-belt'));
    await pump(
        tester,
        ShoppingListScreen(
          controller: shopping,
          images: _NoImages(),
          wardrobeRepository: wardrobeRepo,
        ));
    await tapKey(tester, 'shopping-menu-acc-belt');
    await tester.tap(find.byKey(const ValueKey('shopping-menu-purchase')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'purchase-save');
    await settle(tester);
    expect(find.byType(ClothingItemEditorScreen), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    final item = shopping.itemById('acc-belt')!;
    expect(item.status, ShoppingStatus.purchased);
    expect(item.linkedClothingItemId, isNull);
    final stored = await tester.runAsync(() => wardrobeRepo.listItems('demo'));
    expect(stored!.length, fullWardrobe().length);
    await tapKey(tester, 'shopping-tab-purchased');
    expect(find.textContaining('Henüz gardıroba eklenmedi'), findsOneWidget);
  });

  testWidgets('a retried "Gardırobuma ekle" never duplicates the garment',
      (tester) async {
    shopping = buildShopping(repo: _LinkFailsOnce(clock: () => now));
    await seed(tester);
    await tester.runAsync(() async {
      await shopping.addTemplate('acc-scarf');
      await shopping.markPurchased(
          'acc-scarf', PurchaseDetails(purchasedAt: now));
    });
    await pump(
        tester,
        ShoppingListScreen(
          controller: shopping,
          images: _NoImages(),
          wardrobeRepository: wardrobeRepo,
          initialTab: 1,
        ));
    for (var attempt = 0; attempt < 2; attempt++) {
      await tapKey(tester, 'shopping-menu-acc-scarf');
      await tester
          .tap(find.byKey(const ValueKey('shopping-menu-add-wardrobe')));
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(
              tester.element(find.byType(ClothingItemEditorScreen)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('save-garment'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await settle(tester);
    }
    final stored = await tester.runAsync(() => wardrobeRepo.listItems('demo'));
    expect(stored!.where((g) => g.id == 'shop-acc-scarf'), hasLength(1));
    expect(stored.length, fullWardrobe().length + 1);
    expect(
        shopping.itemById('acc-scarf')!.linkedClothingItemId, 'shop-acc-scarf');
  });

  testWidgets('preferences are optional and saved', (tester) async {
    await seed(tester);
    await pump(tester, ShoppingPreferencesScreen(controller: shopping));
    await tapKey(tester, 'prefs-retailer-trendyol');
    await tester.enterText(find.byKey(const ValueKey('prefs-shoe-size')), '42');
    await tester.enterText(
        find.byKey(const ValueKey('prefs-monthly-budget')), '3.000');
    await tapKey(tester, 'prefs-save');
    await settle(tester);
    expect(shopping.preferences.preferredRetailerIds, ['trendyol']);
    expect(shopping.preferences.shoeSize, '42');
    expect(shopping.preferences.monthlyBudgetMinor, 300000);
    expect(shopping.summary.limitMinor, 300000);
  });

  testWidgets('assistant: sections without setup; favourites as shortcuts',
      (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await shopping.addTemplate('top-polo');
      await shopping.savePreferences(
          shopping.preferences.copyWith(preferredRetailerIds: ['hm']));
    });
    final opener = FakeOpener();
    await pump(
        tester,
        ShoppingAssistantScreen(
          controller: shopping,
          ownerId: 'demo',
          linkService: ShoppingLinkService(opener: opener.call),
        ));
    await settle(tester);
    for (final key in [
      'shopping-budget-card',
      'shopping-top-needs',
      'shopping-list-summary',
      'shopping-favourite-retailers',
      'shopping-recent-purchases',
      'shopping-use-first',
    ]) {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    expect(find.text('1 aktif ürün'), findsOneWidget);
    await tapKey(tester, 'shopping-shortcut-hm');
    await tapKey(tester, 'retailer-confirm-open');
    expect(opener.opened.single.toString(), 'https://www2.hm.com/tr_tr/');
    await tapKey(tester, 'shopping-see-all');
    expect(find.byType(ShoppingListScreen), findsOneWidget);
  });

  testWidgets('assistant: loading, error and retry', (tester) async {
    var broken = true;
    shopping = buildShopping(repo: _BrokenShoppingRepo(() => broken));
    await tester.runAsync(() => styleBox.initialize('demo'));
    await pump(
        tester, ShoppingAssistantScreen(controller: shopping, ownerId: 'demo'));
    await settle(tester);
    expect(
        find.byKey(const ValueKey('shopping-assistant-error')), findsOneWidget);
    broken = false;
    await tapKey(tester, 'shopping-assistant-retry');
    await settle(tester);
    expect(find.byKey(const ValueKey('shopping-assistant')), findsOneWidget);
  });

  testWidgets('assistant without an account explains why', (tester) async {
    await pump(tester, ShoppingAssistantScreen(controller: shopping));
    await settle(tester);
    expect(find.byKey(const ValueKey('shopping-unavailable')), findsOneWidget);
  });

  testWidgets('home Stil Kutusu card adds real shopping lines', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await shopping.addManual(name: 'Bere', targetPriceMinor: 20000);
      await shopping.addManual(name: 'Mont');
      await shopping.setMonthlyBudget(100000);
    });
    await pump(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: HomeStyleBoxSection(
              controller: styleBox,
              shoppingController: shopping,
              ownerId: 'demo',
            ),
          ),
        ));
    await settle(tester);
    expect(find.text('İstek listende 2 parça var.'), findsOneWidget);
    expect(find.text('1 ürün belirlediğin bütçeye uygun.'), findsOneWidget);
    expect(find.text('Stil Kutusu'), findsOneWidget);
  });

  testWidgets('screens fit a 320 pt wide phone', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await shopping.addTemplate('outer-raincoat');
      await shopping.addManual(
          name: 'Çok uzun isimli lacivert su geçirmez yağmur botu',
          targetPriceMinor: 123456789);
    });
    const small = Size(320, 640);
    await pump(
        tester, ShoppingAssistantScreen(controller: shopping, ownerId: 'demo'),
        size: small);
    await settle(tester);
    expect(tester.takeException(), isNull);
    await pump(tester, ShoppingListScreen(controller: shopping), size: small);
    expect(tester.takeException(), isNull);
    await pump(tester, selection(FakeOpener(), templateId: 'outer-raincoat'),
        size: small);
    expect(tester.takeException(), isNull);
    await pump(tester, ShoppingPreferencesScreen(controller: shopping),
        size: small);
    expect(tester.takeException(), isNull);
    await pump(tester, PurchaseScreen(item: shopping.items.first), size: small);
    expect(tester.takeException(), isNull);
  });
}

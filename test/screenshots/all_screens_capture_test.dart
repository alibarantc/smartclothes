// Captures PNG screenshots of every screen (for the final project report).
// Skipped unless SHOT_DIR is given:
//
//   python3 tool/screenshots/make_garment_images.py /tmp/shots/garments
//   flutter test test/screenshots --dart-define=SHOT_DIR=/tmp/shots \
//     --dart-define=SHOT_TAG=after
//
// App Store sizes (logical size × pixel ratio, with iPhone safe areas):
//
//   --dart-define=SHOT_W=402 --dart-define=SHOT_H=874 --dart-define=SHOT_RATIO=3 \
//   --dart-define=SHOT_IPHONE=true          → 1206 × 2622 (medium display)
//   --dart-define=SHOT_W=440 --dart-define=SHOT_H=956 --dart-define=SHOT_RATIO=3 \
//   --dart-define=SHOT_IPHONE=true          → 1320 × 2868 (large display)
//
// Not a regression test; it only renders screens for review.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/core/navigation/main_navigation_screen.dart';
import 'package:smartclothes/core/theme/app_theme.dart';
import 'package:smartclothes/core/theme/app_typography.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/onboarding/services/preferences_store.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_screen.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/weather/repositories/weather_repository.dart';
import 'package:smartclothes/features/weather/services/weather_location_store.dart';

import 'package:smartclothes/features/welcome/presentation/welcome_screen.dart';
import 'package:smartclothes/features/auth/presentation/login_screen.dart';
import 'package:smartclothes/features/auth/presentation/register_screen.dart';
import 'package:smartclothes/features/auth/presentation/forgot_password_screen.dart';
import 'package:smartclothes/features/onboarding/presentation/onboarding_screen.dart';
import 'package:smartclothes/features/style_catalog/presentation/reference_outfit_gallery_screen.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/presentation/saved_outfit_detail_screen.dart';
import 'package:smartclothes/features/saved_outfits/presentation/create_outfit_screen.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/presentation/wear_history_screen.dart';
import 'package:smartclothes/features/wear_history/presentation/wear_entry_detail_screen.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/notifications/presentation/notification_settings_screen.dart';
import 'package:smartclothes/features/account/presentation/delete_account_screen.dart';
import 'package:smartclothes/features/notifications/controllers/notification_controller.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_detail_screen.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_wishlist_screen.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_assistant_screen.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_list_screen.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_item_form_screen.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_preferences_screen.dart';
import 'package:smartclothes/features/shopping/presentation/retailer_selection_screen.dart';
import 'package:smartclothes/features/shopping/presentation/purchase_screen.dart';
import 'package:smartclothes/features/weather/presentation/city_search_sheet.dart';
import 'package:smartclothes/features/shopping/repositories/local_shopping_repository.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';

import '../features/weather/weather_fakes.dart';

const shotDir = String.fromEnvironment('SHOT_DIR');
const shotTag = String.fromEnvironment('SHOT_TAG', defaultValue: 'shot');
const darkTheme = bool.fromEnvironment('SHOT_DARK');
const shotWidth = int.fromEnvironment('SHOT_W', defaultValue: 390);
const shotHeight = int.fromEnvironment('SHOT_H', defaultValue: 844);
const shotRatio = int.fromEnvironment('SHOT_RATIO', defaultValue: 2);
// Dynamic Island status bar and home indicator areas.
const iphoneInsets = bool.fromEnvironment('SHOT_IPHONE');

final _now = DateTime.now();

ClothingItem _g(String id, String name, ClothingCategory category, String color,
        {Set<ClothingSeason> seasons = const {
          ClothingSeason.autumn,
          ClothingSeason.winter,
          ClothingSeason.spring
        },
        LaundryStatus laundry = LaundryStatus.clean,
        ClothingSubtype? subtype,
        int? warmth,
        bool favorite = false}) =>
    ClothingItem(
      id: id,
      ownerId: 'demo',
      name: name,
      category: category,
      color: color,
      seasons: seasons,
      occasions: const {ClothingOccasion.everyday},
      laundryStatus: laundry,
      subtype: subtype,
      warmthLevel: warmth,
      isFavorite: favorite,
      photoPath: LocalWardrobeImageStore.photoPath('demo', id),
      createdAt: DateTime.utc(2026, 9, 1),
      updatedAt: DateTime.utc(2026, 9, 1),
    );

final _garments = <(ClothingItem, String)>[
  (
    _g('tee-white', 'Beyaz basic tişört', ClothingCategory.tops, 'beyaz',
        subtype: ClothingSubtype.tshirt, warmth: 1),
    'tee-white'
  ),
  (
    _g('tee-black', 'Siyah tişört', ClothingCategory.tops, 'siyah',
        subtype: ClothingSubtype.tshirt,
        laundry: LaundryStatus.dirty,
        warmth: 1),
    'tee-black'
  ),
  (
    _g('shirt-blue', 'Açık mavi gömlek', ClothingCategory.tops, 'mavi',
        subtype: ClothingSubtype.shirt, warmth: 2, favorite: true),
    'shirt-blue'
  ),
  (
    _g('sweater', 'Haki triko kazak', ClothingCategory.tops, 'yeşil',
        subtype: ClothingSubtype.sweater, warmth: 4),
    'sweater-green'
  ),
  (
    _g('jeans', 'Koyu mavi jean', ClothingCategory.bottoms, 'mavi', warmth: 2),
    'jeans'
  ),
  (
    _g('chino', 'Bej chino pantolon', ClothingCategory.bottoms, 'bej',
        laundry: LaundryStatus.dirty, warmth: 2),
    'chino'
  ),
  (
    _g('coat', 'Kahverengi yün kaban', ClothingCategory.outerwear, 'kahverengi',
        subtype: ClothingSubtype.coat, warmth: 5),
    'coat'
  ),
  (
    _g('sneaker', 'Beyaz sneaker', ClothingCategory.shoes, 'beyaz',
        subtype: ClothingSubtype.sneakers, warmth: 2),
    'sneaker'
  ),
  (
    _g('boots', 'Kahverengi bot', ClothingCategory.shoes, 'kahverengi',
        subtype: ClothingSubtype.boots, warmth: 4),
    'boots'
  ),
];

Future<void> _loadFonts() async {
  const base = '/opt/flutter/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String name) async =>
      ByteData.sublistView(await File('$base/$name').readAsBytes());
  final roboto = FontLoader('Roboto')
    ..addFont(read('Roboto-Regular.ttf'))
    ..addFont(read('Roboto-Medium.ttf'))
    ..addFont(read('Roboto-Bold.ttf'));
  await roboto.load();

  final icons = FontLoader('MaterialIcons')
    ..addFont(read('MaterialIcons-Regular.otf'));
  await icons.load();

  final emoji = FontLoader('NotoColorEmoji')
    ..addFont(Future.value(ByteData.sublistView(
        File('/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf')
            .readAsBytesSync())));
  await emoji.load();
}

ThemeData _theme() {
  AppTypography.fontFamily = 'Roboto';
  final base = darkTheme ? AppTheme.dark : AppTheme.light;
  return base.copyWith(
    textTheme: base.textTheme.apply(
        fontFamily: 'Roboto', fontFamilyFallback: const ['NotoColorEmoji']),
    primaryTextTheme: base.primaryTextTheme.apply(
        fontFamily: 'Roboto', fontFamilyFallback: const ['NotoColorEmoji']),
  );
}

void main() {
  final enabled = shotDir.isNotEmpty;
  final docs = Directory('$shotDir/docs');

  setUpAll(() async {
    if (!enabled) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => docs.path);
  });

  Future<void> seed() async {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService()..enterDemoMode();
    if (docs.existsSync()) docs.deleteSync(recursive: true);
    for (final (item, image) in _garments) {
      final file = File('${docs.path}/smartclothes/wardrobe/demo/'
          '${item.id}/photo');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(
          File('$shotDir/garments/$image.png').readAsBytesSync());
      await const LocalWardrobeRepository().saveItem(item);
    }
    await const PreferencesStore().save(
        'demo',
        const UserPreferences(
          styles: {ClothingStyle.minimal, ClothingStyle.casual},
          budget: ShoppingBudget.medium,
          isComplete: true,
        ));
    final at = DateTime.utc(2026, 11, 20);
    await const LocalSavedOutfitRepository().createOutfit(SavedOutfit(
      id: 'o1',
      ownerId: 'demo',
      name: 'Hafta sonu kahvesi',
      clothingItemIds: const ['shirt-blue', 'jeans', 'sneaker'],
      isFavorite: true,
      createdAt: at,
      updatedAt: at,
    ));
    const shopRepo = LocalShoppingRepository();
    final month = '${_now.year}-${_now.month.toString().padLeft(2, '0')}';
    await shopRepo.setMonthlyBudget('demo', month, 300000);
    var n = 0;
    for (final (name, cat, color, price) in [
      ('Siyah deri bot', ClothingCategory.shoes, 'siyah', 150000),
      ('Gri kapüşonlu sweatshirt', ClothingCategory.tops, 'gri', 60000),
      ('Lacivert blazer ceket', ClothingCategory.outerwear, 'lacivert', 220000),
    ]) {
      n++;
      await shopRepo.addManualItem(ShoppingListItem(
        id: 'manual-shop00$n',
        ownerId: 'demo',
        name: name,
        category: cat,
        preferredColor: color,
        targetPriceMinor: price,
        createdAt: _now.toUtc(),
        updatedAt: _now.toUtc(),
      ));
    }
    await const WeatherLocationStore().saveManual('demo', izmir);
    WeatherController.instance = WeatherController(
      repository: WeatherRepository(
        service: FakeWeatherService(
            weather:
                sampleWeather(temperature: 9, apparent: 7, fetchedAt: _now)),
      ),
    );
  }

  final boundary = GlobalKey();

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    await settle(tester);
    // Tests draw shadows as solid outlines; use real shadows for the shot
    // and restore the flag (the test framework checks it).
    debugDisableShadows = false;
    tester.binding.renderView.markNeedsPaint();
    await tester.pump();
    await tester.runAsync(() async {
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: shotRatio.toDouble());
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File('$shotDir/$shotTag-$name.png');
      out.writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
    tester.binding.renderView.markNeedsPaint();
    await tester.pump();
  }

  Future<void> pumpApp(WidgetTester tester, Widget home) async {
    tester.view.physicalSize =
        Size(shotWidth.toDouble(), shotHeight.toDouble());
    tester.view.devicePixelRatio = 1;
    if (iphoneInsets) {
      tester.view.padding = const FakeViewPadding(top: 62, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(top: 62, bottom: 34);
    }
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _theme(),
        home: home,
      ),
    ));
  }

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text(label)));
    await settle(tester);
  }

  final failures = <String>[];
  NavigatorState nav(WidgetTester t) =>
      t.state<NavigatorState>(find.byType(Navigator).first);

  Future<void> shot(WidgetTester tester, String name, Widget page) async {
    try {
      nav(tester).push(MaterialPageRoute<void>(builder: (_) => page));
      await settle(tester);
      await capture(tester, name);
    } catch (e) {
      failures.add('$name: $e');
    }
    nav(tester).popUntil((r) => r.isFirst);
    await settle(tester);
  }

  Future<void> scrollDown(WidgetTester tester, double dy) async {
    await tester.drag(
        find.byType(Scrollable).hitTestable().first, Offset(0, -dy));
    await settle(tester);
  }

  Future<void> safe(String name, Future<void> Function() body) async {
    try {
      await body();
    } catch (e) {
      failures.add('$name: $e');
    }
  }

  testWidgets('all screens', (tester) async {
    await tester.runAsync(seed);
    await pumpApp(tester, const MainNavigationScreen(ownerId: 'demo'));
    await settle(tester);

    // Seed wear history and shopping data through the live controllers.
    final byId = {for (final (g, _) in _garments) g.id: g};
    await tester.runAsync(() async {
      final wear = WearHistoryController.instance;
      await wear.initialize('demo');
      await wear.recordWear(
        draft: WearDraft(
          items: [byId['shirt-blue']!, byId['jeans']!, byId['sneaker']!],
          outfitName: 'Hafta sonu kahvesi',
          source: WearSource.saved,
          outfitId: 'o1',
        ),
        entryId: 'w1',
        day: _now.subtract(const Duration(days: 2)),
      );
      await wear.recordWear(
        draft: WearDraft(
          items: [
            byId['sweater']!,
            byId['jeans']!,
            byId['boots']!,
            byId['coat']!
          ],
          outfitName: 'Soğuk gün kombini',
          source: WearSource.recommended,
        ),
        entryId: 'w2',
        day: _now.subtract(const Duration(days: 1)),
      );
    });
    await settle(tester);

    // Main tabs.
    await capture(tester, '07-ana-sayfa');
    await safe('home scroll', () async {
      await scrollDown(tester, 600);
      await capture(tester, '07b-ana-sayfa-alt');
      await scrollDown(tester, 600);
      await capture(tester, '07c-ana-sayfa-istatistik');
    });
    await tab(tester, 'Dolabım');
    await capture(tester, '08-gardirop');
    await safe('dirty filter', () async {
      await tester.tap(find.text('Kirli').first);
      await settle(tester);
      await capture(tester, '08b-kirli-filtresi');
      await tester.tap(find.text('Kirli').first);
      await settle(tester);
    });
    await tab(tester, 'Kombinler');
    await capture(tester, '10-kombin-onerileri');
    await safe('wear sheet', () async {
      await tester.tap(find.text('Bugün Giydim').first);
      await settle(tester);
      await capture(tester, '10b-bugun-giydim');
      nav(tester).pop();
      await settle(tester);
    });
    await safe('save sheet', () async {
      await tester.tap(find.byIcon(Icons.bookmark_border).first);
      await settle(tester);
      await capture(tester, '10c-kombin-kaydet');
      nav(tester).pop();
      await settle(tester);
    });
    await safe('saved tabs', () async {
      await tester.tap(find.byKey(const ValueKey('outfits-tab-saved')));
      await settle(tester);
      await capture(tester, '11-kaydedilen-kombinler');
      await tester.tap(find.byKey(const ValueKey('outfits-tab-favorites')));
      await settle(tester);
      await capture(tester, '11b-favori-kombinler');
      await tester.tap(find.byKey(const ValueKey('outfits-tab-suggestions')));
      await settle(tester);
    });
    await tab(tester, 'Profil');
    await capture(tester, '18-profil');
    await safe('profile scroll', () async {
      await scrollDown(tester, 700);
      await capture(tester, '18b-profil-ayarlar');
    });
    await tab(tester, 'Ana Sayfa');

    // Entry flow.
    await shot(tester, '01-karsilama', const WelcomeScreen());
    final demoAuth = AuthService.instance;
    AuthService.instance = _ConfiguredAuth();
    await shot(tester, '02-giris', const LoginScreen());
    await shot(tester, '03-kayit', const RegisterScreen());
    await shot(tester, '04-sifremi-unuttum', const ForgotPasswordScreen());
    AuthService.instance = demoAuth;
    await shot(
        tester, '05-stil-tercihleri', OnboardingScreen(onSubmit: (_) async {}));
    await shot(
        tester,
        '06-stil-katalogu',
        ReferenceOutfitGalleryScreen(
            onSave: (_) async {}, initialSelection: const {}));

    // Wardrobe.
    await shot(
        tester,
        '09-kiyafet-duzenleme',
        ClothingItemEditorScreen(
          ownerId: 'demo',
          repository: const LocalWardrobeRepository(),
          images: const LocalWardrobeImageStore(),
          existing: byId['shirt-blue'],
        ));
    await safe('editor usage', () async {
      nav(tester).push(MaterialPageRoute<void>(
          builder: (_) => ClothingItemEditorScreen(
                ownerId: 'demo',
                repository: const LocalWardrobeRepository(),
                images: const LocalWardrobeImageStore(),
                existing: byId['jeans'],
              )));
      await settle(tester);
      await scrollDown(tester, 2000);
      await capture(tester, '09c-kiyafet-kullanim');
    });
    nav(tester).popUntil((r) => r.isFirst);
    await settle(tester);
    await shot(
        tester,
        '09b-yeni-kiyafet',
        const ClothingItemEditorScreen(
          ownerId: 'demo',
          repository: LocalWardrobeRepository(),
          images: LocalWardrobeImageStore(),
        ));

    // Outfits.
    final saved = SavedOutfitsController.instance;
    await shot(tester, '12-kombin-detayi',
        SavedOutfitDetailScreen(controller: saved, outfitId: 'o1'));
    await shot(
        tester, '13-kombin-olustur', CreateOutfitScreen(controller: saved));

    // Wear history.
    final wear = WearHistoryController.instance;
    await shot(tester, '14-kullanim-gecmisi', const WearHistoryScreen());
    await shot(tester, '15-kullanim-takvimi',
        const WearHistoryScreen(initialCalendar: true));
    if (wear.recentEntries.isNotEmpty) {
      await shot(
          tester,
          '16-giyim-detayi',
          WearEntryDetailScreen(
              controller: wear, entry: wear.recentEntries.first));
    } else {
      failures.add('no wear entries');
    }

    // Style box.
    final box = StyleBoxController.instance;
    await shot(tester, '20-stil-kutusu', const StyleBoxScreen(ownerId: 'demo'));
    await tester.runAsync(() => box.initialize('demo'));
    await settle(tester);
    final top = box.result?.top ?? const [];
    if (top.isNotEmpty) {
      await shot(
          tester,
          '21-stil-kutusu-detay',
          StyleBoxDetailScreen(
              controller: box, templateId: top.first.template.id));
    } else {
      failures.add('no style box result');
    }
    await tester.runAsync(() async {
      for (final r in top.take(3)) {
        await box.addToWishlist(r.template.id);
      }
    });
    await shot(
        tester, '22-istek-listesi', StyleBoxWishlistScreen(controller: box));

    // Shopping.
    final shop = ShoppingController.instance;
    await shot(tester, '23-alisveris-asistani',
        const ShoppingAssistantScreen(ownerId: 'demo'));
    await shot(
        tester, '24-alisveris-listesi', ShoppingListScreen(controller: shop));
    await shot(
        tester, '25-urun-ekle', ShoppingItemFormScreen(controller: shop));
    await shot(tester, '26-alisveris-tercihleri',
        ShoppingPreferencesScreen(controller: shop));
    if (shop.items.isNotEmpty) {
      await shot(
          tester,
          '27-magaza-secimi',
          RetailerSelectionScreen(
              controller: shop, itemId: shop.items.first.id));
      await shot(
          tester, '28-satin-aldim', PurchaseScreen(item: shop.items.first));
    } else {
      failures.add('no shopping items');
    }

    // Settings.
    await tester
        .runAsync(() => NotificationController.instance.setSession('demo'));
    await settle(tester);
    await shot(
        tester, '19-bildirim-ayarlari', const NotificationSettingsScreen());
    await shot(tester, '29-hesabi-sil', const DeleteAccountScreen());

    // City search sheet.
    try {
      final ctx = tester.element(find.byType(MainNavigationScreen));
      showCitySearchSheet(ctx,
          geocoding: FakeGeocodingService(results: {
            'iz': const [izmir, istanbul]
          }));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'iz');
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 600)));
      await settle(tester);
      await capture(tester, '17-sehir-secimi');
    } catch (e) {
      failures.add('city: $e');
    }

    // ignore: avoid_print
    print('FAILURES:\n${failures.join('\n')}');
  }, skip: !enabled);
}

class _ConfiguredAuth extends AuthService {
  @override
  bool get isFirebaseAvailable => true;
}

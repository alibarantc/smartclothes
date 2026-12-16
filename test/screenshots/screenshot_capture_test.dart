// Captures PNG screenshots of the main screens with seeded demo data.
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
import 'package:smartclothes/features/product_offers/models/product_offer.dart';
import 'package:smartclothes/features/product_offers/presentation/product_offers_section.dart';
import 'package:smartclothes/features/product_offers/repositories/product_offer_repository.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/shopping/data/retailer_catalog.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_screen.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/weather/repositories/weather_repository.dart';
import 'package:smartclothes/features/weather/services/weather_location_store.dart';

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
}

ThemeData _theme() {
  AppTypography.fontFamily = 'Roboto';
  final base = darkTheme ? AppTheme.dark : AppTheme.light;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: 'Roboto'),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Roboto'),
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

  testWidgets('main screens', (tester) async {
    await tester.runAsync(seed);
    await pumpApp(tester, const MainNavigationScreen(ownerId: 'demo'));
    await capture(tester, '1-home');
    await tab(tester, 'Dolabım');
    await capture(tester, '2-wardrobe');
    await tab(tester, 'Kombinler');
    await capture(tester, '3-outfits');
  }, skip: !enabled);

  testWidgets('style box', (tester) async {
    await tester.runAsync(seed);
    await pumpApp(tester, const StyleBoxScreen(ownerId: 'demo'));
    await capture(tester, '4-style-box');
  }, skip: !enabled);

  testWidgets('recommendation flow', (tester) async {
    await tester.runAsync(seed);
    await pumpApp(tester, const StyleBoxScreen(ownerId: 'demo'));
    await settle(tester);
    await tester.tap(find.text('Detayları Gör').first);
    await settle(tester);
    await capture(tester, '5-recommendation-detail');
    final shop = find.byKey(const ValueKey('style-box-detail-shop'));
    await tester.scrollUntilVisible(shop, 300,
        scrollable: find
            .descendant(
                of: find.byKey(const ValueKey('style-box-detail')),
                matching: find.byType(Scrollable))
            .first);
    await tester.pumpAndSettle();
    await capture(tester, '6-recommendation-actions');
    await tester.tap(shop);
    await settle(tester);
    await capture(tester, '7-retailers');
  }, skip: !enabled);

  // Preview of "Bu parçayı bul" with fictional products (no real brand,
  // product or price; drawings from tool/screenshots).
  testWidgets('product offers', (tester) async {
    final offers = [
      for (final (i, store, price) in [
        (1, 'trendyol', 129990),
        (2, 'hepsiburada', 184900),
        (3, 'lc-waikiki', 99999),
        (4, 'defacto', 89990),
        (5, 'koton', 149990),
      ])
        ProductOffer(
          id: 'p$i',
          templateId: 'shoe-black-boots',
          retailer: retailersById[store]!,
          brand: 'Örnek Marka $i',
          title: 'Örnek siyah bot $i',
          productUrl: Uri.https(retailersById[store]!.officialDomain, '/'),
          rank: i,
          priceMinor: price,
          priceCheckedAt: _now,
        ),
    ];
    ProductOfferRepositoryFactory.debugOverride = () => _Offers(offers);
    ProductOffersSection.debugImageBuilder = (_, __) =>
        Image.file(File('$shotDir/garments/boots.png'), fit: BoxFit.cover);
    addTearDown(() {
      ProductOfferRepositoryFactory.debugOverride = null;
      ProductOffersSection.debugImageBuilder = null;
    });
    await tester.runAsync(seed);
    await pumpApp(tester, const StyleBoxScreen(ownerId: 'demo'));
    await settle(tester);
    await tester.tap(find.text('Detayları Gör').first);
    await settle(tester);
    final section = find.byKey(const ValueKey('product-offers'));
    await tester.scrollUntilVisible(section, 300,
        scrollable: find
            .descendant(
                of: find.byKey(const ValueKey('style-box-detail')),
                matching: find.byType(Scrollable))
            .first);
    await tester.drag(
        find
            .descendant(
                of: find.byKey(const ValueKey('style-box-detail')),
                matching: find.byType(Scrollable))
            .first,
        const Offset(0, -260));
    await settle(tester);
    await capture(tester, '8-product-offers');
  }, skip: !enabled);
}

class _Offers implements ProductOfferRepository {
  _Offers(this.offers);
  final List<ProductOffer> offers;
  @override
  Future<List<ProductOffer>> offersFor(String templateId) async =>
      offers.where((o) => o.templateId == templateId).toList();
}

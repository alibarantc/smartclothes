// Commit #22 — MVP release candidate: the core journey through the real app
// root (SmartClothesApp → AuthGate), in demo mode, with only the platform
// channels (photo picker, documents folder) replaced:
//
// giriş (demo) → stil seçimi → fotoğraflı kıyafet ekleme → kombin önerisi
// → kaydetme → Bugün Giydim → Geri Al → kullanım geçmişi.
//
// This does not replace the on-device checks in docs/mvp-release-checklist.md.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/app/smart_clothes_app.dart';
import 'package:smartclothes/core/navigation/main_navigation_screen.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/notifications/controllers/notification_controller.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_catalog/models/reference_outfit.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/presentation/wear_history_screen.dart';

/// A valid 1×1 PNG.
final Uint8List _png = Uint8List.fromList(const [
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0xF8,
  0xCF,
  0xC0,
  0xF0,
  0x1F,
  0x00,
  0x05,
  0x00,
  0x01,
  0xFF,
  0x89,
  0x99,
  0x3D,
  0x1D,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

void main() {
  late Directory temp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService();
    // Fresh shared controllers, as on a cold start.
    WearHistoryController.instance = WearHistoryController();
    SavedOutfitsController.instance = SavedOutfitsController();
    StyleBoxController.instance = StyleBoxController();
    ShoppingController.instance = ShoppingController();
    WeatherController.instance = WeatherController();
    NotificationController.instance = NotificationController();
    temp = Directory.systemTemp.createTempSync('smartclothes_journey');
    final photo = File('${temp.path}/tisort.png')..writeAsBytesSync(_png);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => temp.path);
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/image_picker'),
        (call) async => call.method == 'pickImage' ? photo.path : null);
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/image_picker'), null);
    temp.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    // Local storage and photo files are real I/O: let it run between frames
    // until no progress indicator is left, then settle animations.
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
      if (i >= 3 && find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder,
      {bool keepSnackBar = false}) async {
    // A confirmation SnackBar from the previous step can cover the target.
    for (final messenger in keepSnackBar
        ? const <ScaffoldMessengerState>[]
        : tester.stateList<ScaffoldMessengerState>(
            find.byType(ScaffoldMessenger))) {
      messenger.hideCurrentSnackBar();
    }
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settle(tester);
  }

  Finder tab(String label) => find.descendant(
      of: find.byType(NavigationBar), matching: find.text(label));

  Future<void> addGarment(
    WidgetTester tester, {
    required String name,
    required String category,
    required String color,
    bool withPhoto = false,
  }) async {
    await tap(tester, find.byKey(const ValueKey('add-garment')));
    await tester.enterText(find.byKey(const ValueKey('garment-name')), name);
    await tester.enterText(find.byKey(const ValueKey('garment-color')), color);
    await tap(tester, find.byKey(const ValueKey('garment-category')));
    await tap(tester, find.text(category).last);
    if (withPhoto) await tap(tester, find.text('Fotoğraf Seç'));
    await tap(tester, find.byKey(const ValueKey('save-garment')));
  }

  testWidgets('demo: style → photo garment → suggestion → save → wear → undo',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const SmartClothesApp());
    await settle(tester);

    // Giriş: demo.
    await tap(tester, find.text('Demo Olarak Devam Et'));

    // Stil seçimi.
    expect(find.text('Tarzın nasıl?'), findsOneWidget);
    await tap(tester, find.text('Minimal'));
    await tap(tester, find.text('İleri'));
    await tap(tester, find.text('Orta'));
    await tap(tester, find.text('Tercihleri Kaydet'));
    // Reference looks (at least five) complete the style profile.
    for (final look in referenceOutfits.take(5)) {
      await tap(tester, find.byKey(ValueKey('reference-${look.id}')));
    }
    await tap(tester, find.byKey(const ValueKey('save-outfit-favorites')));
    expect(find.byType(MainNavigationScreen), findsOneWidget);

    // Fotoğraflı kıyafet ekleme.
    await tap(tester, tab('Dolabım'));
    await addGarment(tester,
        name: 'Beyaz tişört',
        category: 'Üst Giyim',
        color: 'Beyaz',
        withPhoto: true);
    await addGarment(tester,
        name: 'Lacivert pantolon', category: 'Alt Giyim', color: 'Lacivert');
    await addGarment(tester,
        name: 'Siyah ayakkabı', category: 'Ayakkabı', color: 'Siyah');
    final saved = await tester
        .runAsync(() => const LocalWardrobeRepository().listItems('demo'));
    expect(saved!.map((i) => i.name).toSet(),
        {'Beyaz tişört', 'Lacivert pantolon', 'Siyah ayakkabı'});
    final shirt = saved.firstWhere((i) => i.name == 'Beyaz tişört');
    expect(shirt.photoPath, isNotNull);
    final storedPhoto = await tester.runAsync(() =>
        const LocalWardrobeImageStore()
            .read(ownerId: 'demo', itemId: shirt.id));
    expect(storedPhoto, _png);

    // Kombin önerisi → kaydetme.
    await tap(tester, tab('Kombinler'));
    expect(find.byKey(const ValueKey('suggestion-0')), findsOneWidget);
    expect(find.textContaining('Beyaz tişört'), findsWidgets);
    await tap(tester, find.byKey(const ValueKey('save-suggestion-0')));
    await tester.enterText(
        find.byKey(const ValueKey('save-outfit-name')), 'Pazartesi');
    await tap(tester, find.byKey(const ValueKey('save-outfit-confirm')));
    expect(find.byKey(const ValueKey('suggestion-saved-0')), findsOneWidget);
    expect(SavedOutfitsController.instance.outfits.single.name, 'Pazartesi');

    // Bugün Giydim.
    await tap(tester, find.byKey(const ValueKey('wear-suggestion-0')));
    await tap(tester, find.byKey(const ValueKey('wear-sheet-save')));
    expect(
        find.textContaining('bugün giyildi olarak kaydedildi'), findsOneWidget);
    final wear = WearHistoryController.instance;
    expect(wear.totalEntries, 1);
    expect(wear.wardrobeById![shirt.id]!.laundryStatus, LaundryStatus.dirty);

    // Geri Al.
    await tap(tester, find.byKey(const ValueKey('wear-undo')),
        keepSnackBar: true);
    expect(find.text('Kayıt geri alındı.'), findsOneWidget);
    expect(wear.totalEntries, 0);
    expect(wear.wardrobeById![shirt.id]!.laundryStatus, LaundryStatus.clean);

    // Kullanım geçmişi: record again, then open the history.
    await tap(tester, find.byKey(const ValueKey('wear-suggestion-0')));
    await tap(tester, find.byKey(const ValueKey('wear-sheet-save')));
    expect(wear.totalEntries, 1);
    await tap(tester, find.byKey(const ValueKey('open-wear-history')));
    expect(find.byType(WearHistoryScreen), findsOneWidget);
    expect(find.byKey(ValueKey('wear-entry-${wear.todaysEntries.single.id}')),
        findsOneWidget);
  });
}

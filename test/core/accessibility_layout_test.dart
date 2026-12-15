// Small screens, large system text and touch/label guidelines for the main
// screens (#20).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/core/navigation/main_navigation_screen.dart';
import 'package:smartclothes/core/theme/app_theme.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/notifications/controllers/notification_controller.dart';
import 'package:smartclothes/features/notifications/presentation/notification_settings_screen.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/onboarding/services/preferences_store.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';

ClothingItem _g(String id, String name, ClothingCategory category,
        {LaundryStatus laundry = LaundryStatus.clean}) =>
    ClothingItem(
      id: id,
      ownerId: 'demo',
      name: name,
      category: category,
      color: 'koyu lacivert',
      laundryStatus: laundry,
      seasons: const {ClothingSeason.winter},
      createdAt: DateTime.utc(2026, 9, 1),
      updatedAt: DateTime.utc(2026, 9, 1),
    );

// Realistic, long Turkish names.
final _wardrobe = [
  _g('t1', 'Uzun kollu pamuklu basic tişört (kırık beyaz)',
      ClothingCategory.tops),
  _g('t2', 'Oversize yün karışımlı balıkçı yaka kazak', ClothingCategory.tops,
      laundry: LaundryStatus.dirty),
  _g('b1', 'Yüksek bel geniş paça koyu yıkama jean pantolon',
      ClothingCategory.bottoms),
  _g('s1', 'Su geçirmez deri bağcıklı kışlık bot', ClothingCategory.shoes),
  _g('o1', 'Kapüşonlu uzun kaşe kaban', ClothingCategory.outerwear),
];

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService()..enterDemoMode();
  });

  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
        for (final item in _wardrobe) {
          await const LocalWardrobeRepository().saveItem(item);
        }
        await const PreferencesStore().save(
            'demo',
            const UserPreferences(
                styles: {ClothingStyle.casual}, isComplete: true));
      });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
    }
  }

  Future<void> pump(WidgetTester tester, Widget home,
      {required Size size,
      required double textScale,
      bool dark = false}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    ));
    await settle(tester);
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text(label)));
    await settle(tester);
  }

  /// Scrolls every vertical list to the end so off-screen rows are laid out
  /// too.
  Future<void> scrollAll(WidgetTester tester) async {
    for (final scrollable in find.byType(Scrollable).evaluate().toList()) {
      final state = (scrollable as StatefulElement).state as ScrollableState;
      if (state.axisDirection != AxisDirection.down) continue;
      final position = state.position;
      if (!position.hasContentDimensions) continue;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
    }
    await settle(tester);
  }

  for (final (label, size, scale) in [
    ('320 dp, normal text', const Size(320, 640), 1.0),
    ('320 dp, 1.5× text', const Size(320, 640), 1.5),
    ('360 dp, 2× text', const Size(360, 720), 2.0),
  ]) {
    testWidgets('main tabs fit: $label', (tester) async {
      await seed(tester);
      await pump(tester, const MainNavigationScreen(ownerId: 'demo'),
          size: size, textScale: scale);
      expect(tester.takeException(), isNull, reason: 'Ana Sayfa');
      await scrollAll(tester);
      expect(tester.takeException(), isNull, reason: 'Ana Sayfa (alt)');
      await openTab(tester, 'Dolabım');
      expect(tester.takeException(), isNull, reason: 'Dolabım');
      await scrollAll(tester);
      expect(tester.takeException(), isNull, reason: 'Dolabım (alt)');
      await openTab(tester, 'Kombinler');
      expect(tester.takeException(), isNull, reason: 'Kombinler');
      await scrollAll(tester);
      expect(tester.takeException(), isNull, reason: 'Kombinler (alt)');
      await openTab(tester, 'Profil');
      expect(tester.takeException(), isNull, reason: 'Profil');
      await scrollAll(tester);
      expect(tester.takeException(), isNull, reason: 'Profil (alt)');
    });

    testWidgets('notification settings fit: $label', (tester) async {
      final controller = NotificationController();
      await tester.runAsync(() => controller.setSession('demo'));
      await pump(tester, NotificationSettingsScreen(controller: controller),
          size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      await scrollAll(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dark theme renders the main tabs', (tester) async {
    await seed(tester);
    await pump(tester, const MainNavigationScreen(ownerId: 'demo'),
        size: const Size(360, 720), textScale: 1.0, dark: true);
    await openTab(tester, 'Dolabım');
    await openTab(tester, 'Kombinler');
    expect(tester.takeException(), isNull);
  });

  testWidgets('wardrobe: tap targets, labels and contrast', (tester) async {
    final handle = tester.ensureSemantics();
    await seed(tester);
    await pump(tester, const MainNavigationScreen(ownerId: 'demo'),
        size: const Size(390, 844), textScale: 1.0);
    await openTab(tester, 'Dolabım');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    // The dirty state is announced in words, not only by colour.
    expect(
        find.bySemanticsLabel(RegExp('Çamaşır durumu: Kirli')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('home and outfits: tap targets and labels', (tester) async {
    final handle = tester.ensureSemantics();
    await seed(tester);
    await pump(tester, const MainNavigationScreen(ownerId: 'demo'),
        size: const Size(390, 844), textScale: 1.0);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await openTab(tester, 'Kombinler');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('editor stays usable with the keyboard open', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => MediaQuery(
          // A 280 dp software keyboard.
          data: MediaQuery.of(context)
              .copyWith(viewInsets: const EdgeInsets.only(bottom: 280)),
          child: ClothingItemEditorScreen(
            ownerId: 'demo',
            repository: const LocalWardrobeRepository(),
            images: _NoImages(),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('garment-name')), 'Klavyeyle ceket');
    final save = find.byKey(const ValueKey('save-garment'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(640 - 280));
  });
}

class _NoImages implements WardrobeImageStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

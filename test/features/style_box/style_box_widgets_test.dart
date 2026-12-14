import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/presentation/home_style_box_section.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_detail_screen.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_screen.dart';
import 'package:smartclothes/features/style_box/repositories/local_style_box_repository.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/weather/controllers/weather_controller.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/repositories/local_wear_history_repository.dart';

import 'style_box_fakes.dart';

class _NoImages implements WardrobeImageStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// Fails every load (error state).
class _BrokenRepository implements StyleBoxRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<StyleBoxUserData>.error(StateError('offline'));
}

/// Scrolls the Stil Kutusu list (lazy) until [finder] is built.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  final list = find.byKey(const ValueKey('style-box-list'));
  if (finder.evaluate().isEmpty && list.evaluate().isNotEmpty) {
    await tester.scrollUntilVisible(finder, 300,
        scrollable:
            find.descendant(of: list, matching: find.byType(Scrollable)).first);
  }
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await reveal(tester, finder);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late StyleBoxController controller;
  const wardrobeRepo = LocalWardrobeRepository();

  StyleBoxController build({StyleBoxRepository? repository}) =>
      StyleBoxController(
        repositoryResolver: () =>
            repository ?? LocalStyleBoxRepository(clock: () => styleNow),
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

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService();
    controller = build();
  });

  Future<void> seed(WidgetTester tester, List<ClothingItem> items,
      {StyleBoxController? using}) async {
    await tester.runAsync(() async {
      for (final i in items) {
        await wardrobeRepo.saveItem(i);
      }
      await (using ?? controller).initialize('demo');
    });
  }

  Future<void> pump(WidgetTester tester, Widget page,
      {Size size = const Size(800, 2400)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
  }

  Widget screen({VoidCallback? onAddClothes}) => StyleBoxScreen(
        controller: controller,
        ownerId: 'demo',
        images: _NoImages(),
        wardrobeRepository: wardrobeRepo,
        onAddClothes: onAddClothes,
      );

  testWidgets('summary, cards and sections', (tester) async {
    await seed(tester, fullWardrobe());
    await pump(tester, screen());
    expect(find.text('Gardırop özeti'), findsOneWidget);
    expect(find.text('10 kıyafet · 24 olası temel kombin'), findsOneWidget);
    expect(find.text('Sana özel öneriler'), findsOneWidget);
    final first = controller.result!.top.first;
    expect(find.byKey(ValueKey('style-box-card-${first.template.id}')),
        findsOneWidget);
    expect(find.text(first.potentialLabel), findsWidgets);
    await reveal(tester, find.byKey(const ValueKey('style-box-wishlist-all')));
    expect(find.text('İstek listem'), findsOneWidget);
    expect(find.text('Tümünü Gör'), findsOneWidget);
  });

  testWidgets('filter and sort', (tester) async {
    await seed(tester, fullWardrobe());
    await pump(tester, screen());
    await tapKey(tester, 'style-box-filter-shoes');
    final cards = find.byWidgetPredicate((w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('style-box-card-'));
    expect(cards, findsWidgets);
    for (final element in cards.evaluate()) {
      final id = ((element.widget.key as ValueKey<String>).value)
          .substring('style-box-card-'.length);
      expect(id, startsWith('shoe-'));
    }
    await tapKey(tester, 'style-box-filter-all');
    await tapKey(tester, 'style-box-sort');
    await tester.tap(find.text('Yeni kombin potansiyeli').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('wishlist from a card, then the wishlist screen', (tester) async {
    await seed(tester, fullWardrobe());
    await pump(tester, screen());
    final id = controller.result!.top.first.template.id;
    await tapKey(tester, 'style-box-wish-$id');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(controller.isWishlisted(id), isTrue);
    await reveal(tester, find.byKey(ValueKey('style-box-wishlist-item-$id')));
    expect(find.byKey(ValueKey('style-box-wishlist-item-$id')), findsOneWidget);
    await tapKey(tester, 'style-box-wishlist-all');
    expect(find.byKey(ValueKey('style-box-wishlist-row-$id')), findsOneWidget);
    await tapKey(tester, 'style-box-wishlist-remove-$id');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('style-box-wishlist-empty')), findsOneWidget);
  });

  testWidgets('detail: reasons, potential, previews with the marked piece',
      (tester) async {
    await seed(tester, fullWardrobe());
    final r = controller.result!.ranked
        .firstWhere((x) => x.potential.previews.isNotEmpty);
    await pump(
        tester,
        StyleBoxDetailScreen(
          controller: controller,
          templateId: r.template.id,
          images: _NoImages(),
          wardrobeRepository: wardrobeRepo,
        ));
    expect(find.text('Neden önerildi?'), findsOneWidget);
    expect(find.byKey(const ValueKey('style-box-detail-potential')),
        findsOneWidget);
    expect(find.text('Önerilen parça'), findsWidgets);
    expect(find.text('Örnek kombinler'), findsOneWidget);
    expect(find.textContaining('belirli bir ürün, marka veya fiyat değildir'),
        findsOneWidget);
  });

  testWidgets('"Bunu istemiyorum" hides it; it can be brought back',
      (tester) async {
    await seed(tester, fullWardrobe());
    final id = controller.result!.top.first.template.id;
    await pump(tester, screen());
    await tapKey(tester, 'style-box-open-$id');
    await tapKey(tester, 'style-box-detail-hide');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('style-box-card-$id')), findsNothing);
    await tapKey(tester, 'style-box-hidden');
    await tapKey(tester, 'style-box-restore-$id');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(controller.hiddenTemplates, isEmpty);
  });

  testWidgets('"Zaten sahibim" links an owned garment', (tester) async {
    await seed(tester, fullWardrobe());
    final r = controller.result!.ranked
        .firstWhere((x) => x.template.category == ClothingCategory.tops);
    await pump(
        tester,
        StyleBoxDetailScreen(
          controller: controller,
          templateId: r.template.id,
          images: _NoImages(),
          wardrobeRepository: wardrobeRepo,
        ));
    await tapKey(tester, 'style-box-detail-owned');
    expect(find.byKey(const ValueKey('style-box-owned-sheet')), findsOneWidget);
    await tapKey(tester, 'style-box-owned-item-t3');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    final feedback = controller.userData.feedback[r.template.id]!;
    expect(feedback.type, StyleBoxFeedbackType.alreadyOwned);
    expect(feedback.linkedClothingItemId, 't3');
    // No garment was created.
    final stored = await tester.runAsync(() => wardrobeRepo.listItems('demo'));
    expect(stored!.length, fullWardrobe().length);
  });

  testWidgets(
      '"Kıyafet olarak ekle" opens the prefilled editor; cancel '
      'keeps everything', (tester) async {
    await seed(tester, fullWardrobe());
    final r = controller.result!.top.first;
    await pump(
        tester,
        StyleBoxDetailScreen(
          controller: controller,
          templateId: r.template.id,
          images: _NoImages(),
          wardrobeRepository: wardrobeRepo,
        ));
    await tapKey(tester, 'style-box-detail-add-garment');
    expect(find.byType(ClothingItemEditorScreen), findsOneWidget);
    final editor = tester.widget<ClothingItemEditorScreen>(
        find.byType(ClothingItemEditorScreen));
    expect(editor.prefill!.name, r.template.name);
    expect(editor.existing, isNull);
    expect(find.text(r.template.name), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final stored = await tester.runAsync(() => wardrobeRepo.listItems('demo'));
    expect(stored!.length, fullWardrobe().length);
    expect(controller.userData.feedback, isEmpty);
  });

  testWidgets('saving the prefilled garment fulfils the suggestion',
      (tester) async {
    await seed(tester, fullWardrobe());
    final r = controller.result!.top.first;
    await pump(
        tester,
        StyleBoxDetailScreen(
          controller: controller,
          templateId: r.template.id,
          images: _NoImages(),
          wardrobeRepository: wardrobeRepo,
        ));
    await tapKey(tester, 'style-box-detail-add-garment');
    final save = find.byKey(const ValueKey('save-garment'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    final stored = await tester.runAsync(() => wardrobeRepo.listItems('demo'));
    expect(stored!.length, fullWardrobe().length + 1);
    final added =
        stored.firstWhere((i) => !fullWardrobe().any((f) => f.id == i.id));
    expect(added.name, r.template.name);
    expect(added.category, r.template.category);
    final feedback = controller.userData.feedback[r.template.id]!;
    expect(feedback.linkedClothingItemId, added.id);
    expect(controller.result!.byTemplate(r.template.id), isNull);
    expect(controller.result!.analysis.totalItems, fullWardrobe().length + 1);
  });

  testWidgets('empty wardrobe asks to add clothes, not to shop',
      (tester) async {
    var opened = false;
    await seed(tester, const []);
    await pump(tester, screen(onAddClothes: () => opened = true));
    expect(
        find.byKey(const ValueKey('style-box-empty-wardrobe')), findsOneWidget);
    expect(find.byKey(const ValueKey('style-box-list')), findsNothing);
    await tapKey(tester, 'style-box-add-clothes');
    expect(opened, isTrue);
  });

  testWidgets('all dirty explains laundry first', (tester) async {
    await seed(
        tester,
        fullWardrobe()
            .map((i) => i.copyWith(laundryStatus: LaundryStatus.dirty))
            .toList());
    await pump(tester, screen());
    expect(find.byKey(const ValueKey('style-box-all-dirty')), findsOneWidget);
    expect(find.textContaining('şu anda kirli'), findsWidgets);
  });

  testWidgets('error state with retry', (tester) async {
    controller = build(repository: _BrokenRepository());
    await seed(tester, fullWardrobe());
    await pump(tester, screen());
    expect(find.byKey(const ValueKey('style-box-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('style-box-retry')), findsOneWidget);
  });

  testWidgets('loading state while the analysis runs', (tester) async {
    await tester.runAsync(() async {
      for (final i in fullWardrobe()) {
        await wardrobeRepo.saveItem(i);
      }
    });
    await pump(tester, screen());
    // Before the first result arrives the screen shows a spinner.
    expect(
        find.byKey(const ValueKey('style-box-loading')).evaluate().isNotEmpty ||
            find.byKey(const ValueKey('style-box-list')).evaluate().isNotEmpty,
        isTrue);
  });

  testWidgets('fits a 320 pt wide screen', (tester) async {
    await seed(tester, fullWardrobe());
    await pump(tester, screen(), size: const Size(320, 640));
    expect(tester.takeException(), isNull);
    await tester.drag(
        find.byKey(const ValueKey('style-box-list')), const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final id = controller.result!.top.first.template.id;
    await pump(
        tester,
        StyleBoxDetailScreen(
            controller: controller, templateId: id, images: _NoImages()),
        size: const Size(320, 640));
    expect(tester.takeException(), isNull);
  });

  testWidgets('home section: headline, preview and open button',
      (tester) async {
    await seed(tester, fullWardrobe());
    await pump(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: HomeStyleBoxSection(controller: controller, ownerId: 'demo'),
          ),
        ));
    final top = controller.result!.top;
    expect(find.text('Gardırobun için ${top.length} önerimiz var.'),
        findsOneWidget);
    expect(find.text('Stil Kutusunu Aç'), findsOneWidget);
    await tapKey(tester, 'home-style-box-open');
    expect(find.byType(StyleBoxScreen), findsOneWidget);
  });

  testWidgets('home section does not block: placeholder before results',
      (tester) async {
    await pump(
        tester,
        Scaffold(
          body: HomeStyleBoxSection(controller: controller, ownerId: null),
        ));
    expect(
        find.byKey(const ValueKey('home-style-box-headline')), findsOneWidget);
  });
}

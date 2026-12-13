import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/outfits/presentation/outfits_screen.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/saved_outfits/presentation/create_outfit_screen.dart';
import 'package:smartclothes/features/saved_outfits/presentation/home_saved_outfits_section.dart';
import 'package:smartclothes/features/saved_outfits/presentation/saved_outfit_detail_screen.dart';
import 'package:smartclothes/features/saved_outfits/presentation/saved_outfits_tab.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';

import 'saved_outfit_fakes.dart';

/// Scrolls [key] into view before tapping (lists are longer than the
/// 800x600 test screen).
Future<void> tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
}

void main() {
  late CountingSavedOutfitRepository repository;
  late FlakyWardrobeRepository wardrobe;
  late SavedOutfitsController controller;

  Future<void> setUpData(WidgetTester tester, List<ClothingItem> items) async {
    await tester.runAsync(() async {
      await seedWardrobe(items);
    });
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService();
    wardrobe = FlakyWardrobeRepository();
    repository = CountingSavedOutfitRepository(wardrobe: wardrobe);
    controller = SavedOutfitsController(
      repositoryResolver: () => repository,
      wardrobeResolver: () => wardrobe,
      clock: () => testNow,
    );
  });

  final basics = [
    garment('top1', ClothingCategory.tops, name: 'Beyaz gömlek'),
    garment('bottom1', ClothingCategory.bottoms, name: 'Lacivert jean'),
    garment('shoe1', ClothingCategory.shoes, name: 'Siyah bot'),
  ];

  Future<void> openOutfits(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: OutfitsScreen(
        ownerId: 'demo',
        repository: const LocalWardrobeRepository(),
        savedOutfitsController: controller,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
  }

  group('recommendations', () {
    testWidgets('a recommended outfit can be saved once from its card',
        (tester) async {
      await setUpData(tester, basics);
      await openOutfits(tester);
      expect(find.text('1 kombin önerisi'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('save-suggestion-0')));
      await tester.pumpAndSettle();
      expect(find.text('Kombini kaydet'), findsOneWidget);
      expect(find.text('Beyaz gömlek kombini'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('save-outfit-name')), 'Ofis günü');
      await tester.tap(find.byKey(const ValueKey('save-outfit-confirm')));
      await tester.pumpAndSettle();

      expect(find.text('Kombin kaydedildi.'), findsOneWidget);
      expect(find.byKey(const ValueKey('suggestion-saved-0')), findsOneWidget);
      expect(controller.outfits.single.name, 'Ofis günü');
      expect(controller.outfits.single.source, SavedOutfitSource.recommended);

      // Saving the same outfit again is blocked.
      await tester.tap(find.byKey(const ValueKey('save-suggestion-0')));
      await tester.pumpAndSettle();
      expect(find.textContaining('adıyla kayıtlı'), findsOneWidget);
      expect(repository.createCalls, 1);

      await tester.tap(find.byKey(const ValueKey('outfits-tab-saved')));
      await tester.pumpAndSettle();
      expect(find.text('Ofis günü'), findsOneWidget);
      expect(find.byKey(const ValueKey('availability-ready')), findsOneWidget);
    });

    testWidgets('favourite saves automatically; unfavourite keeps the record',
        (tester) async {
      await setUpData(tester, basics);
      await openOutfits(tester);
      await tester.tap(find.byKey(const ValueKey('favorite-suggestion-0')));
      await tester.pumpAndSettle();
      expect(controller.outfits.single.isFavorite, isTrue);
      expect(find.text('Kombin kaydedildi ve favorilere eklendi.'),
          findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('outfits-tab-favorites')));
      await tester.pumpAndSettle();
      expect(find.text('Beyaz gömlek kombini'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('outfits-tab-suggestions')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorite-suggestion-0')));
      await tester.pumpAndSettle();
      expect(controller.outfits, hasLength(1));
      expect(controller.outfits.single.isFavorite, isFalse);

      await tester.tap(find.byKey(const ValueKey('outfits-tab-favorites')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('favorites-empty')), findsOneWidget);
    });

    testWidgets('switching tabs does not re-read saved outfits',
        (tester) async {
      await setUpData(tester, basics);
      await openOutfits(tester);
      final reads = repository.listCalls;
      for (final tab in ['saved', 'favorites', 'suggestions', 'saved']) {
        await tester.tap(find.byKey(ValueKey('outfits-tab-$tab')));
        await tester.pumpAndSettle();
      }
      expect(repository.listCalls, reads);
    });
  });

  group('saved tab', () {
    testWidgets('empty state invites to create or save', (tester) async {
      await setUpData(tester, basics);
      await tester.runAsync(() => controller.initialize('demo'));
      await pumpPage(
          tester, Scaffold(body: SavedOutfitsTab(controller: controller)));
      expect(find.byKey(const ValueKey('saved-empty')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('create-outfit-button')), findsOneWidget);
    });

    testWidgets('errors offer a working retry', (tester) async {
      await setUpData(tester, basics);
      repository.failList = true;
      await tester.runAsync(() => controller.initialize('demo'));
      await pumpPage(
          tester, Scaffold(body: SavedOutfitsTab(controller: controller)));
      expect(find.byKey(const ValueKey('saved-error')), findsOneWidget);
      repository.failList = false;
      await tester.tap(find.byKey(const ValueKey('saved-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('saved-empty')), findsOneWidget);
    });

    testWidgets('search and sorting', (tester) async {
      await setUpData(tester, basicWardrobe());
      await tester.runAsync(() async {
        await controller.initialize('demo');
        await controller.saveOutfit(
            clothingItemIds: ['top1', 'bottom1', 'shoe1'], name: 'Zeytin');
        await controller
            .saveOutfit(clothingItemIds: ['dress1', 'shoe1'], name: 'Akşam');
      });
      await pumpPage(
          tester, Scaffold(body: SavedOutfitsTab(controller: controller)));
      expect(find.text('2 kombin'), findsOneWidget);

      await tester.enterText(
          find.byKey(const ValueKey('saved-search')), 'elbise');
      await tester.pump();
      expect(find.text('1 kombin'), findsOneWidget);
      expect(find.text('Akşam'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('saved-search')), '');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('saved-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('İsme göre').last);
      await tester.pumpAndSettle();
      final evening = tester.getTopLeft(find.text('Akşam')).dy;
      final zeytin = tester.getTopLeft(find.text('Zeytin')).dy;
      expect(evening, lessThan(zeytin));
    });
  });

  group('manual outfit editor', () {
    Future<void> openEditor(WidgetTester tester, List<ClothingItem> items,
        {SavedOutfit? existing}) async {
      // Tall enough that the whole editor list is built at once.
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await setUpData(tester, items);
      await tester.runAsync(() => controller.initialize('demo'));
      await pumpPage(
        tester,
        CreateOutfitScreen(controller: controller, existing: existing),
      );
    }

    ButtonStyleButton saveButton(WidgetTester tester) =>
        tester.widget<ButtonStyleButton>(
            find.byKey(const ValueKey('create-outfit-save')));

    testWidgets('top + bottom + shoes can be saved; incomplete cannot',
        (tester) async {
      await openEditor(tester, basicWardrobe());
      await tapKey(tester, 'pick-top1');
      await tapKey(tester, 'pick-bottom1');
      expect(saveButton(tester).onPressed, isNull);
      expect(
          find.byKey(const ValueKey('create-outfit-blocker')), findsOneWidget);

      await tapKey(tester, 'pick-shoe1');
      expect(saveButton(tester).onPressed, isNotNull);
      expect(find.text('Beyaz gömlek kombini'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('create-outfit-save')));
      await tester.pumpAndSettle();
      final saved = controller.outfits.single;
      expect(saved.source, SavedOutfitSource.manual);
      expect(saved.clothingItemIds, ['top1', 'bottom1', 'shoe1']);
    });

    testWidgets('dress replaces top and bottom; a piece is never added twice',
        (tester) async {
      await openEditor(tester, basicWardrobe());
      await tapKey(tester, 'pick-top1');
      await tapKey(tester, 'create-filter-dresses');
      await tapKey(tester, 'pick-dress1');
      expect(find.byKey(const ValueKey('selected-dress1')), findsOneWidget);
      expect(find.byKey(const ValueKey('selected-top1')), findsNothing);
      // Tapping again deselects instead of duplicating.
      await tapKey(tester, 'pick-dress1');
      expect(find.byKey(const ValueKey('selected-dress1')), findsNothing);
    });

    testWidgets('dirty garments can be used with a clear warning',
        (tester) async {
      await openEditor(tester, [
        garment('dress1', ClothingCategory.dresses, name: 'Elbise'),
        garment('shoe1', ClothingCategory.shoes,
            name: 'Sandalet', status: LaundryStatus.dirty),
      ]);
      await tapKey(tester, 'pick-dress1');
      await tapKey(tester, 'pick-shoe1');
      expect(find.byKey(const ValueKey('create-outfit-dirty-warning')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('create-outfit-save')));
      await tester.pumpAndSettle();
      final saved = controller.outfits.single;
      expect(controller.availabilityOf(saved).isReady, isFalse);
    });

    testWidgets('leaving with unsaved changes asks first', (tester) async {
      await setUpData(tester, basicWardrobe());
      await tester.runAsync(() => controller.initialize('demo'));
      await pumpPage(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => CreateOutfitScreen(controller: controller),
              )),
              child: const Text('aç'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'pick-top1');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Değişiklikler kaydedilmedi'), findsOneWidget);
      await tester.tap(find.text('Düzenlemeye dön'));
      await tester.pumpAndSettle();
      expect(find.text('Yeni Kombin'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('discard-outfit-changes')));
      await tester.pumpAndSettle();
      expect(find.text('aç'), findsOneWidget);
      expect(controller.outfits, isEmpty);
    });
  });

  group('detail screen', () {
    Future<SavedOutfit> seedOutfit(WidgetTester tester,
        {List<ClothingItem>? items}) async {
      late SavedOutfit outfit;
      await setUpData(tester, items ?? basicWardrobe());
      await tester.runAsync(() async {
        await controller.initialize('demo');
        outfit = await controller.saveOutfit(
          clothingItemIds: ['top1', 'bottom1', 'shoe1'],
          name: 'Hafta içi',
          notes: 'Toplantı',
        );
      });
      return outfit;
    }

    testWidgets('shows garments, notes, source and availability',
        (tester) async {
      final outfit = await seedOutfit(tester);
      await pumpPage(tester,
          SavedOutfitDetailScreen(controller: controller, outfitId: outfit.id));
      expect(find.text('Hafta içi'), findsOneWidget);
      expect(find.text('Toplantı'), findsOneWidget);
      expect(find.text('Manuel kombin'), findsOneWidget);
      expect(find.text('Beyaz gömlek'), findsOneWidget);
      expect(find.byKey(const ValueKey('availability-ready')), findsOneWidget);
    });

    testWidgets('dirty and missing garments are reported', (tester) async {
      final outfit = await seedOutfit(tester);
      await tester.runAsync(() async {
        final items = await const LocalWardrobeRepository().listItems('demo');
        final bottom = items.firstWhere((e) => e.id == 'bottom1');
        await const LocalWardrobeRepository()
            .saveItem(bottom.copyWith(laundryStatus: LaundryStatus.dirty));
        await controller.refreshWardrobe();
      });
      await pumpPage(tester,
          SavedOutfitDetailScreen(controller: controller, outfitId: outfit.id));
      expect(
          find.byKey(const ValueKey('detail-dirty-warning')), findsOneWidget);

      await tester.runAsync(() async {
        await const LocalWardrobeRepository().deleteItem('demo', 'top1');
        await controller.refreshWardrobe();
      });
      await tester.pumpAndSettle();
      expect(
          find.byKey(const ValueKey('detail-missing-warning')), findsOneWidget);
      expect(find.text('Silinmiş parça'), findsOneWidget);
      // The saved outfit itself is kept.
      expect(controller.byId(outfit.id), isNotNull);
    });

    testWidgets('rename through the editor and toggle favourite',
        (tester) async {
      final outfit = await seedOutfit(tester);
      await pumpPage(tester,
          SavedOutfitDetailScreen(controller: controller, outfitId: outfit.id));
      await tester.tap(find.byKey(const ValueKey('detail-favorite')));
      await tester.pumpAndSettle();
      expect(controller.byId(outfit.id)!.isFavorite, isTrue);

      await tester.tap(find.byKey(const ValueKey('detail-edit')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('create-outfit-name')), 'Cuma');
      await tester.tap(find.byKey(const ValueKey('create-outfit-save')));
      await tester.pumpAndSettle();
      expect(find.text('Cuma'), findsOneWidget);
      expect(controller.byId(outfit.id)!.name, 'Cuma');
      expect(controller.byId(outfit.id)!.isFavorite, isTrue);
    });

    testWidgets('delete asks for confirmation and keeps garments',
        (tester) async {
      final outfit = await seedOutfit(tester);
      await pumpPage(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => SavedOutfitDetailScreen(
                    controller: controller, outfitId: outfit.id),
              )),
              child: const Text('detay'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('detay'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('detail-delete')));
      await tester.pumpAndSettle();
      expect(find.text('Kombin silinsin mi?'), findsOneWidget);
      expect(find.textContaining('kıyafetler ve fotoğrafları silinmez'),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm-delete-outfit')));
      await tester.pumpAndSettle();
      expect(controller.outfits, isEmpty);
      expect(find.text('detay'), findsOneWidget);
      final garments = await tester
          .runAsync(() => const LocalWardrobeRepository().listItems('demo'));
      expect(garments!.map((e) => e.id),
          containsAll(['top1', 'bottom1', 'shoe1']));
    });
  });

  group('home section', () {
    testWidgets('empty: prompt to create or save', (tester) async {
      await setUpData(tester, basicWardrobe());
      await pumpPage(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: HomeSavedOutfitsSection(
                controller: controller, ownerId: 'demo'),
          ),
        ),
      );
      expect(find.text('Kaydedilen Kombinler'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-saved-empty')), findsOneWidget);
      expect(find.text('Tümünü Gör'), findsNothing);
    });

    testWidgets('shows the three newest and "Tümünü Gör"', (tester) async {
      await setUpData(tester, basicWardrobe());
      var clock = testNow;
      controller = SavedOutfitsController(
        repositoryResolver: () => repository,
        wardrobeResolver: () => wardrobe,
        clock: () => clock = clock.add(const Duration(minutes: 1)),
      );
      await tester.runAsync(() async {
        await controller.initialize('demo');
        await controller.saveOutfit(
            clothingItemIds: ['top1', 'bottom1', 'shoe1'], name: 'Bir');
        await controller.saveOutfit(
            clothingItemIds: ['top2', 'bottom1', 'shoe1'], name: 'İki');
        await controller
            .saveOutfit(clothingItemIds: ['dress1', 'shoe1'], name: 'Üç');
        await controller.saveOutfit(
            clothingItemIds: ['dress1', 'shoe1', 'coat1'], name: 'Dört');
      });
      int? opened;
      await pumpPage(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: HomeSavedOutfitsSection(
              controller: controller,
              ownerId: 'demo',
              onOpenOutfitsTab: (tab) => opened = tab,
            ),
          ),
        ),
      );
      expect(find.text('Dört'), findsOneWidget);
      expect(find.text('Üç'), findsOneWidget);
      expect(find.text('İki'), findsOneWidget);
      expect(find.text('Bir'), findsNothing);
      await tester.tap(find.text('Tümünü Gör'));
      expect(opened, 1);
    });

    testWidgets('hidden without a user', (tester) async {
      await pumpPage(
        tester,
        Scaffold(body: HomeSavedOutfitsSection(controller: controller)),
      );
      expect(find.text('Kaydedilen Kombinler'), findsNothing);
    });
  });

  testWidgets('small screens do not overflow', (tester) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await setUpData(tester, [
      garment('top1', ClothingCategory.tops,
          name: 'Çok uzun isimli keten karışımlı yazlık gömlek'),
      garment('bottom1', ClothingCategory.bottoms,
          name: 'Yüksek bel geniş paça kumaş pantolon'),
      garment('shoe1', ClothingCategory.shoes,
          name: 'Su geçirmez deri bağcıklı bot', status: LaundryStatus.dirty),
    ]);
    late SavedOutfit outfit;
    await tester.runAsync(() async {
      await controller.initialize('demo');
      outfit = await controller.saveOutfit(
        clothingItemIds: ['top1', 'bottom1', 'shoe1'],
        name: 'a' * 60,
        notes: 'Not ' * 100,
      );
    });

    await pumpPage(
        tester, Scaffold(body: SavedOutfitsTab(controller: controller)));
    expect(tester.takeException(), isNull);

    await pumpPage(tester,
        SavedOutfitDetailScreen(controller: controller, outfitId: outfit.id));
    expect(tester.takeException(), isNull);

    await pumpPage(
        tester, CreateOutfitScreen(controller: controller, existing: outfit));
    expect(tester.takeException(), isNull);

    await openOutfits(tester);
    expect(tester.takeException(), isNull);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/outfits/presentation/outfits_screen.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/presentation/saved_outfit_detail_screen.dart';
import 'package:smartclothes/features/saved_outfits/repositories/local_saved_outfit_repository.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/presentation/clothing_item_editor_screen.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/presentation/home_usage_summary.dart';
import 'package:smartclothes/features/wear_history/presentation/wear_history_screen.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_confirm_sheet.dart';
import 'package:smartclothes/features/wear_history/repositories/local_wear_history_repository.dart';
import 'package:smartclothes/features/wear_history/services/wear_tracking_service.dart';

import '../saved_outfits/saved_outfit_fakes.dart';
import 'wear_fakes.dart';

Future<void> tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

class _NoImages implements WardrobeImageStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  late WearHistoryController wear;
  late SavedOutfitsController saved;
  const wardrobeRepo = LocalWardrobeRepository();
  final wearRepo = LocalWearHistoryRepository(clock: () => wearNow);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance = AuthService();
    wear = WearHistoryController(
      repositoryResolver: () => wearRepo,
      wardrobeResolver: () => wardrobeRepo,
      clock: () => wearNow,
    );
    saved = SavedOutfitsController(
      repositoryResolver: () => const LocalSavedOutfitRepository(),
      wardrobeResolver: () => wardrobeRepo,
      clock: () => testNow,
    );
  });

  Future<void> seed(WidgetTester tester,
      {List<ClothingItem>? items,
      List<WearHistoryEntry> entries = const []}) async {
    await tester.runAsync(() async {
      await seedWardrobe(items ?? basicWardrobe());
      for (final entry in entries) {
        await wearRepo.recordWear(entry, requireClean: false);
      }
      await wear.initialize('demo');
    });
  }

  Future<void> pump(WidgetTester tester, Widget page,
      {Size size = const Size(800, 1600)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
  }

  /// A page with one button that starts the flow for [ids].
  Widget launcher(List<String> ids, {WearSource source = WearSource.saved}) =>
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              key: const ValueKey('launch'),
              onPressed: () => startWearFlow(
                context,
                controller: wear,
                draft: WearDraft(
                  items: [for (final id in ids) wear.wardrobeById![id]!],
                  outfitName: 'Ofis kombini',
                  source: source,
                  outfitId: 'o1',
                ),
              ),
              child: const Text('Aç'),
            ),
          ),
        ),
      );

  group('confirmation sheet', () {
    testWidgets('shows the outfit; tops/bottoms preselected, shoes not',
        (tester) async {
      await seed(tester);
      await pump(tester, launcher(['top1', 'bottom1', 'shoe1']));
      await tapKey(tester, 'launch');
      expect(find.text('Ofis kombini'), findsOneWidget);
      expect(find.text('Beyaz gömlek'), findsOneWidget);
      CheckboxListTile tile(String id) => tester
          .widget<CheckboxListTile>(find.byKey(ValueKey('wear-dirty-$id')));
      expect(tile('top1').value, isTrue);
      expect(tile('bottom1').value, isTrue);
      expect(tile('shoe1').value, isFalse);
      expect(find.text('Giyildi Olarak Kaydet'), findsOneWidget);
      expect(find.text('Vazgeç'), findsOneWidget);
      await tapKey(tester, 'wear-sheet-cancel');
      expect(wear.totalEntries, 0);
    });

    testWidgets('saving records, moves selection to laundry, offers undo',
        (tester) async {
      await seed(tester);
      await pump(tester, launcher(['top1', 'bottom1', 'shoe1']));
      await tapKey(tester, 'launch');
      await tapKey(tester, 'wear-dirty-bottom1'); // keep jeans clean
      await tester.enterText(
          find.byKey(const ValueKey('wear-sheet-notes')), 'Toplantı');
      await tapKey(tester, 'wear-sheet-save');
      expect(find.textContaining('bugün giyildi olarak kaydedildi'),
          findsOneWidget);
      expect(wear.totalEntries, 1);
      expect(wear.todaysEntries.single.notes, 'Toplantı');
      expect(wear.wardrobeById!['top1']!.laundryStatus, LaundryStatus.dirty);
      expect(wear.wardrobeById!['bottom1']!.laundryStatus, LaundryStatus.clean);

      await tester.tap(find.byKey(const ValueKey('wear-undo')));
      await tester.pumpAndSettle();
      expect(find.text('Kayıt geri alındı.'), findsOneWidget);
      expect(wear.totalEntries, 0);
      expect(wear.wardrobeById!['top1']!.laundryStatus, LaundryStatus.clean);
    });

    testWidgets('dirty pieces block today but an earlier day works',
        (tester) async {
      final items = basicWardrobe()
          .map((i) => i.id == 'top1'
              ? i.copyWith(laundryStatus: LaundryStatus.dirty)
              : i)
          .toList();
      await seed(tester, items: items);
      await pump(tester, launcher(['top1', 'bottom1', 'shoe1']));
      await tapKey(tester, 'launch');
      expect(find.byKey(const ValueKey('wear-sheet-dirty-warning')),
          findsOneWidget);
      final save = tester
          .widget<FilledButton>(find.byKey(const ValueKey('wear-sheet-save')));
      expect(save.onPressed, isNull);

      await tapKey(tester, 'wear-sheet-change-date');
      await tester.tap(find.text('12'));
      await tester.tap(find.text('Seç'));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const ValueKey('wear-sheet-dirty-warning')), findsNothing);
      await tapKey(tester, 'wear-sheet-save');
      expect(wear.totalEntries, 1);
      expect(wear.recentEntries.single.localDate, '2026-12-12');
      // Past-dated: laundry untouched.
      expect(wear.wardrobeById!['bottom1']!.laundryStatus, LaundryStatus.clean);
    });

    testWidgets('a duplicate is explained in the sheet', (tester) async {
      final items = basicWardrobe();
      await seed(tester, entries: [
        wearEntry('w0', [items[0], items[2], items[3]]),
      ]);
      await pump(tester, launcher(['top1', 'bottom1', 'shoe1']));
      await tapKey(tester, 'launch');
      await tapKey(tester, 'wear-sheet-save');
      expect(find.byKey(const ValueKey('wear-sheet-error')), findsOneWidget);
      expect(find.textContaining('zaten kaydedilmiş'), findsOneWidget);
      expect(wear.totalEntries, 1);
    });

    testWidgets('fits a 320 pt wide screen', (tester) async {
      await seed(tester);
      await pump(tester, launcher(['top1', 'bottom1', 'shoe1']),
          size: const Size(320, 640));
      await tapKey(tester, 'launch');
      expect(tester.takeException(), isNull);
      await tester.drag(
          find.byKey(const ValueKey('wear-sheet')), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('entry points', () {
    testWidgets('recommendation cards have "Bugün Giydim"', (tester) async {
      await seed(tester);
      await pump(
        tester,
        OutfitsScreen(
          ownerId: 'demo',
          repository: wardrobeRepo,
          savedOutfitsController: saved,
          wearHistoryController: wear,
        ),
      );
      await tapKey(tester, 'wear-suggestion-0');
      expect(find.text('Giyildi Olarak Kaydet'), findsOneWidget);
      await tapKey(tester, 'wear-sheet-save');
      expect(wear.totalEntries, 1);
      final entry = wear.todaysEntries.single;
      expect(entry.source, WearSource.recommended);
      // Pieces sent to the laundry leave the recommendations at once.
      expect(entry.dirtyItemIds, isNotEmpty);
      for (final id in entry.dirtyItemIds) {
        final name = wear.wardrobeById![id]!.name;
        expect(find.textContaining('$name ·'), findsNothing);
      }
    });

    testWidgets('saved outfit detail records with the outfit id',
        (tester) async {
      await seed(tester);
      await tester.runAsync(() async {
        await saved.initialize('demo');
        await saved.saveOutfit(
            clothingItemIds: ['top1', 'bottom1', 'shoe1'], name: 'Pazartesi');
      });
      final outfit = saved.outfits.single;
      await pump(
        tester,
        SavedOutfitDetailScreen(
          controller: saved,
          outfitId: outfit.id,
          wearHistoryController: wear,
          images: _NoImages(),
        ),
      );
      await tapKey(tester, 'detail-wear-today');
      await tapKey(tester, 'wear-sheet-save');
      expect(wear.todaysEntries.single.outfitId, outfit.id);
      expect(find.byKey(const ValueKey('detail-last-worn')), findsOneWidget);
    });

    testWidgets('garment detail: usage section and single-item wear',
        (tester) async {
      await seed(tester);
      final coat = wear.wardrobeById!['coat1']!;
      await pump(
        tester,
        ClothingItemEditorScreen(
          ownerId: 'demo',
          repository: wardrobeRepo,
          images: _NoImages(),
          existing: coat,
          wearHistoryController: wear,
        ),
      );
      await tester
          .ensureVisible(find.byKey(const ValueKey('garment-usage-section')));
      expect(find.text('Bu parçayı henüz giymedin.'), findsOneWidget);
      await tapKey(tester, 'garment-wear-today');
      // Outerwear is not preselected for the laundry.
      expect(
          tester
              .widget<CheckboxListTile>(
                  find.byKey(const ValueKey('wear-dirty-coat1')))
              .value,
          isFalse);
      await tapKey(tester, 'wear-sheet-save');
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(wear.todaysEntries.single.source, WearSource.singleItem);
      expect(find.byKey(const ValueKey('garment-usage-total')), findsOneWidget);
      expect(find.text('1'), findsWidgets);
    });

    testWidgets('home summary: empty day, then today\'s outfit',
        (tester) async {
      await seed(tester);
      await pump(tester,
          Scaffold(body: HomeUsageSummary(controller: wear, ownerId: 'demo')));
      expect(find.text('Bugün ne giydin?'), findsOneWidget);
      expect(find.text('Kullanım Geçmişine Git'), findsOneWidget);
      await tester.runAsync(() => wear.recordWear(
            draft: WearDraft(items: [
              wear.wardrobeById!['top1']!,
              wear.wardrobeById!['bottom1']!
            ], outfitName: 'Cuma', source: WearSource.saved),
            entryId: 'w1',
          ));
      await tester.pumpAndSettle();
      expect(find.text('Bugün: Cuma'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-usage-month')), findsOneWidget);
      // 2 of 7 garments worn in the last 30 days.
      expect(find.text('%29'), findsOneWidget);
    });
  });

  group('history screen', () {
    List<WearHistoryEntry> history() {
      final items = {for (final i in basicWardrobe()) i.id: i};
      return [
        wearEntry('w1', [items['top1']!, items['bottom1']!, items['shoe1']!],
            notes: 'Ofis'),
        wearEntry('w2', [items['dress1']!, items['shoe1']!],
            day: DateTime(2026, 12, 12)),
        wearEntry('w3', [items['coat1']!], day: DateTime(2026, 12, 2)),
        wearEntry('w4', [items['top2']!, items['bottom1']!],
            day: DateTime(2026, 11, 2)),
      ];
    }

    testWidgets('list groups by day: Bugün, Dün, dates', (tester) async {
      await seed(tester, entries: history());
      await pump(
          tester, WearHistoryScreen(controller: wear, images: _NoImages()));
      expect(find.text('Bugün'), findsOneWidget);
      expect(find.text('Dün'), findsOneWidget);
      expect(find.text('2 Aralık 2026, Çarşamba'), findsOneWidget);
      expect(find.text('Ofis'), findsOneWidget);
      expect(find.byKey(const ValueKey('wear-entry-w4')), findsOneWidget);
    });

    testWidgets('filters: last 7 days and a garment', (tester) async {
      await seed(tester, entries: history());
      await pump(
          tester, WearHistoryScreen(controller: wear, images: _NoImages()));
      await tapKey(tester, 'wear-filter-7');
      expect(find.byKey(const ValueKey('wear-entry-w1')), findsOneWidget);
      expect(find.byKey(const ValueKey('wear-entry-w3')), findsNothing);
      await tapKey(tester, 'wear-filter-garment');
      await tapKey(tester, 'wear-filter-garment-bottom1');
      expect(find.byKey(const ValueKey('wear-entry-w1')), findsOneWidget);
      expect(find.byKey(const ValueKey('wear-entry-w4')), findsOneWidget);
      expect(find.byKey(const ValueKey('wear-entry-w2')), findsNothing);
    });

    testWidgets('calendar: markers, Turkish month, previous month',
        (tester) async {
      await seed(tester, entries: history());
      await pump(
          tester, WearHistoryScreen(controller: wear, images: _NoImages()));
      await tester.tap(find.text('Takvim'));
      await tester.pumpAndSettle();
      expect(find.text('Aralık 2026'), findsOneWidget);
      expect(find.text('Pzt'), findsOneWidget);
      expect(find.byKey(const ValueKey('wear-calendar-marker-2026-12-13')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('wear-calendar-marker-2026-12-02')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey('wear-calendar-entry-w1')), findsOneWidget);
      // No future months.
      expect(
          tester
              .widget<IconButton>(
                  find.byKey(const ValueKey('wear-calendar-next')))
              .onPressed,
          isNull);
      await tapKey(tester, 'wear-calendar-day-2026-12-12');
      expect(
          find.byKey(const ValueKey('wear-calendar-entry-w2')), findsOneWidget);
      await tapKey(tester, 'wear-calendar-prev');
      expect(find.text('Kasım 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('wear-calendar-marker-2026-11-02')),
          findsOneWidget);
    });

    testWidgets('detail: edit note, delete keeps garments', (tester) async {
      await seed(tester, entries: history());
      await pump(
          tester, WearHistoryScreen(controller: wear, images: _NoImages()));
      await tapKey(tester, 'wear-entry-w2');
      expect(find.text('Yazlık elbise'), findsOneWidget);
      await tapKey(tester, 'wear-detail-edit-notes');
      await tester.enterText(
          find.byKey(const ValueKey('wear-detail-notes-field')), 'Düğün');
      await tapKey(tester, 'wear-detail-notes-save');
      expect(find.text('Düğün'), findsOneWidget);

      await tapKey(tester, 'wear-detail-delete');
      await tapKey(tester, 'wear-detail-delete-confirm');
      expect(find.byKey(const ValueKey('wear-entry-w2')), findsNothing);
      expect(wear.wardrobeById!.containsKey('dress1'), isTrue);
    });

    testWidgets('deleted garments stay visible in the record', (tester) async {
      await seed(tester, entries: history());
      await tester.runAsync(() async {
        await wardrobeRepo.deleteItem('demo', 'coat1');
        await wear.refresh();
      });
      await pump(
          tester, WearHistoryScreen(controller: wear, images: _NoImages()));
      await tapKey(tester, 'wear-entry-w3');
      expect(find.text('Bej trençkot'), findsOneWidget);
      expect(find.textContaining('dolabından silinmiş'), findsOneWidget);
    });

    testWidgets('empty state', (tester) async {
      await seed(tester);
      await pump(
          tester, WearHistoryScreen(controller: wear, images: _NoImages()));
      expect(find.byKey(const ValueKey('wear-history-empty')), findsOneWidget);
    });
  });
}

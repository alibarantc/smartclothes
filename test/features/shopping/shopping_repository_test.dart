import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/models/shopping_preferences.dart';
import 'package:smartclothes/features/shopping/repositories/firestore_shopping_repository.dart';
import 'package:smartclothes/features/shopping/repositories/local_shopping_repository.dart';
import 'package:smartclothes/features/shopping/repositories/shopping_repository.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/repositories/firestore_style_box_repository.dart';
import 'package:smartclothes/features/style_box/repositories/local_style_box_repository.dart';
import 'package:smartclothes/features/style_box/repositories/style_box_repository.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/repositories/firestore_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/local_wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';

import '../style_box/style_box_fakes.dart';

/// Same details with a few changes (all fields are explicit in the model).
ShoppingListItem edit(
  ShoppingListItem item, {
  String? name,
  String? color,
  int? target,
  ShoppingPriority? priority,
}) =>
    item.withDetails(
      name: name ?? item.name,
      category: item.category,
      preferredColor: color ?? item.preferredColor,
      preferredSize: item.preferredSize,
      preferredBrand: item.preferredBrand,
      preferredRetailerId: item.preferredRetailerId,
      targetPriceMinor: target ?? item.targetPriceMinor,
      priority: priority ?? item.priority,
      notes: item.notes,
      updatedAt: item.updatedAt,
    );

typedef Repos = (ShoppingRepository, StyleBoxRepository, WardrobeRepository);

final _clockTime = DateTime.utc(2026, 12, 14, 9);
DateTime _clock() => _clockTime;
DateTime _localNoon() => DateTime(2026, 12, 14, 12);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  controllerTests();
  runContract('Local', () async {
    SharedPreferences.setMockInitialValues({});
    return (
      const LocalShoppingRepository(clock: _clock),
      const LocalStyleBoxRepository(clock: _clock),
      const LocalWardrobeRepository(),
    );
  });
  runContract('Firestore', () async {
    final db = FakeFirebaseFirestore();
    return (
      FirestoreShoppingRepository(firestore: db, clock: _clock),
      FirestoreStyleBoxRepository(firestore: db, clock: _clock),
      FirestoreWardrobeRepository(firestore: db),
    );
  });

  test('#17 local wishlist data opens with defaults and keeps old fields',
      () async {
    SharedPreferences.setMockInitialValues({
      LocalStyleBoxRepository.storageKey('demo'): jsonEncode({
        'wishlist': [
          {
            'ownerId': 'demo',
            'templateId': 'acc-belt',
            'createdAt': 1000,
            'updatedAt': 1000,
          },
        ],
        'feedback': [],
      }),
    });
    const repo = LocalShoppingRepository(clock: _clock);
    final data = await repo.load('demo', month: '2026-12');
    expect(data.items.single.id, 'acc-belt');
    expect(data.items.single.status, ShoppingStatus.wishlist);
    expect(data.items.single.name, clothingTemplatesById['acc-belt']!.name);
    // Stil Kutusu still sees it.
    final box = await const LocalStyleBoxRepository(clock: _clock).load('demo');
    expect(box.wishlist.keys, ['acc-belt']);
  });

  test('#17 Firestore wishlist docs open with defaults', () async {
    final db = FakeFirebaseFirestore();
    await db.doc('users/u1/styleBoxWishlist/shoe-loafer').set({
      'ownerId': 'u1',
      'templateId': 'shoe-loafer',
      'createdAt': 1000,
      'updatedAt': 1000,
    });
    final repo = FirestoreShoppingRepository(firestore: db, clock: _clock);
    final item = (await repo.load('u1', month: '2026-12')).items.single;
    expect(item.id, 'shoe-loafer');
    expect(item.currencyCode, 'TRY');
    expect(item.priority, ShoppingPriority.normal);
    // First edit upgrades the record.
    await repo.updateItem(
        edit(item, priority: ShoppingPriority.high, target: 125050));
    final raw =
        (await db.doc('users/u1/styleBoxWishlist/shoe-loafer').get()).data()!;
    expect(raw['status'], 'wishlist');
    expect(raw['priority'], 'high');
    expect(raw['targetPriceMinor'], 125050);
    expect(raw['createdAt'], 1000);
  });

  test('errors surface for a missing Firebase connection', () async {
    const repo = FirestoreShoppingRepository(firestore: null);
    await expectLater(
        repo.load('demo', month: '2026-12'), throwsA(isA<StateError>()));
  });
}

void controllerTests() {
  group('ShoppingController', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    // The repository and the controller share one clock, as in the app.
    ShoppingController controller() => ShoppingController(
          repositoryResolver: () =>
              const LocalShoppingRepository(clock: _localNoon),
          styleBox: StyleBoxController(
              repositoryResolver: () =>
                  const LocalStyleBoxRepository(clock: _clock),
              wardrobeResolver: () => const LocalWardrobeRepository()),
          clock: _localNoon,
        );

    test('loads, summarizes and guards double purchases', () async {
      final c = controller();
      await c.initialize('demo');
      expect(c.status, ShoppingLoadStatus.ready);
      await c.addTemplate('acc-belt');
      final item = c.itemById('acc-belt')!;
      await c.updateItem(edit(item, target: 80000));
      await c.setMonthlyBudget(100000);
      expect(c.summary.plannedMinor, 80000);
      expect(c.itemsWithinBudget, 1);
      final details = PurchaseDetails(
          purchasedAt: DateTime(2026, 12, 14, 11), actualPriceMinor: 75000);
      final a = c.markPurchased('acc-belt', details);
      final b = c.markPurchased('acc-belt', details);
      expect(identical(a, b), isTrue);
      await a;
      expect(c.summary.spentMinor, 75000);
      expect(c.summary.plannedMinor, 0);
      expect(c.summary.remainingMinor, 25000);
      await c.loadPurchases();
      expect(c.purchaseHistory.single.id, 'acc-belt');
      await c.cancelPurchase('acc-belt');
      expect(c.summary.spentMinor, 0);
      expect(c.purchaseHistory, isEmpty);
      c.dispose();
    });

    test('a purchase retried after it finished is not counted twice',
        () async {
      final c = controller();
      await c.initialize('demo');
      await c.addTemplate('acc-belt');
      await c.setMonthlyBudget(100000);
      final details = PurchaseDetails(
          purchasedAt: DateTime(2026, 12, 14, 11), actualPriceMinor: 75000);
      final first = await c.markPurchased('acc-belt', details);
      final retry = await c.markPurchased('acc-belt', details);
      expect(retry.id, first.id);
      expect(c.summary.spentMinor, 75000);
      await c.loadPurchases();
      expect(c.purchaseHistory.map((p) => p.id), ['acc-belt']);
      // A fresh controller (app restart) reads one stored purchase too.
      final restarted = controller();
      await restarted.initialize('demo');
      expect(restarted.summary.spentMinor, 75000);
      await restarted.loadPurchases();
      expect(restarted.purchaseHistory, hasLength(1));
      c.dispose();
      restarted.dispose();
    });

    test('switching accounts clears the previous user\'s data', () async {
      final c = controller();
      await c.initialize('demo');
      await c.addManual(name: 'Bere', targetPriceMinor: 5000);
      expect(c.items, hasLength(1));
      await c.initialize('other');
      expect(c.items, isEmpty);
      expect(c.ownerId, 'other');
      await c.initialize(null);
      expect(c.status, ShoppingLoadStatus.unavailable);
      expect(c.items, isEmpty);
      c.dispose();
    });

    test('load errors show a retryable error state', () async {
      var fail = true;
      final c = ShoppingController(
        repositoryResolver: () => _FlakyRepo(() => fail),
        styleBox: StyleBoxController(
            repositoryResolver: () =>
                const LocalStyleBoxRepository(clock: _clock),
            wardrobeResolver: () => const LocalWardrobeRepository()),
      );
      await c.initialize('demo');
      expect(c.status, ShoppingLoadStatus.error);
      fail = false;
      await c.refresh();
      expect(c.status, ShoppingLoadStatus.ready);
      c.dispose();
    });
  });
}

void runContract(String name, Future<Repos> Function() setup) {
  group('$name shopping repository', () {
    late ShoppingRepository repo;
    late StyleBoxRepository styleBox;
    late WardrobeRepository wardrobe;

    setUp(() async {
      (repo, styleBox, wardrobe) = await setup();
      for (final g in [...fullWardrobe(), ...fullWardrobe(owner: 'bob')]) {
        await wardrobe.saveItem(g);
      }
    });

    ShoppingListItem manual(String id, {String owner = 'demo'}) =>
        ShoppingListItem(
          id: id,
          ownerId: owner,
          name: 'Yağmur botu',
          category: ClothingCategory.shoes,
          targetPriceMinor: 150000,
          createdAt: _clockTime,
          updatedAt: _clockTime,
        );

    test('template items: one per template, shared with Stil Kutusu', () async {
      final a = await repo.addTemplateItem('demo', 'top-white-basic-tee');
      final b = await repo.addTemplateItem('demo', 'top-white-basic-tee');
      expect(b.createdAt, a.createdAt);
      await styleBox.addToWishlist('demo', 'top-white-basic-tee');
      final data = await repo.load('demo', month: '2026-12');
      expect(data.items.map((i) => i.id), ['top-white-basic-tee']);
      expect(
          (await styleBox.load('demo')).wishlist.keys, ['top-white-basic-tee']);
    });

    test('manual items: create, duplicate-safe, edit, priority, delete',
        () async {
      final item = await repo.addManualItem(manual('manual-abc123def'));
      await repo.addManualItem(manual('manual-abc123def'));
      var data = await repo.load('demo', month: '2026-12');
      expect(data.items, hasLength(1));
      expect(item.templateId, isNull);
      // Stil Kutusu ignores manual items.
      expect((await styleBox.load('demo')).wishlist, isEmpty);
      final edited = await repo.updateItem(edit(item,
          name: 'Lacivert yağmur botu',
          color: 'lacivert',
          target: 99990,
          priority: ShoppingPriority.high));
      expect(edited.name, 'Lacivert yağmur botu');
      expect(edited.priority, ShoppingPriority.high);
      expect(edited.targetPriceMinor, 99990);
      expect(edited.createdAt, item.createdAt);
      await repo.deleteItem('demo', item.id);
      data = await repo.load('demo', month: '2026-12');
      expect(data.items, isEmpty);
      await expectLater(repo.addManualItem(manual('not-manual')),
          throwsA(isA<ShoppingValidationException>()));
    });

    test('status changes; purchase is idempotent and can be undone', () async {
      await repo.addTemplateItem('demo', 'acc-scarf');
      await repo.setStatus('demo', 'acc-scarf', ShoppingStatus.researching);
      final details = PurchaseDetails(
          purchasedAt: DateTime.utc(2026, 12, 10),
          actualPriceMinor: 45050,
          retailerId: 'koton',
          size: 'M');
      final first = await repo.markPurchased('demo', 'acc-scarf', details);
      final again = await repo.markPurchased(
          'demo',
          'acc-scarf',
          PurchaseDetails(
              purchasedAt: DateTime.utc(2026, 12, 11),
              actualPriceMinor: 99999));
      expect(first.status, ShoppingStatus.purchased);
      expect(again.actualPriceMinor, 45050); // not recorded twice
      expect(again.purchasedAt, first.purchasedAt);
      expect(first.preferredRetailerId, 'koton');
      await expectLater(
          repo.setStatus('demo', 'acc-scarf', ShoppingStatus.dropped),
          throwsA(isA<ShoppingValidationException>()));
      final page = await repo.listPurchases('demo');
      expect(page.items.map((i) => i.id), ['acc-scarf']);
      final undone = await repo.cancelPurchase('demo', 'acc-scarf');
      expect(undone.status, ShoppingStatus.wishlist);
      expect(undone.actualPriceMinor, isNull);
      expect(undone.purchasedAt, isNull);
      expect((await repo.listPurchases('demo')).items, isEmpty);
    });

    test('invalid purchases are rejected', () async {
      await repo.addTemplateItem('demo', 'acc-bag');
      for (final d in [
        PurchaseDetails(purchasedAt: _clockTime, actualPriceMinor: -1),
        PurchaseDetails(purchasedAt: _clockTime.add(const Duration(days: 2))),
      ]) {
        await expectLater(repo.markPurchased('demo', 'acc-bag', d),
            throwsA(isA<ShoppingValidationException>()));
      }
      await expectLater(
          repo.markPurchased(
              'demo', 'ghost', PurchaseDetails(purchasedAt: _clockTime)),
          throwsA(isA<ShoppingItemNotFoundException>()));
    });

    test('linking: own garments only; deleting the record keeps it', () async {
      await repo.addTemplateItem('demo', 'top-polo');
      await repo.markPurchased(
          'demo', 'top-polo', PurchaseDetails(purchasedAt: _clockTime));
      await expectLater(repo.linkGarment('demo', 'top-polo', 'ghost'),
          throwsA(isA<ShoppingValidationException>()));
      final linked = await repo.linkGarment('demo', 'top-polo', 't1');
      expect(linked.linkedClothingItemId, 't1');
      // "Zaten sahibim" from Stil Kutusu keeps a record with shopping data.
      await styleBox.setFeedback(
          'demo', 'top-polo', StyleBoxFeedbackType.alreadyOwned,
          linkedClothingItemId: 't1');
      // …and removing it from the Stil Kutusu wishlist keeps the purchase.
      await styleBox.removeFromWishlist('demo', 'top-polo');
      var data = await repo.load('demo', month: '2026-12');
      expect(data.items.single.status, ShoppingStatus.purchased);
      await repo.deleteItem('demo', 'top-polo');
      data = await repo.load('demo', month: '2026-12');
      expect(data.items, isEmpty);
      expect(
          (await wardrobe.listItems('demo')).map((g) => g.id), contains('t1'));
    });

    test('plain wishlist entries are still removed by "hide"', () async {
      await repo.addTemplateItem('demo', 'acc-beanie');
      await styleBox.setFeedback(
          'demo', 'acc-beanie', StyleBoxFeedbackType.notInterested);
      expect((await repo.load('demo', month: '2026-12')).items, isEmpty);
    });

    test('dropped items come back through Stil Kutusu', () async {
      await repo.addTemplateItem('demo', 'outer-trench');
      await repo.setStatus('demo', 'outer-trench', ShoppingStatus.dropped);
      expect((await styleBox.load('demo')).wishlist['outer-trench']!.isActive,
          isFalse);
      await styleBox.addToWishlist('demo', 'outer-trench');
      final item = (await repo.load('demo', month: '2026-12')).items.single;
      expect(item.status, ShoppingStatus.wishlist);
    });

    test('preferences and monthly budgets', () async {
      const prefs = ShoppingPreferences(
        preferredRetailerIds: ['trendyol', 'hm'],
        department: ShoppingDepartment.unspecified,
        topSize: 'M',
        shoeSize: '42',
        monthlyBudgetMinor: 300000,
      );
      await repo.savePreferences('demo', prefs);
      final budget = await repo.setMonthlyBudget('demo', '2026-12', 250000);
      expect(budget!.limitMinor, 250000);
      var data = await repo.load('demo', month: '2026-12');
      expect(data.preferences.preferredRetailerIds, ['trendyol', 'hm']);
      expect(data.preferences.shoeSize, '42');
      expect(data.monthBudget!.limitMinor, 250000);
      expect((await repo.load('demo', month: '2027-01')).monthBudget, isNull);
      await repo.setMonthlyBudget('demo', '2026-12', null);
      data = await repo.load('demo', month: '2026-12');
      expect(data.monthBudget, isNull);
      await expectLater(repo.setMonthlyBudget('demo', '2026-13', 1),
          throwsA(isA<ShoppingValidationException>()));
      await expectLater(repo.setMonthlyBudget('demo', '2026-12', -1),
          throwsA(isA<ShoppingValidationException>()));
    });

    test('accounts never see each other\'s data', () async {
      await repo.addTemplateItem('demo', 'acc-belt');
      await repo.savePreferences(
          'demo', const ShoppingPreferences(topSize: 'L'));
      final bob = await repo.load('bob', month: '2026-12');
      expect(bob.items, isEmpty);
      expect(bob.preferences.topSize, isNull);
    });

    test('purchase history is paged, newest first', () async {
      final ids = [
        'top-gray-tee',
        'top-polo',
        'acc-belt',
        'acc-bag',
        'acc-scarf'
      ];
      for (var i = 0; i < ids.length; i++) {
        await repo.addTemplateItem('demo', ids[i]);
        await repo.markPurchased('demo', ids[i],
            PurchaseDetails(purchasedAt: DateTime.utc(2026, 12, 1 + i)));
      }
      final first = await repo.listPurchases('demo', limit: 2);
      expect(first.items.map((i) => i.id), ['acc-scarf', 'acc-bag']);
      final second =
          await repo.listPurchases('demo', limit: 2, after: first.nextCursor);
      expect(second.items.map((i) => i.id), ['acc-belt', 'top-polo']);
      final third =
          await repo.listPurchases('demo', limit: 2, after: second.nextCursor);
      expect(third.items.map((i) => i.id), ['top-gray-tee']);
      expect(third.nextCursor, isNull);
    });

    test('purchase pages include every item sharing a timestamp', () async {
      final date = DateTime.utc(2026, 12, 10);
      final ids = List.generate(15, (i) => 'manual-tie${100 + i}');
      for (final id in ids) {
        await repo.addManualItem(manual(id));
        await repo.markPurchased(
            'demo', id, PurchaseDetails(purchasedAt: date));
      }

      final seen = <String>[];
      (int, String)? cursor;
      for (var i = 0; i < 8; i++) {
        final page = await repo.listPurchases('demo', limit: 2, after: cursor);
        seen.addAll(page.items.map((item) => item.id));
        cursor = page.nextCursor;
        if (cursor == null) break;
      }
      expect(seen, ids.reversed.toList());
      expect(cursor, isNull);
    });
  });
}

class _FlakyRepo extends LocalShoppingRepository {
  _FlakyRepo(this.fail);

  final bool Function() fail;

  @override
  Future<ShoppingData> load(String ownerId, {required String month}) {
    if (fail()) return Future.error(Exception('offline'));
    return super.load(ownerId, month: month);
  }
}

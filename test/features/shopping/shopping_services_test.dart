import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/shopping/data/retailer_catalog.dart';
import 'package:smartclothes/features/shopping/models/retailer.dart';
import 'package:smartclothes/features/shopping/models/shopping_budget.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/models/shopping_preferences.dart';
import 'package:smartclothes/features/shopping/models/shopping_search_query.dart';
import 'package:smartclothes/features/shopping/services/retailer_search_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_budget_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_link_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_priority_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_query_builder.dart';
import 'package:smartclothes/features/shopping/services/shopping_safety_service.dart';
import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/services/style_box_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

import '../style_box/style_box_fakes.dart';

final _t0 = DateTime.utc(2026, 12, 1, 9);

ShoppingListItem listItem(
  String id, {
  String owner = 'demo',
  String? templateId,
  String name = 'Ürün',
  ClothingCategory? category = ClothingCategory.tops,
  int? target,
  int? actual,
  String currency = 'TRY',
  ShoppingPriority priority = ShoppingPriority.normal,
  ShoppingStatus status = ShoppingStatus.wishlist,
  DateTime? purchasedAt,
  String? linked,
  DateTime? createdAt,
}) =>
    ShoppingListItem(
      id: id,
      ownerId: owner,
      templateId: templateId,
      name: name,
      category: category,
      targetPriceMinor: target,
      actualPriceMinor: actual,
      currencyCode: currency,
      priority: priority,
      status: status,
      purchasedAt: purchasedAt,
      linkedClothingItemId: linked,
      createdAt: createdAt ?? _t0,
      updatedAt: createdAt ?? _t0,
    );

void main() {
  group('retailer catalog', () {
    test('every enabled retailer uses an exact HTTPS host and no filters', () {
      expect(retailerCatalog.map((r) => r.id).toSet().length,
          retailerCatalog.length);
      for (final r in retailerCatalog) {
        expect(r.officialDomain, isNot(contains('/')));
        expect(Uri.https(r.officialDomain, r.homePath).scheme, 'https');
        expect(r.supportsPriceFilter || r.supportsColorFilter, isFalse);
        expect(r.supportsSizeFilter, isFalse);
        expect(r.supportedCountryCodes, contains('TR'));
        expect(r.verificationNote, isNotEmpty);
        if (r.supportsSearch) {
          expect(r.searchPath, isNotNull);
          expect(r.searchQueryParameter, isNotNull);
        }
      }
      // Unverified retailers never claim search.
      for (final id in ['defacto', 'mavi', 'mango', 'boyner', 'nike']) {
        expect(retailersById[id]!.supportsSearch, isFalse, reason: id);
      }
      expect(retailersById['decathlon']!.isEnabled, isFalse);
    });

    test('retailers follow category support and favourites first', () {
      const service = RetailerSearchService();
      final shoes = service.retailersFor(ClothingCategory.shoes);
      expect(shoes.map((r) => r.id), contains('nike'));
      final dresses = service.retailersFor(ClothingCategory.dresses);
      expect(dresses.map((r) => r.id), isNot(contains('nike')));
      expect(dresses.map((r) => r.id), isNot(contains('decathlon')));
      final ordered = service.retailersFor(ClothingCategory.tops,
          preferences:
              const ShoppingPreferences(preferredRetailerIds: ['koton', 'hm']));
      expect(ordered.take(2).map((r) => r.id), ['koton', 'hm']);
      expect(service.retailersFor(ClothingCategory.tops, countryCode: 'DE'),
          isEmpty);
    });
  });

  group('query builder', () {
    const builder = ShoppingQueryBuilder();
    final tee = clothingTemplatesById['top-white-basic-tee']!;

    test('uses only template facts and explicit choices', () {
      expect(builder.forTemplate(tee).text, 'Beyaz basic tişört');
      // No fabric or gender is ever guessed.
      expect(builder.forTemplate(tee).text, isNot(contains('pamuk')));
      expect(builder.forTemplate(tee).text.toLowerCase(),
          isNot(anyOf(contains('kadın'), contains('erkek'))));
      final explicit = builder.forTemplate(tee,
          preferences: const ShoppingPreferences(
              department: ShoppingDepartment.women,
              fit: FitPreference.oversize),
          brand: 'Koton');
      expect(explicit.text, 'Koton kadın Beyaz basic tişört oversize');
      expect(
          builder
              .forTemplate(tee,
                  preferences: const ShoppingPreferences(
                      department: ShoppingDepartment.unspecified))
              .text,
          'Beyaz basic tişört');
    });

    test('waterproof outerwear mentions it; fit only for tops/bottoms', () {
      final raincoat = clothingTemplatesById['outer-raincoat']!;
      expect(builder.forTemplate(raincoat).text, contains('su geçirmez'));
      final boots = clothingTemplatesById['shoe-black-boots']!;
      expect(
          builder
              .forTemplate(boots,
                  preferences:
                      const ShoppingPreferences(fit: FitPreference.slim))
              .text,
          isNot(contains('slim')));
    });

    test('normalizes whitespace, repeats, control characters and length', () {
      expect(ShoppingQueryBuilder.normalize('  siyah   Siyah\tbot  '),
          'siyah bot');
      expect(ShoppingQueryBuilder.normalize('İnce ince gömlek'), 'İnce gömlek');
      expect(ShoppingQueryBuilder.normalize('a<b>{c}'), 'a b c');
      expect(ShoppingQueryBuilder.normalize('   '), '');
      final long = ShoppingQueryBuilder.normalize(
          List.generate(40, (i) => 'kelime$i').join(' '));
      expect(long.length, lessThanOrEqualTo(ShoppingSearchQuery.maxLength));
      expect(long.endsWith(' '), isFalse);
      expect(
          builder
              .forText('yağmur botu',
                  color: 'lacivert',
                  brand: null,
                  preferences: const ShoppingPreferences())
              .text,
          'lacivert yağmur botu');
    });
  });

  group('links', () {
    const provider = DirectRetailerLinkProvider();
    final trendyol = retailersById['trendyol']!;

    test('search URLs are HTTPS on the official host with encoded text', () {
      final link = provider.searchLink(
          trendyol, const ShoppingSearchQuery('Beyaz gömlek & şık'));
      expect(link.uri.toString(),
          'https://www.trendyol.com/sr?q=Beyaz+g%C3%B6mlek+%26+%C5%9F%C4%B1k');
      expect(link.isSearch, isTrue);
      expect(link.affiliateDisclosure, isNull);
      expect(
          provider
              .searchLink(
                  retailersById['koton']!, const ShoppingSearchQuery('kazak'))
              .uri
              .toString(),
          'https://www.koton.com/list/?search_text=kazak');
      expect(
          provider
              .searchLink(
                  retailersById['zara']!, const ShoppingSearchQuery('coat'))
              .uri
              .toString(),
          'https://www.zara.com/tr/en/search?searchTerm=coat');
    });

    test('the URL carries only the search text', () {
      final link = provider.searchLink(
          retailersById['hm']!, const ShoppingSearchQuery('siyah bot'));
      expect(link.uri.queryParameters.keys, ['q']);
      expect(link.uri.toString(), isNot(contains('demo')));
    });

    test('unverified retailers open the home page; empty search refused', () {
      final mavi = provider.searchLink(
          retailersById['mavi']!, const ShoppingSearchQuery('jean'));
      expect(mavi.isSearch, isFalse);
      expect(mavi.uri.toString(), 'https://www.mavi.com/');
      expect(mavi.uri.query, isEmpty);
      expect(
          () => provider.searchLink(trendyol, const ShoppingSearchQuery(' ')),
          throwsA(isA<UnsafeLinkException>()));
      const service = ShoppingLinkService();
      expect(service.linkFor(trendyol, const ShoppingSearchQuery('')).isSearch,
          isFalse);
    });

    test('disabled retailers and foreign hosts are refused', () {
      expect(() => provider.homeLink(retailersById['decathlon']!),
          throwsA(isA<UnsafeLinkException>()));
      const fake = Retailer(
        id: 'evil',
        displayName: 'Evil',
        kind: RetailerKind.fashion,
        officialDomain: 'evil.example.com',
        homePath: '/',
        linkMode: RetailerLinkMode.verifiedSearch,
        searchPath: '/s',
        searchQueryParameter: 'q',
        verificationNote: 'test',
        sortOrder: 1,
      );
      expect(() => provider.searchLink(fake, const ShoppingSearchQuery('x')),
          throwsA(isA<UnsafeLinkException>()));
    });

    test('safety: https only, exact host, no credentials or ports', () {
      const safety = ShoppingSafetyService();
      expect(
          safety
              .isSafeRetailerUri(Uri.parse('https://www.trendyol.com/sr?q=a')),
          isTrue);
      for (final bad in [
        'http://www.trendyol.com/sr?q=a',
        'https://trendyol.com.evil.io/',
        'https://user:pw@www.trendyol.com/',
        'https://www.trendyol.com:8443/',
        'javascript:alert(1)',
        'intent://www.trendyol.com#Intent;end',
        'https://www.trendyol.com/#frag',
      ]) {
        expect(safety.isSafeRetailerUri(Uri.parse(bad)), isFalse, reason: bad);
      }
    });

    test('safety: search text never carries personal data or URLs', () {
      const safety = ShoppingSafetyService();
      expect(safety.isSafeSearchText('siyah bot'), isTrue);
      expect(safety.isSafeSearchText('ali@example.com bot'), isFalse);
      expect(safety.isSafeSearchText('https://x.y'), isFalse);
      expect(safety.isSafeSearchText('41.0082, 28.9784'), isFalse);
      expect(
          safety.isSafeSearchText('bot uid-123456',
              privateValues: ['uid-123456']),
          isFalse);
    });

    test('affiliate is disabled by default and never changes the order', () {
      expect(AffiliateConfiguration.disabled.enabled, isFalse);
      expect(const DirectRetailerLinkProvider().affiliate.enabled, isFalse);
      const enabled = DirectRetailerLinkProvider(
        affiliate: AffiliateConfiguration(
          enabled: true,
          parametersByRetailer: {
            'hm': {'tag': 'example'}
          },
        ),
      );
      final link = enabled.searchLink(
          retailersById['hm']!, const ShoppingSearchQuery('bot'));
      expect(link.uri.queryParameters['tag'], 'example');
      expect(link.affiliateDisclosure, isNotNull);
      // Order is independent of any link provider.
      const service = RetailerSearchService();
      expect(service.retailersFor(ClothingCategory.tops).first.id, 'trendyol');
    });

    test('opening uses the injected opener and survives failures', () async {
      final opened = <Uri>[];
      final service = ShoppingLinkService(opener: (uri) async {
        opened.add(uri);
        return true;
      });
      final link = service.linkFor(
          retailersById['amazon-tr']!, const ShoppingSearchQuery('kemer'));
      expect(await service.open(link), isTrue);
      expect(opened.single.toString(), 'https://www.amazon.com.tr/s?k=kemer');
      final failing =
          ShoppingLinkService(opener: (_) async => throw Exception('no app'));
      expect(await failing.open(link), isFalse);
      final unsafe = RetailerLink(
          retailer: retailersById['amazon-tr']!,
          uri: Uri.parse('http://www.amazon.com.tr/'),
          isSearch: false);
      expect(await service.open(unsafe), isFalse);
      expect(opened, hasLength(1));
    });
  });

  group('money', () {
    test('Turkish amounts parse to kuruş', () {
      expect(ShoppingBudgetService.parseMinor('1.250,50'), 125050);
      expect(ShoppingBudgetService.parseMinor('1250'), 125000);
      expect(ShoppingBudgetService.parseMinor('1.250'), 125000);
      expect(ShoppingBudgetService.parseMinor('12,5 TL'), 1250);
      expect(ShoppingBudgetService.parseMinor('₺99,90'), 9990);
      expect(ShoppingBudgetService.parseMinor('12.50'), 1250);
      expect(ShoppingBudgetService.parseMinor('0'), 0);
      for (final bad in [
        '',
        '-5',
        'abc',
        '1,234,5',
        '12,345',
        '1.25.0',
        '100000000',
        '1e5'
      ]) {
        expect(() => ShoppingBudgetService.parseMinor(bad),
            throwsA(isA<MoneyFormatException>()),
            reason: bad);
      }
    });

    test('formatting is Turkish with TL', () {
      expect(ShoppingBudgetService.format(125050), '1.250,50 TL');
      expect(ShoppingBudgetService.format(240000), '2.400 TL');
      expect(ShoppingBudgetService.format(5), '0,05 TL');
      expect(ShoppingBudgetService.format(123456789), '1.234.567,89 TL');
      expect(ShoppingBudgetService.format(1000, currencyCode: 'EUR'), '10 EUR');
    });

    test('integer math never drifts', () {
      var total = 0;
      for (var i = 0; i < 10; i++) {
        total += ShoppingBudgetService.parseMinor('0,10');
      }
      expect(total, 100);
      expect(ShoppingBudgetService.format(total), '1 TL');
    });
  });

  group('budget summary', () {
    const service = ShoppingBudgetService();
    final now = DateTime(2026, 12, 14, 12);

    test('spent, planned, unknown prices and remaining', () {
      final s = service.summarize(
        now: now,
        defaultMonthlyBudgetMinor: 300000,
        items: [
          listItem('a', target: 100000),
          listItem('b', target: 140000),
          listItem('c', status: ShoppingStatus.researching),
          listItem('d', status: ShoppingStatus.researching),
          listItem('e',
              status: ShoppingStatus.purchased,
              actual: 50000,
              purchasedAt: DateTime(2026, 12, 2)),
          listItem('f',
              status: ShoppingStatus.purchased,
              purchasedAt: DateTime(2026, 12, 3)),
          listItem('g', status: ShoppingStatus.dropped, target: 99999),
        ],
      );
      expect(s.month, '2026-12');
      expect(s.spentMinor, 50000);
      expect(s.purchasedCount, 2);
      expect(s.purchasesWithoutPrice, 1);
      expect(s.plannedMinor, 240000);
      expect(s.plannedCount, 4);
      expect(s.plannedWithoutPrice, 2);
      expect(s.remainingMinor, 250000);
      expect(s.overBudgetMinor, 0);
      expect(
          ShoppingBudgetService.plannedSentence(s),
          '2 ürün için toplam 2.400 TL planlandı. 2 ürünün fiyatı henüz '
          'belirtilmedi.');
      expect(s.spentByCategory[ClothingCategory.tops], 50000);
    });

    test('planned totals count only prices in the budget currency', () {
      final summary = service.summarize(
        now: now,
        items: [
          listItem('try', target: 100000),
          listItem('eur', target: 5000, currency: 'EUR'),
          listItem('unknown'),
        ],
      );
      expect(summary.plannedMinor, 100000);
      expect(
        ShoppingBudgetService.plannedSentence(summary),
        '1 ürün için toplam 1.000 TL planlandı. '
        '1 ürünün fiyatı henüz belirtilmedi. '
        '1 ürünün fiyatı farklı para biriminde.',
      );
    });

    test('over budget is reported, never blocked', () {
      final s = service.summarize(
        now: now,
        monthBudget: const MonthlyBudget(month: '2026-12', limitMinor: 100000),
        items: [
          listItem('a', target: 80000),
          listItem('b',
              status: ShoppingStatus.purchased,
              actual: 60000,
              purchasedAt: DateTime(2026, 12, 5)),
        ],
      );
      expect(s.limitMinor, 100000);
      expect(s.remainingMinor, 40000);
      expect(s.overBudgetMinor, 40000);
    });

    test('month and year transitions use the local month', () {
      final items = [
        listItem('dec',
            status: ShoppingStatus.purchased,
            actual: 1000,
            purchasedAt: DateTime(2026, 12, 31, 23, 30)),
        listItem('jan',
            status: ShoppingStatus.purchased,
            actual: 2000,
            purchasedAt: DateTime(2027, 1, 1, 0, 10)),
      ];
      expect(
          service
              .summarize(items: items, now: DateTime(2026, 12, 31, 23, 59))
              .spentMinor,
          1000);
      final jan = service.summarize(
        items: items,
        now: DateTime(2027, 1, 2),
        // A December budget does not apply in January.
        monthBudget: const MonthlyBudget(month: '2026-12', limitMinor: 5000),
        defaultMonthlyBudgetMinor: 9000,
      );
      expect(jan.month, '2027-01');
      expect(jan.spentMinor, 2000);
      expect(jan.limitMinor, 9000);
      expect(monthKeyOf(DateTime(2027, 2, 3)), '2027-02');
    });

    test('a purchase is counted once; undo removes it; currencies apart', () {
      final purchase = listItem('p',
          status: ShoppingStatus.purchased,
          actual: 10000,
          purchasedAt: DateTime(2026, 12, 1, 12));
      var s = service.summarize(items: [purchase, purchase], now: now);
      expect(s.spentMinor, 10000);
      expect(s.plannedCount, 0);
      final undone = listItem('p', target: 12000);
      s = service.summarize(items: [undone], now: now);
      expect(s.spentMinor, 0);
      expect(s.plannedMinor, 12000);
      s = service.summarize(items: [
        listItem('eur', target: 5000, currency: 'EUR'),
        listItem('try', target: 7000),
      ], now: now);
      expect(s.plannedMinor, 7000);
      expect(s.otherCurrencyItems, 1);
    });

    test('unknown price is never "within budget"', () {
      final s = service.summarize(
          items: const [], now: now, defaultMonthlyBudgetMinor: 100000);
      expect(ShoppingBudgetService.fitsBudget(listItem('x'), s), isNull);
      expect(ShoppingBudgetService.fitsBudget(listItem('x', target: 50000), s),
          isTrue);
      expect(
          ShoppingBudgetService.fitsBudget(listItem('x', target: 50000), s,
              maxItemPriceMinor: 40000),
          isFalse);
      final noLimit = service.summarize(items: const [], now: now);
      expect(
          ShoppingBudgetService.fitsBudget(listItem('x', target: 1), noLimit),
          isNull);
    });

    test('items reject negative, oversized or foreign-currency data', () {
      for (final bad in [
        listItem('top-white-basic-tee',
            templateId: 'top-white-basic-tee', target: -1),
        listItem('manual-abcdef', target: maxAmountMinor + 1),
        listItem('manual-abcdef', currency: 'GBP'),
        listItem('manual-abcdef', status: ShoppingStatus.purchased),
        listItem('manual-abcdef', purchasedAt: DateTime(2026)),
        listItem('manual-abcdef', name: '  '),
        listItem('bad id'),
      ]) {
        expect(bad.validated, throwsA(isA<ShoppingValidationException>()));
      }
    });
  });

  group('priority and value', () {
    const priority = ShoppingPriorityService();
    const budgetService = ShoppingBudgetService();
    final result = const StyleBoxScoringService().run(StyleBoxInput(
      ownerId: 'demo',
      wardrobe: [
        item('t1', ClothingCategory.tops, color: 'beyaz', name: 'Beyaz tişört'),
        item('b1', ClothingCategory.bottoms, name: 'Siyah jean'),
        item('s1', ClothingCategory.shoes, name: 'Sneaker'),
      ],
      preferences: const StyleBoxPreferences(),
      now: styleNow,
    ));
    final budget = budgetService.summarize(
        items: const [], now: styleNow, defaultMonthlyBudgetMinor: 200000);

    test('weights sum to 100 and reuse Stil Kutusu components', () {
      expect(ShoppingPriorityWeights.all.values.fold<int>(0, (a, b) => a + b),
          100);
      final rec = result.ranked.first;
      final evaluated = priority.evaluate(
        listItem(rec.template.id, templateId: rec.template.id, target: 50000),
        styleBox: rec,
        budget: budget,
      );
      expect(evaluated.score, inInclusiveRange(0, 100));
      expect(evaluated.reasons, isNotEmpty);
      expect(evaluated.lowConfidence, isFalse);
    });

    test('missing data is not a penalty; user priority still counts', () {
      final high = priority.evaluate(
          listItem('manual-aaaaaa', priority: ShoppingPriority.high),
          budget: budget);
      final low = priority.evaluate(
          listItem('manual-bbbbbb', priority: ShoppingPriority.low),
          budget: budget);
      expect(high.score, 100);
      expect(low.score, 0);
      expect(high.lowConfidence, isTrue);
      expect(high.value.costPerNewOutfitMinor, isNull);
    });

    test('over-budget price lowers the score and says why', () {
      final rec = result.ranked.first;
      final cheap = priority.evaluate(
          listItem('a', templateId: rec.template.id, target: 10000),
          styleBox: rec,
          budget: budget);
      final pricey = priority.evaluate(
          listItem('a', templateId: rec.template.id, target: 900000),
          styleBox: rec,
          budget: budget);
      expect(pricey.score, lessThan(cheap.score));
      expect(pricey.reasons, contains('Bu ürün belirlediğin bütçeyi aşıyor.'));
    });

    test('a similar owned piece lowers priority and is shown', () {
      final withSimilar = result.ranked.firstWhere((r) => r.similar.isNotEmpty,
          orElse: () => result.ranked.first);
      final evaluated = priority.evaluate(
          listItem('x', templateId: withSimilar.template.id),
          styleBox: withSimilar,
          budget: budget);
      if (withSimilar.similar.isNotEmpty) {
        expect(evaluated.similarOwned, isNotEmpty);
        expect(evaluated.reasons.last, startsWith('Gardırobunda benzer'));
      }
    });

    test('cost per new outfit and per wear, without division by zero', () {
      var v = ShoppingPriorityService.valueOf(listItem('a', target: 120000),
          newOutfits: 4);
      expect(v.costPerNewOutfitMinor, 30000);
      v = ShoppingPriorityService.valueOf(listItem('a', target: 120000),
          newOutfits: 0);
      expect(v.costPerNewOutfitMinor, isNull);
      v = ShoppingPriorityService.valueOf(listItem('a'), newOutfits: 4);
      expect(v.costPerNewOutfitMinor, isNull);
      final worn = item('g', ClothingCategory.tops, wearCount: 3);
      v = ShoppingPriorityService.valueOf(
          listItem('a',
              status: ShoppingStatus.purchased,
              actual: 90000,
              purchasedAt: _t0),
          linked: worn);
      expect(v.costPerWearMinor, 30000);
      expect(v.wearCount, 3);
      final unworn = item('g', ClothingCategory.tops);
      v = ShoppingPriorityService.valueOf(
          listItem('a',
              status: ShoppingStatus.purchased,
              actual: 90000,
              purchasedAt: _t0),
          linked: unworn);
      expect(v.costPerWearMinor, isNull);
      expect(v.wearCount, 0);
    });

    test('sorting is deterministic', () {
      final recs = [
        for (final (id, p, price) in [
          ('b', ShoppingPriority.normal, 300),
          ('a', ShoppingPriority.normal, 300),
          ('c', ShoppingPriority.high, null),
          ('d', ShoppingPriority.low, 100),
        ])
          priority.evaluate(listItem(id, priority: p, target: price),
              budget: budgetService.summarize(items: const [], now: styleNow)),
      ];
      expect(
          ShoppingPriorityService.sort(recs, ShoppingSort.smart)
              .map((r) => r.item.id),
          ['c', 'a', 'b', 'd']);
      expect(
          ShoppingPriorityService.sort(recs, ShoppingSort.priceLowToHigh)
              .map((r) => r.item.id),
          ['d', 'a', 'b', 'c']);
      expect(
          ShoppingPriorityService.sort(recs, ShoppingSort.priceHighToLow)
              .map((r) => r.item.id),
          ['a', 'b', 'd', 'c']);
      expect(
          ShoppingPriorityService.sort(recs, ShoppingSort.manualPriority)
              .map((r) => r.item.id),
          ['c', 'a', 'b', 'd']);
    });
  });

  group('legacy #17 wishlist record', () {
    test('opens with defaults from the template', () {
      final item = ShoppingListItem.tryParse({
        'ownerId': 'demo',
        'templateId': 'shoe-loafer',
        'createdAt': 1,
        'updatedAt': 2,
      }, documentId: 'shoe-loafer')!;
      expect(item.id, 'shoe-loafer');
      expect(item.name, clothingTemplatesById['shoe-loafer']!.name);
      expect(item.category, ClothingCategory.shoes);
      expect(item.status, ShoppingStatus.wishlist);
      expect(item.priority, ShoppingPriority.normal);
      expect(item.currencyCode, 'TRY');
      expect(item.targetPriceMinor, isNull);
      expect(StyleBoxWishlistEntry.isPlainData(item.toJson()), isTrue);
    });
  });
}

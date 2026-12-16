// "Bu parçayı bul": store products are shown only when they are valid
// (known store, HTTPS link on its own domain, image rights, fresh price),
// at most five brands, and nothing is shown when there is no data.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/product_offers/models/product_offer.dart';
import 'package:smartclothes/features/product_offers/presentation/product_offers_section.dart';
import 'package:smartclothes/features/product_offers/repositories/product_offer_repository.dart';

final _now = DateTime.utc(2026, 12, 16, 12);

Map<String, dynamic> _doc({
  String brand = 'Marka A',
  String retailerId = 'trendyol',
  String url = 'https://www.trendyol.com/marka-a/bot-p-1',
  String? image = 'https://cdn.example.com/a.jpg',
  bool rights = true,
  int? price = 129990,
  DateTime? checked,
  int rank = 1,
  bool active = true,
  bool affiliate = false,
  bool sponsored = false,
}) =>
    {
      'templateId': 'shoes-boots-black',
      'active': active,
      'rank': rank,
      'retailerId': retailerId,
      'brand': brand,
      'title': 'Siyah deri bot',
      'productUrl': url,
      if (image != null) 'imageUrl': image,
      'imageRightsConfirmed': rights,
      if (price != null) 'priceMinor': price,
      'currency': 'TRY',
      'priceCheckedAt': checked ?? _now.subtract(const Duration(days: 1)),
      'isAffiliate': affiliate,
      'isSponsored': sponsored,
    };

ProductOffer _offer(String id, Map<String, dynamic> data) =>
    ProductOffer.fromMap(id, data)!;

class _ListRepo implements ProductOfferRepository {
  _ListRepo(this.offers);
  final List<ProductOffer> offers;
  @override
  Future<List<ProductOffer>> offersFor(String templateId) async => offers;
}

class _FailingRepo implements ProductOfferRepository {
  @override
  Future<List<ProductOffer>> offersFor(String templateId) =>
      Future.error(StateError('offline'));
}

void main() {
  group('validation', () {
    test('a complete document is accepted', () {
      final offer = _offer('o1', _doc());
      expect(offer.retailer.id, 'trendyol');
      expect(offer.imageUrl.toString(), 'https://cdn.example.com/a.jpg');
      expect(offer.priceAt(_now), 129990);
    });

    test('unknown, disabled or mismatched stores are rejected', () {
      expect(ProductOffer.fromMap('x', _doc(retailerId: 'nope')), isNull);
      // Link must be on the store's own domain…
      expect(
          ProductOffer.fromMap(
              'x', _doc(url: 'https://www.hepsiburada.com/bot')),
          isNull);
      // …over HTTPS, without tricks.
      expect(ProductOffer.fromMap('x', _doc(url: 'http://www.trendyol.com/a')),
          isNull);
      expect(
          ProductOffer.fromMap(
              'x', _doc(url: 'https://evil.example/www.trendyol.com')),
          isNull);
      expect(
          ProductOffer.fromMap(
              'x', _doc(url: 'https://user@www.trendyol.com/a')),
          isNull);
      expect(ProductOffer.fromMap('x', _doc(active: false)), isNull);
      expect(ProductOffer.fromMap('x', {..._doc(), 'brand': '  '}), isNull);
    });

    test('photos need confirmed rights and HTTPS', () {
      expect(_offer('o', _doc(rights: false)).imageUrl, isNull);
      expect(_offer('o', _doc(image: 'http://cdn.example.com/a.jpg')).imageUrl,
          isNull);
      expect(_offer('o', _doc(image: null)).imageUrl, isNull);
    });

    test('prices older than a week are not shown', () {
      final fresh =
          _offer('o', _doc(checked: _now.subtract(const Duration(days: 6))));
      final stale =
          _offer('o', _doc(checked: _now.subtract(const Duration(days: 8))));
      final future =
          _offer('o', _doc(checked: _now.add(const Duration(days: 1))));
      expect(fresh.priceAt(_now), 129990);
      expect(stale.priceAt(_now), isNull);
      expect(future.priceAt(_now), isNull);
      expect(_offer('o', _doc(price: null)).priceAt(_now), isNull);
    });
  });

  test('at most five offers, one per brand, in rank order', () {
    final offers = [
      for (var i = 0; i < 8; i++)
        _offer('o$i', _doc(brand: 'Marka ${i % 6}', rank: 8 - i)),
    ];
    final selected = selectOffers(offers);
    expect(selected, hasLength(5));
    expect(selected.map((o) => o.brand.toLowerCase()).toSet(), hasLength(5));
    final ranks = selected.map((o) => o.rank).toList();
    expect(ranks, [...ranks]..sort());
  });

  group('Firestore repository', () {
    test('reads active offers of the template, drops invalid ones', () async {
      final db = FakeFirebaseFirestore();
      final c = db.collection('productOffers');
      await c.doc('a').set({
        ..._doc(brand: 'A', rank: 2),
        'priceCheckedAt': Timestamp.fromDate(_now),
      });
      await c
          .doc('b')
          .set({..._doc(brand: 'B', rank: 1), 'priceCheckedAt': null});
      await c.doc('bad').set(_doc(brand: 'C', url: 'https://evil.example/x'));
      await c.doc('off').set(_doc(brand: 'D', active: false));
      await c.doc('other').set({..._doc(brand: 'E'), 'templateId': 'x'});
      final repo = FirestoreProductOfferRepository(db, clock: () => _now);
      final offers = await repo.offersFor('shoes-boots-black');
      expect(offers.map((o) => o.id), ['b', 'a']);
      expect(offers.last.priceAt(_now), 129990);
      expect(offers.first.priceAt(_now), isNull);
    });

    test('demo mode and signed-out sessions get no offers', () {
      final demo = AuthService()..enterDemoMode();
      expect(ProductOfferRepositoryFactory.forCurrentSession(authService: demo),
          isA<EmptyProductOfferRepository>());
      expect(
          ProductOfferRepositoryFactory.forCurrentSession(
              authService: AuthService()),
          isA<EmptyProductOfferRepository>());
    });
  });

  group('section', () {
    Future<List<Uri>> pump(WidgetTester tester, ProductOfferRepository repo,
        {bool openWorks = true}) async {
      final opened = <Uri>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProductOffersSection(
              templateId: 'shoes-boots-black',
              repository: repo,
              clock: () => _now,
              opener: (uri) async {
                opened.add(uri);
                return openWorks;
              },
              imageBuilder: (_, __) => const ColoredBox(color: Colors.grey),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return opened;
    }

    testWidgets('nothing is shown without offers or on errors', (tester) async {
      await pump(tester, _ListRepo(const []));
      expect(find.byKey(const ValueKey('product-offers')), findsNothing);
      await pump(tester, _FailingRepo());
      expect(find.byKey(const ValueKey('product-offers')), findsNothing);
    });

    testWidgets('cards show brand, price and store; tap opens the product',
        (tester) async {
      final offers = [
        _offer('a', _doc(brand: 'Marka A', sponsored: true)),
        _offer(
            'b',
            _doc(
                brand: 'Marka B',
                url: 'https://www.trendyol.com/marka-b/bot-p-2',
                checked: _now.subtract(const Duration(days: 30)))),
      ];
      final opened = await pump(tester, _ListRepo(offers));
      expect(find.text('Bu parçayı bul'), findsOneWidget);
      expect(find.text('Marka A'), findsOneWidget);
      expect(find.text('1.299,90 TL'), findsOneWidget);
      expect(find.text('Fiyat mağazada'), findsOneWidget);
      expect(find.text('Sponsorlu'), findsOneWidget);
      expect(find.textContaining('komisyon'), findsNothing); // no affiliate yet

      await tester.tap(find.byKey(const ValueKey('product-offer-b')));
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse('https://www.trendyol.com/marka-b/bot-p-2')]);
    });

    testWidgets('affiliate links are disclosed; failures are reported',
        (tester) async {
      await pump(tester, _ListRepo([_offer('a', _doc(affiliate: true))]),
          openWorks: false);
      expect(find.textContaining('komisyon alabiliriz'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('product-offer-a')));
      await tester.pumpAndSettle();
      expect(find.textContaining('açılamadı'), findsOneWidget);
    });
  });
}

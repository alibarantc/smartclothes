import 'package:smartclothes/features/shopping/data/retailer_catalog.dart';
import 'package:smartclothes/features/shopping/models/retailer.dart';
import 'package:smartclothes/features/shopping/services/shopping_safety_service.dart';

/// A real product a store offers for a Style Box suggestion ("Bu parçayı
/// bul"). Offers are entered by the app's owner (curated list, or later an
/// affiliate feed) in the Firestore `productOffers` collection; the app only
/// reads them and never invents products, prices or links.
///
/// A document is shown only when it passes [ProductOffer.fromMap]:
/// - the store is in the app's retailer catalog and enabled,
/// - the product link is HTTPS on exactly that store's official domain,
/// - the photo is shown only if `imageRightsConfirmed` is true (the owner
///   confirmed the store/brand allowed using it) and its URL is HTTPS,
/// - the price is shown only while it was checked within [priceMaxAge].
class ProductOffer {
  const ProductOffer({
    required this.id,
    required this.templateId,
    required this.retailer,
    required this.brand,
    required this.title,
    required this.productUrl,
    required this.rank,
    this.imageUrl,
    this.priceMinor,
    this.currency = 'TRY',
    this.priceCheckedAt,
    this.isAffiliate = false,
    this.isSponsored = false,
  });

  final String id;

  /// Style Box template this offer belongs to (e.g. `shoes-boots-black`).
  final String templateId;
  final Retailer retailer;
  final String brand;
  final String title;
  final Uri productUrl;

  /// Lower comes first.
  final int rank;

  /// Only set when the photo may be shown (see class notes).
  final Uri? imageUrl;
  final int? priceMinor;
  final String currency;
  final DateTime? priceCheckedAt;

  /// The link earns a commission (affiliate): the screen says so.
  final bool isAffiliate;

  /// The store paid to be listed: the card is labelled "Sponsorlu".
  final bool isSponsored;

  /// Prices older than this are not shown ("Fiyat mağazada").
  static const Duration priceMaxAge = Duration(days: 7);

  static const int maxTitleLength = 120;
  static const int maxBrandLength = 40;

  /// The price to show at [now], or `null` when unknown or out of date.
  int? priceAt(DateTime now) {
    final checked = priceCheckedAt;
    final price = priceMinor;
    if (price == null || checked == null) return null;
    final age = now.difference(checked);
    if (age.isNegative || age > priceMaxAge) return null;
    return price;
  }

  /// Parses and validates one Firestore document. Returns `null` for
  /// anything that must not be shown.
  static ProductOffer? fromMap(
    String id,
    Map<String, dynamic> data, {
    ShoppingSafetyService safety = const ShoppingSafetyService(),
  }) {
    if (data['active'] != true) return null;
    final templateId = _text(data['templateId'], 80);
    final brand = _text(data['brand'], maxBrandLength);
    final title = _text(data['title'], maxTitleLength);
    final retailer = retailersById[data['retailerId']];
    if (templateId == null || brand == null || title == null) return null;
    if (retailer == null || !retailer.isEnabled) return null;

    final productUrl = Uri.tryParse(
        data['productUrl'] is String ? data['productUrl'] as String : '');
    if (productUrl == null ||
        !safety.isSafeRetailerUri(productUrl) ||
        productUrl.host != retailer.officialDomain) {
      return null;
    }

    Uri? imageUrl;
    if (data['imageRightsConfirmed'] == true && data['imageUrl'] is String) {
      final uri = Uri.tryParse(data['imageUrl'] as String);
      if (uri != null &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty &&
          !uri.hasPort) {
        imageUrl = uri;
      }
    }

    final price = data['priceMinor'];
    final currency =
        data['currency'] is String ? data['currency'] as String : 'TRY';
    final checked = data['priceCheckedAt'];
    final checkedAt = checked is DateTime
        ? checked
        : checked is int
            ? DateTime.fromMillisecondsSinceEpoch(checked, isUtc: true)
            : null;
    final rank = data['rank'];

    return ProductOffer(
      id: id,
      templateId: templateId,
      retailer: retailer,
      brand: brand,
      title: title,
      productUrl: productUrl,
      rank: rank is int ? rank : 1000,
      imageUrl: imageUrl,
      priceMinor: price is int && price > 0 ? price : null,
      currency: currency == 'TRY' ? currency : 'TRY',
      priceCheckedAt: checkedAt,
      isAffiliate: data['isAffiliate'] == true,
      isSponsored: data['isSponsored'] == true,
    );
  }

  static String? _text(Object? value, int max) {
    if (value is! String) return null;
    final text = value.trim();
    if (text.isEmpty || text.length > max) return null;
    return text;
  }
}

/// Up to [limit] offers, each from a different brand, in rank order (then
/// brand name, so the order never changes between visits).
List<ProductOffer> selectOffers(Iterable<ProductOffer> offers,
    {int limit = 5}) {
  final sorted = offers.toList()
    ..sort((a, b) {
      final byRank = a.rank.compareTo(b.rank);
      if (byRank != 0) return byRank;
      final byBrand = a.brand.toLowerCase().compareTo(b.brand.toLowerCase());
      return byBrand != 0 ? byBrand : a.id.compareTo(b.id);
    });
  final brands = <String>{};
  final result = <ProductOffer>[];
  for (final offer in sorted) {
    if (result.length == limit) break;
    if (brands.add(offer.brand.toLowerCase())) result.add(offer);
  }
  return result;
}

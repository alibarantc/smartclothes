import 'package:smartclothes/features/shopping/models/retailer.dart';
import 'package:smartclothes/features/shopping/models/shopping_search_query.dart';
import 'package:smartclothes/features/shopping/services/shopping_safety_service.dart';
import 'package:url_launcher/url_launcher.dart' as launcher;

/// Future affiliate settings. Off by default; there is no affiliate
/// agreement today, so no tag or tracking parameter exists anywhere.
class AffiliateConfiguration {
  const AffiliateConfiguration({
    this.enabled = false,
    this.parametersByRetailer = const <String, Map<String, String>>{},
    this.disclosureText,
  });

  static const AffiliateConfiguration disabled = AffiliateConfiguration();

  final bool enabled;

  /// Retailer ID → extra query parameters from a signed agreement.
  final Map<String, Map<String, String>> parametersByRetailer;

  /// Shown to the user whenever an affiliate link is used.
  final String? disclosureText;
}

/// Where a retailer link goes and why.
class RetailerLink {
  const RetailerLink({
    required this.retailer,
    required this.uri,
    required this.isSearch,
    this.affiliateDisclosure,
  });

  final Retailer retailer;
  final Uri uri;

  /// `false` when only the official home page is opened.
  final bool isSearch;

  /// Non-null only when an affiliate parameter was added.
  final String? affiliateDisclosure;
}

class UnsafeLinkException implements Exception {
  const UnsafeLinkException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Builds retailer URLs. All links go through one provider, so a future
/// affiliate agreement changes only this place. Affiliate status never
/// affects suggestion scores or retailer order.
abstract class RetailerLinkProvider {
  RetailerLink searchLink(Retailer retailer, ShoppingSearchQuery query);
  RetailerLink homeLink(Retailer retailer);
}

/// Plain links: the retailer's own search page with the user's words, or
/// its home page. Nothing else (no UID, e-mail, IDs, location…).
class DirectRetailerLinkProvider implements RetailerLinkProvider {
  const DirectRetailerLinkProvider({
    this.affiliate = AffiliateConfiguration.disabled,
    this.safety = const ShoppingSafetyService(),
  });

  final AffiliateConfiguration affiliate;
  final ShoppingSafetyService safety;

  @override
  RetailerLink homeLink(Retailer retailer) =>
      _checked(retailer, Uri.https(retailer.officialDomain, retailer.homePath),
          isSearch: false);

  @override
  RetailerLink searchLink(Retailer retailer, ShoppingSearchQuery query) {
    if (!retailer.supportsSearch) return homeLink(retailer);
    final text = query.text.trim();
    if (text.isEmpty) {
      throw const UnsafeLinkException('Arama metni boş olamaz.');
    }
    final params = <String, String>{retailer.searchQueryParameter!: text};
    String? disclosure;
    final extra =
        affiliate.enabled ? affiliate.parametersByRetailer[retailer.id] : null;
    if (extra != null && extra.isNotEmpty) {
      params.addAll(extra);
      disclosure = affiliate.disclosureText ??
          'Bu bağlantı bir satış ortaklığı bağlantısıdır.';
    }
    final link = _checked(retailer,
        Uri.https(retailer.officialDomain, retailer.searchPath!, params),
        isSearch: true);
    return RetailerLink(
      retailer: retailer,
      uri: link.uri,
      isSearch: true,
      affiliateDisclosure: disclosure,
    );
  }

  RetailerLink _checked(Retailer retailer, Uri uri, {required bool isSearch}) {
    if (!retailer.isEnabled || !safety.isSafeRetailerUri(uri)) {
      throw const UnsafeLinkException('Bu mağaza bağlantısı açılamıyor.');
    }
    return RetailerLink(retailer: retailer, uri: uri, isSearch: isSearch);
  }
}

/// Opens a URL; injectable so tests never open real sites.
typedef UrlOpener = Future<bool> Function(Uri uri);

Future<bool> openInExternalBrowser(Uri uri) =>
    launcher.launchUrl(uri, mode: launcher.LaunchMode.externalApplication);

/// Opens retailer links after the user confirmed (never automatically).
class ShoppingLinkService {
  const ShoppingLinkService({
    this.provider = const DirectRetailerLinkProvider(),
    this.opener = openInExternalBrowser,
    this.safety = const ShoppingSafetyService(),
  });

  final RetailerLinkProvider provider;
  final UrlOpener opener;
  final ShoppingSafetyService safety;

  RetailerLink linkFor(Retailer retailer, ShoppingSearchQuery query) =>
      retailer.supportsSearch && !query.isEmpty
          ? provider.searchLink(retailer, query)
          : provider.homeLink(retailer);

  /// `true` when the browser accepted the link. Re-checks the URL right
  /// before opening it.
  Future<bool> open(RetailerLink link) async {
    if (!safety.isSafeRetailerUri(link.uri)) return false;
    try {
      return await opener(link.uri);
    } catch (_) {
      return false;
    }
  }
}

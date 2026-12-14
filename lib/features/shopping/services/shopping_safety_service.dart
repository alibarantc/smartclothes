import 'package:smartclothes/features/shopping/data/retailer_catalog.dart';

/// Guards everything that leaves the app towards a retailer.
class ShoppingSafetyService {
  const ShoppingSafetyService();

  /// Hosts the app may open: exactly the catalog's official domains.
  static final Set<String> allowedHosts = {
    for (final retailer in retailerCatalog)
      if (retailer.isEnabled) retailer.officialDomain,
  };

  /// HTTPS, allowlisted host, default port, no credentials, no fragment.
  bool isSafeRetailerUri(Uri uri) =>
      uri.scheme == 'https' &&
      allowedHosts.contains(uri.host) &&
      !uri.hasPort &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment;

  static final RegExp _email = RegExp(r'\S+@\S+\.\S+');
  static final RegExp _url =
      RegExp(r'(https?:|www\.|://)', caseSensitive: false);
  static final RegExp _coordinates =
      RegExp(r'-?\d{1,3}\.\d{3,}\s*,\s*-?\d{1,3}\.\d{3,}');

  /// Search text must not carry personal data or a URL. [privateValues]
  /// are the user's own identifiers (UID, e-mail, name, garment IDs…).
  bool isSafeSearchText(String text,
      {Iterable<String> privateValues = const []}) {
    if (text.trim().isEmpty) return false;
    if (_email.hasMatch(text) ||
        _url.hasMatch(text) ||
        _coordinates.hasMatch(text)) {
      return false;
    }
    final lower = text.toLowerCase();
    for (final value in privateValues) {
      final v = value.trim().toLowerCase();
      if (v.length >= 4 && lower.contains(v)) return false;
    }
    return true;
  }
}

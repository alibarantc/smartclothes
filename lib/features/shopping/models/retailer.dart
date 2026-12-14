import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

enum RetailerKind { marketplace, fashion, sports }

/// How the app may send the user to a retailer.
enum RetailerLinkMode {
  /// A search page whose URL format was verified (see docs).
  verifiedSearch,

  /// Search URL could not be verified: only the official home page is
  /// opened, and the search text can be copied.
  homepageOnly,
}

/// One retailer in the central catalog. Text only: no logos, no claim of a
/// partnership.
class Retailer {
  const Retailer({
    required this.id,
    required this.displayName,
    required this.kind,
    required this.officialDomain,
    required this.homePath,
    required this.linkMode,
    required this.verificationNote,
    required this.sortOrder,
    this.searchPath,
    this.searchQueryParameter,
    this.supportedCategories = const <ClothingCategory>{
      ClothingCategory.tops,
      ClothingCategory.bottoms,
      ClothingCategory.outerwear,
      ClothingCategory.dresses,
      ClothingCategory.shoes,
      ClothingCategory.accessories,
    },
    this.supportedCountryCodes = const <String>{'TR'},
    this.supportsPriceFilter = false,
    this.supportsColorFilter = false,
    this.supportsSizeFilter = false,
    this.isEnabled = true,
  });

  final String id;
  final String displayName;
  final RetailerKind kind;

  /// Exact host, e.g. `www.trendyol.com` (also the allowlist entry).
  final String officialDomain;

  /// Path of the official home page, e.g. `/` or `/tr/`.
  final String homePath;
  final RetailerLinkMode linkMode;

  /// Search page path and the query parameter that carries the text. Only
  /// set when [linkMode] is [RetailerLinkMode.verifiedSearch].
  final String? searchPath;
  final String? searchQueryParameter;

  /// Where the URL format comes from (kept for maintenance).
  final String verificationNote;
  final Set<ClothingCategory> supportedCategories;
  final Set<String> supportedCountryCodes;

  /// No filter was verified for any retailer: these stay `false` until a
  /// documented parameter exists.
  final bool supportsPriceFilter;
  final bool supportsColorFilter;
  final bool supportsSizeFilter;
  final bool isEnabled;
  final int sortOrder;

  bool get supportsSearch =>
      linkMode == RetailerLinkMode.verifiedSearch &&
      searchPath != null &&
      searchQueryParameter != null;

  bool supports(ClothingCategory category) =>
      supportedCategories.contains(category);
}

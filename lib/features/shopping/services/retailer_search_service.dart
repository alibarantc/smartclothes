import 'package:smartclothes/features/shopping/data/retailer_catalog.dart';
import 'package:smartclothes/features/shopping/models/retailer.dart';
import 'package:smartclothes/features/shopping/models/shopping_preferences.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Which retailers to show for a garment. Order: the user's favourites
/// first, then the catalog order. Commercial terms never affect it.
class RetailerSearchService {
  const RetailerSearchService();

  List<Retailer> retailersFor(
    ClothingCategory? category, {
    ShoppingPreferences preferences = const ShoppingPreferences(),
    String countryCode = 'TR',
  }) {
    final favourites = preferences.preferredRetailerIds;
    final list = [
      for (final retailer in retailerCatalog)
        if (retailer.isEnabled &&
            retailer.supportedCountryCodes.contains(countryCode) &&
            (category == null || retailer.supports(category)))
          retailer,
    ]..sort((a, b) {
        final fa = favourites.indexOf(a.id);
        final fb = favourites.indexOf(b.id);
        if (fa != fb) {
          if (fa == -1) return 1;
          if (fb == -1) return -1;
          return fa.compareTo(fb);
        }
        return a.sortOrder.compareTo(b.sortOrder);
      });
    return list;
  }
}

import 'package:smartclothes/features/shopping/models/shopping_preferences.dart';
import 'package:smartclothes/features/shopping/models/shopping_search_query.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Turkish product search text from a Stil Kutusu template and the user's
/// explicit choices. Only facts present in the template or the
/// preferences are used: no fabric, gender or other guesses.
class ShoppingQueryBuilder {
  const ShoppingQueryBuilder();

  /// Generic product word per garment kind (what stores call it).
  static const Map<GarmentKind, String> _kindWords = {
    GarmentKind.tshirt: 'tişört',
    GarmentKind.shirt: 'gömlek',
    GarmentKind.polo: 'polo yaka tişört',
    GarmentKind.sweatshirt: 'sweatshirt',
    GarmentKind.sweater: 'kazak',
    GarmentKind.jeans: 'jean pantolon',
    GarmentKind.trousers: 'pantolon',
    GarmentKind.chino: 'chino pantolon',
    GarmentKind.shorts: 'şort',
    GarmentKind.skirt: 'etek',
    GarmentKind.coat: 'mont',
    GarmentKind.jacket: 'ceket',
    GarmentKind.blazer: 'blazer ceket',
    GarmentKind.raincoat: 'yağmurluk',
    GarmentKind.cardigan: 'hırka',
    GarmentKind.sneakers: 'sneaker',
    GarmentKind.boots: 'bot',
    GarmentKind.loafers: 'loafer',
    GarmentKind.classicShoes: 'klasik ayakkabı',
    GarmentKind.sandals: 'sandalet',
    GarmentKind.dress: 'elbise',
    GarmentKind.belt: 'kemer',
    GarmentKind.scarf: 'şal',
    GarmentKind.bag: 'çanta',
    GarmentKind.beanie: 'bere',
  };

  /// Builds the text; the template name already holds color and kind
  /// ("Beyaz basic tişört"), so only verified extras are appended.
  ShoppingSearchQuery forTemplate(
    ClothingTemplate template, {
    ShoppingPreferences preferences = const ShoppingPreferences(),
    String? brand,
  }) {
    final words = <String>[
      if (brand != null && brand.trim().isNotEmpty) brand,
      preferences.department.searchWord ?? '',
      template.name,
      if (template.isWaterproof == true &&
          template.category == ClothingCategory.outerwear)
        'su geçirmez',
      if (_wantsFit(template) && preferences.fit != null)
        preferences.fit!.searchWord,
    ];
    return ShoppingSearchQuery(normalize(words.join(' ')));
  }

  /// For a manual list item: its own words plus explicit preferences.
  ShoppingSearchQuery forText(
    String text, {
    ShoppingPreferences preferences = const ShoppingPreferences(),
    String? brand,
    String? color,
  }) {
    final words = <String>[
      if (brand != null && brand.trim().isNotEmpty) brand,
      preferences.department.searchWord ?? '',
      if (color != null) color,
      text,
    ];
    return ShoppingSearchQuery(normalize(words.join(' ')));
  }

  /// Generic word for a kind (used in tests and manual items).
  static String? kindWord(GarmentKind kind) => _kindWords[kind];

  static bool _wantsFit(ClothingTemplate t) =>
      t.category == ClothingCategory.tops ||
      t.category == ClothingCategory.bottoms;

  /// Trims, collapses spaces, removes control characters and repeated
  /// words (case-insensitive, Turkish-aware), and caps the length on a
  /// word boundary. Returns an empty string for unusable input.
  static String normalize(String input) {
    final cleaned = input
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F<>{}\[\]\\^`|]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final seen = <String>{};
    final words = <String>[];
    for (final word in cleaned.split(' ')) {
      if (word.isEmpty) continue;
      if (!seen.add(normalizeTurkish(word))) continue;
      words.add(word);
    }
    var result = '';
    for (final word in words) {
      final next = result.isEmpty ? word : '$result $word';
      if (next.length > ShoppingSearchQuery.maxLength) break;
      result = next;
    }
    return result;
  }
}

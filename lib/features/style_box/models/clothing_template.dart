import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Broad color groups used to compare free-text Turkish color names.
enum ColorFamily {
  lightNeutral, // beyaz, krem, ekru
  darkNeutral, // siyah, antrasit, kömür, füme
  gray,
  earth, // bej, kum, taş, camel, kahverengi
  blue, // mavi, lacivert, indigo, kot
  green,
  red,
  yellow,
  pink,
}

extension ColorFamilyDetails on ColorFamily {
  String get label => switch (this) {
        ColorFamily.lightNeutral => 'Açık nötr',
        ColorFamily.darkNeutral => 'Koyu nötr',
        ColorFamily.gray => 'Gri tonlar',
        ColorFamily.earth => 'Toprak tonları',
        ColorFamily.blue => 'Mavi tonlar',
        ColorFamily.green => 'Yeşil tonlar',
        ColorFamily.red => 'Kırmızı tonlar',
        ColorFamily.yellow => 'Sarı / turuncu',
        ColorFamily.pink => 'Pembe / mor',
      };

  bool get isNeutral => switch (this) {
        ColorFamily.lightNeutral ||
        ColorFamily.darkNeutral ||
        ColorFamily.gray ||
        ColorFamily.earth =>
          true,
        _ => false,
      };
}

const Map<String, ColorFamily> _colorWords = {
  'beyaz': ColorFamily.lightNeutral,
  'krem': ColorFamily.lightNeutral,
  'ekru': ColorFamily.lightNeutral,
  'kırık beyaz': ColorFamily.lightNeutral,
  'siyah': ColorFamily.darkNeutral,
  'antrasit': ColorFamily.darkNeutral,
  'kömür': ColorFamily.darkNeutral,
  'füme': ColorFamily.darkNeutral,
  'gri': ColorFamily.gray,
  'grafit': ColorFamily.gray,
  'bej': ColorFamily.earth,
  'kum': ColorFamily.earth,
  'taş': ColorFamily.earth,
  'camel': ColorFamily.earth,
  'kahverengi': ColorFamily.earth,
  'kahve': ColorFamily.earth,
  'taba': ColorFamily.earth,
  'konyak': ColorFamily.earth,
  'vizon': ColorFamily.earth,
  'lacivert': ColorFamily.blue,
  'mavi': ColorFamily.blue,
  'indigo': ColorFamily.blue,
  'kot': ColorFamily.blue,
  'denim': ColorFamily.blue,
  'turkuaz': ColorFamily.blue,
  'yeşil': ColorFamily.green,
  'haki': ColorFamily.green,
  'zeytin': ColorFamily.green,
  'adaçayı': ColorFamily.green,
  'mint': ColorFamily.green,
  'kırmızı': ColorFamily.red,
  'bordo': ColorFamily.red,
  'kiremit': ColorFamily.red,
  'sarı': ColorFamily.yellow,
  'turuncu': ColorFamily.yellow,
  'hardal': ColorFamily.yellow,
  'pembe': ColorFamily.pink,
  'mor': ColorFamily.pink,
  'lila': ColorFamily.pink,
  'fuşya': ColorFamily.pink,
};

/// Lower-cases Turkish text correctly (İ → i, I → ı).
String normalizeTurkish(String value) =>
    value.trim().replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

/// Family of a free-text color, or `null` when the word is unknown (never
/// guessed). The longest matching word wins ("açık mavi" → blue).
ColorFamily? colorFamilyOf(String color) {
  final text = normalizeTurkish(color);
  if (text.isEmpty) return null;
  ColorFamily? best;
  var bestLength = 0;
  for (final entry in _colorWords.entries) {
    if (text.contains(entry.key) && entry.key.length > bestLength) {
      best = entry.value;
      bestLength = entry.key.length;
    }
  }
  return best;
}

/// What a garment is for. Two garments of the same category but a different
/// kind (a T-shirt and a sweater) are not alternatives to each other.
enum GarmentKind {
  tshirt,
  shirt,
  polo,
  sweatshirt,
  sweater,
  jeans,
  trousers,
  chino,
  shorts,
  skirt,
  coat,
  jacket,
  blazer,
  raincoat,
  cardigan,
  sneakers,
  boots,
  loafers,
  classicShoes,
  sandals,
  dress,
  belt,
  scarf,
  bag,
  beanie,
}

const Map<ClothingSubtype, GarmentKind> _subtypeKinds = {
  ClothingSubtype.tshirt: GarmentKind.tshirt,
  ClothingSubtype.shirt: GarmentKind.shirt,
  ClothingSubtype.sweater: GarmentKind.sweater,
  ClothingSubtype.sweatshirt: GarmentKind.sweatshirt,
  ClothingSubtype.coat: GarmentKind.coat,
  ClothingSubtype.jacket: GarmentKind.jacket,
  ClothingSubtype.raincoat: GarmentKind.raincoat,
  ClothingSubtype.boots: GarmentKind.boots,
  ClothingSubtype.sneakers: GarmentKind.sneakers,
  ClothingSubtype.sandals: GarmentKind.sandals,
  ClothingSubtype.classicShoes: GarmentKind.classicShoes,
};

/// Name keywords per category; first match wins, so specific words first.
const Map<ClothingCategory, List<(String, GarmentKind)>> _nameKinds = {
  ClothingCategory.tops: [
    ('sweatshirt', GarmentKind.sweatshirt),
    ('hoodie', GarmentKind.sweatshirt),
    ('kapüşon', GarmentKind.sweatshirt),
    ('polo', GarmentKind.polo),
    ('tişört', GarmentKind.tshirt),
    ('tisort', GarmentKind.tshirt),
    ('t-shirt', GarmentKind.tshirt),
    ('gömlek', GarmentKind.shirt),
    ('bluz', GarmentKind.shirt),
    ('kazak', GarmentKind.sweater),
    ('triko', GarmentKind.sweater),
    ('süveter', GarmentKind.sweater),
  ],
  ClothingCategory.bottoms: [
    ('etek', GarmentKind.skirt),
    ('şort', GarmentKind.shorts),
    ('chino', GarmentKind.chino),
    ('jean', GarmentKind.jeans),
    ('kot', GarmentKind.jeans),
    ('denim', GarmentKind.jeans),
    ('pantolon', GarmentKind.trousers),
  ],
  ClothingCategory.outerwear: [
    ('yağmurluk', GarmentKind.raincoat),
    ('blazer', GarmentKind.blazer),
    ('hırka', GarmentKind.cardigan),
    ('trençkot', GarmentKind.coat),
    ('kaban', GarmentKind.coat),
    ('palto', GarmentKind.coat),
    ('mont', GarmentKind.coat),
    ('ceket', GarmentKind.jacket),
  ],
  ClothingCategory.shoes: [
    ('sneaker', GarmentKind.sneakers),
    ('spor ayakkabı', GarmentKind.sneakers),
    ('bot', GarmentKind.boots),
    ('çizme', GarmentKind.boots),
    ('loafer', GarmentKind.loafers),
    ('sandalet', GarmentKind.sandals),
    ('terlik', GarmentKind.sandals),
    ('klasik', GarmentKind.classicShoes),
    ('oxford', GarmentKind.classicShoes),
  ],
  ClothingCategory.dresses: [('elbise', GarmentKind.dress)],
  ClothingCategory.accessories: [
    ('kemer', GarmentKind.belt),
    ('şal', GarmentKind.scarf),
    ('atkı', GarmentKind.scarf),
    ('çanta', GarmentKind.bag),
    ('bere', GarmentKind.beanie),
  ],
};

/// Kind of a real garment from its subtype, else its name; `null` when
/// unknown (no guess).
GarmentKind? kindOf(ClothingItem item) {
  final subtype = item.validSubtype;
  if (subtype != null) return _subtypeKinds[subtype];
  final name = normalizeTurkish(item.name);
  final words = _nameKinds[item.category] ?? const <(String, GarmentKind)>[];
  for (final (word, kind) in words) {
    if (name.contains(word)) return kind;
  }
  if (item.category == ClothingCategory.dresses) return GarmentKind.dress;
  return null;
}

/// Whether [item] is a skirt (bottoms named "etek").
bool isSkirt(ClothingItem item) => kindOf(item) == GarmentKind.skirt;

/// A generic garment idea from the local catalog. It is NOT a product: no
/// brand, price, stock or shop. It never becomes a wardrobe item unless the
/// user adds a real garment through the editor.
class ClothingTemplate {
  const ClothingTemplate({
    required this.id,
    required this.name,
    required this.category,
    required this.kind,
    required this.color,
    required this.colorFamily,
    required this.colorValue,
    required this.description,
    this.subtype,
    this.styles = const <ClothingStyle>{},
    this.seasons = const <ClothingSeason>{},
    this.occasions = const <ClothingOccasion>{},
    this.warmthLevel,
    this.isWaterproof,
    this.isWindproof,
    this.isBreathable,
  });

  /// Stable ID (persisted in wishlist and feedback).
  final String id;
  final String name;
  final ClothingCategory category;
  final GarmentKind kind;
  final ClothingSubtype? subtype;
  final String color;
  final ColorFamily colorFamily;

  /// ARGB swatch for the color dot (local, no image).
  final int colorValue;
  final Set<ClothingStyle> styles;
  final Set<ClothingSeason> seasons;
  final Set<ClothingOccasion> occasions;
  final int? warmthLevel;
  final bool? isWaterproof;
  final bool? isWindproof;
  final bool? isBreathable;
  final String description;

  /// Dresses and skirts are only suggested to users who already wear them
  /// or switched them on (never inferred from name or looks).
  bool get isDressOrSkirt =>
      category == ClothingCategory.dresses || kind == GarmentKind.skirt;

  bool get isNeutral => OutfitRecommendationService.isNeutralColor(color);

  /// Prefix that marks in-memory candidates; such IDs are never stored.
  static const String virtualIdPrefix = 'stylebox-candidate:';

  /// In-memory stand-in used only for calculations and previews.
  ClothingItem asVirtualItem(String ownerId) => ClothingItem(
        id: '$virtualIdPrefix$id',
        ownerId: ownerId,
        name: name,
        category: category,
        color: color,
        seasons: seasons,
        occasions: occasions,
        styles: styles,
        subtype: subtype,
        warmthLevel: warmthLevel,
        isWaterproof: isWaterproof,
        isWindproof: isWindproof,
        isBreathable: isBreathable,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

  /// Editor prefill for "Kıyafet olarak ekle" (the user still saves).
  ClothingItem asPrefill(String ownerId) => ClothingItem(
        id: '',
        ownerId: ownerId,
        name: name,
        category: category,
        color: color,
        seasons: seasons,
        occasions: occasions,
        styles: styles,
        subtype: subtype,
        warmthLevel: warmthLevel,
        isWaterproof: isWaterproof,
        isWindproof: isWindproof,
        isBreathable: isBreathable,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

  static bool isVirtualId(String id) => id.startsWith(virtualIdPrefix);
}

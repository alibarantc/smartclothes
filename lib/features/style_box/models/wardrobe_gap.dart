import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// What kind of need a gap describes.
enum GapKind { category, color, season, occasion, weather, style }

/// How much a gap matters. Critical gaps block basic outfits.
enum GapSeverity { critical, important, minor }

/// A lasting wardrobe need found in the user's real garments (clean and
/// dirty both count as owned). Every gap carries the evidence it is based
/// on and the catalog templates that would close it.
class WardrobeGap {
  const WardrobeGap({
    required this.id,
    required this.kind,
    required this.severity,
    required this.title,
    required this.evidence,
    required this.templateIds,
  });

  /// Stable identifier, e.g. `category-shoes` or `weather-rain`.
  final String id;
  final GapKind kind;
  final GapSeverity severity;

  /// Short Turkish title ("Ayakkabı eksik").
  final String title;

  /// Why: built from counts of the user's garments.
  final String evidence;

  /// Templates that would address this gap.
  final Set<String> templateIds;
}

/// A temporary shortage caused only by laundry: the garment is owned but
/// dirty. Never turned into a "buy" suggestion.
class LaundryGap {
  const LaundryGap({
    required this.item,
    required this.outfitsWhenClean,
  });

  final ClothingItem item;

  /// New base outfits (with the currently clean garments) once washed.
  final int outfitsWhenClean;

  String get message => outfitsWhenClean > 0
      ? '${item.name} şu anda kirli. Temizlendiğinde $outfitsWhenClean '
          'farklı kombin oluşturabilirsin.'
      : '${item.name} şu anda kirli.';
}

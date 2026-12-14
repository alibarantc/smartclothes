import 'package:smartclothes/features/outfits/services/weather_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// One ephemeral suggestion made entirely of garments owned by the user.
/// No new wardrobe items or downloaded product photos are generated.
class SuggestedOutfit {
  const SuggestedOutfit({
    required this.id,
    required this.items,
    required this.score,
    required this.reasons,
    this.weatherScore = 0,
    this.weatherSignals = const <WeatherSignal>{},
    this.usageScore = 0,
  });

  /// Stable combination key of the original wardrobe garment ids.
  final String id;
  final List<ClothingItem> items;
  final int score;
  final List<String> reasons;

  /// Weather part of [score]; 0 when no weather data was used.
  final int weatherScore;

  /// Weather facts behind the weather reasons in [reasons].
  final Set<WeatherSignal> weatherSignals;

  /// Wear-history part of [score]; 0 without history.
  final int usageScore;

  /// The best available pieces still do not suit today's weather.
  bool get isWeatherCompromise => weatherScore < 0;
}

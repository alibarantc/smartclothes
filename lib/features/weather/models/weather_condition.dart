import 'package:flutter/material.dart';

/// Simplified weather groups derived from WMO weather interpretation codes
/// returned by Open-Meteo (`weather_code`).
enum WeatherCondition {
  clear,
  partlyCloudy,
  cloudy,
  fog,
  rain,
  snow,
  thunderstorm,
  unknown;

  /// Maps a WMO code to a group. Unknown or missing codes stay [unknown]
  /// instead of being guessed.
  static WeatherCondition fromWmoCode(int? code) {
    if (code == null) return WeatherCondition.unknown;
    if (code == 0 || code == 1) return WeatherCondition.clear;
    if (code == 2) return WeatherCondition.partlyCloudy;
    if (code == 3) return WeatherCondition.cloudy;
    if (code == 45 || code == 48) return WeatherCondition.fog;
    if ((code >= 51 && code <= 57) ||
        (code >= 61 && code <= 67) ||
        (code >= 80 && code <= 82)) {
      return WeatherCondition.rain;
    }
    if ((code >= 71 && code <= 77) || code == 85 || code == 86) {
      return WeatherCondition.snow;
    }
    if (code == 95 || code == 96 || code == 97 || code == 99) {
      return WeatherCondition.thunderstorm;
    }
    return WeatherCondition.unknown;
  }

  /// Short Turkish label used in the UI.
  String get label => switch (this) {
        WeatherCondition.clear => 'Güneşli',
        WeatherCondition.partlyCloudy => 'Parçalı bulutlu',
        WeatherCondition.cloudy => 'Bulutlu',
        WeatherCondition.fog => 'Sisli',
        WeatherCondition.rain => 'Yağmurlu',
        WeatherCondition.snow => 'Karlı',
        WeatherCondition.thunderstorm => 'Fırtınalı',
        WeatherCondition.unknown => 'Bilinmiyor',
      };

  IconData get icon => switch (this) {
        WeatherCondition.clear => Icons.wb_sunny_outlined,
        WeatherCondition.partlyCloudy => Icons.wb_cloudy_outlined,
        WeatherCondition.cloudy => Icons.cloud_outlined,
        WeatherCondition.fog => Icons.blur_on,
        WeatherCondition.rain => Icons.umbrella_outlined,
        WeatherCondition.snow => Icons.ac_unit,
        WeatherCondition.thunderstorm => Icons.flash_on_outlined,
        WeatherCondition.unknown => Icons.help_outline,
      };

  /// Thunderstorms bring rain, so they count as wet weather for clothing.
  bool get isWet =>
      this == WeatherCondition.rain || this == WeatherCondition.thunderstorm;

  bool get isSnowy => this == WeatherCondition.snow;
}

/// Detailed Turkish description for a single WMO code.
String describeWeatherCode(int? code) {
  switch (code) {
    case 0:
      return 'Açık ve güneşli';
    case 1:
      return 'Çoğunlukla açık';
    case 2:
      return 'Parçalı bulutlu';
    case 3:
      return 'Kapalı / bulutlu';
    case 45:
      return 'Sisli';
    case 48:
      return 'Kırağılı sis';
    case 51:
      return 'Hafif çisenti';
    case 53:
      return 'Orta şiddetli çisenti';
    case 55:
      return 'Yoğun çisenti';
    case 56:
      return 'Hafif donan çisenti';
    case 57:
      return 'Yoğun donan çisenti';
    case 61:
      return 'Hafif yağmur';
    case 63:
      return 'Orta şiddetli yağmur';
    case 65:
      return 'Şiddetli yağmur';
    case 66:
      return 'Hafif donan yağmur';
    case 67:
      return 'Şiddetli donan yağmur';
    case 71:
      return 'Hafif kar yağışı';
    case 73:
      return 'Orta şiddetli kar yağışı';
    case 75:
      return 'Yoğun kar yağışı';
    case 77:
      return 'Kar taneleri';
    case 80:
      return 'Hafif sağanak yağmur';
    case 81:
      return 'Orta şiddetli sağanak yağmur';
    case 82:
      return 'Çok şiddetli sağanak yağmur';
    case 85:
      return 'Hafif kar sağanağı';
    case 86:
      return 'Yoğun kar sağanağı';
    case 95:
      return 'Gök gürültülü fırtına';
    case 96:
      return 'Hafif dolulu fırtına';
    case 97:
      return 'Şiddetli gök gürültülü fırtına';
    case 99:
      return 'Şiddetli dolulu fırtına';
    default:
      return WeatherCondition.fromWmoCode(code).label;
  }
}

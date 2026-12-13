import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/weather/models/weather_location.dart';

/// How the user wants their weather location to be determined.
enum WeatherLocationMode {
  /// The user has not chosen yet. No weather is shown and no default city or
  /// temperature is invented.
  none,

  /// Use the device position while the app is open.
  device,

  /// Use a manually selected city.
  manual,
}

class WeatherLocationPreference {
  const WeatherLocationPreference({required this.mode, this.city});

  static const WeatherLocationPreference none =
      WeatherLocationPreference(mode: WeatherLocationMode.none);

  final WeatherLocationMode mode;

  /// Only set for [WeatherLocationMode.manual].
  final WeatherLocation? city;
}

/// Persists the location choice per account identity (Firebase UID, `demo`
/// or `guest`), so different accounts on one device never share a city.
///
/// Only the mode and a manually selected city are stored. Device
/// coordinates are never written.
class WeatherLocationStore {
  const WeatherLocationStore();

  String _prefix(String identity) =>
      'smartclothes.weather.v1.${Uri.encodeComponent(identity)}';

  String modeKey(String identity) => '${_prefix(identity)}.mode';
  String cityKey(String identity) => '${_prefix(identity)}.city';

  Future<WeatherLocationPreference> load(String identity) async {
    final storage = await SharedPreferences.getInstance();
    final mode = storage.getString(modeKey(identity));
    if (mode == WeatherLocationMode.device.name) {
      return const WeatherLocationPreference(mode: WeatherLocationMode.device);
    }
    if (mode == WeatherLocationMode.manual.name) {
      final raw = storage.getString(cityKey(identity));
      WeatherLocation? city;
      if (raw != null) {
        try {
          city = WeatherLocation.tryFromJson(jsonDecode(raw));
        } on FormatException {
          city = null;
        }
      }
      if (city != null) {
        return WeatherLocationPreference(
          mode: WeatherLocationMode.manual,
          city: city,
        );
      }
    }
    return WeatherLocationPreference.none;
  }

  Future<void> saveDevice(String identity) async {
    final storage = await SharedPreferences.getInstance();
    await storage.setString(modeKey(identity), WeatherLocationMode.device.name);
    await storage.remove(cityKey(identity));
  }

  Future<void> saveManual(String identity, WeatherLocation city) async {
    final storage = await SharedPreferences.getInstance();
    await storage.setString(cityKey(identity), jsonEncode(city.toJson()));
    await storage.setString(modeKey(identity), WeatherLocationMode.manual.name);
  }

  Future<void> clear(String identity) async {
    final storage = await SharedPreferences.getInstance();
    await storage.remove(modeKey(identity));
    await storage.remove(cityKey(identity));
  }
}

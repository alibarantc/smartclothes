/// A place to fetch weather for: either the device's current position or a
/// city the user picked manually.
///
/// Device coordinates are kept in memory only. They are never written to
/// storage or logs; see [cacheKey] and [toJson].
class WeatherLocation {
  const WeatherLocation({
    required this.latitude,
    required this.longitude,
    this.name,
    this.admin1,
    this.country,
    this.countryCode,
    this.isDeviceLocation = false,
  });

  const WeatherLocation.device({
    required this.latitude,
    required this.longitude,
  })  : name = null,
        admin1 = null,
        country = null,
        countryCode = null,
        isDeviceLocation = true;

  final double latitude;
  final double longitude;
  final String? name;

  /// First-level administrative area (il / eyalet / bölge).
  final String? admin1;
  final String? country;
  final String? countryCode;
  final bool isDeviceLocation;

  /// Short label for the weather card.
  String get label {
    if (isDeviceLocation) return 'Mevcut konum';
    return name ?? 'Seçilen şehir';
  }

  /// Region and country, used to tell same-named cities apart.
  String get detail {
    final parts = <String>[
      if (admin1 != null && admin1!.isNotEmpty && admin1 != name) admin1!,
      if (country != null && country!.isNotEmpty) country!,
    ];
    return parts.join(', ');
  }

  String get fullLabel => detail.isEmpty ? label : '$label, $detail';

  /// Coordinates rounded to ~1 km for API requests. Weather models have a
  /// coarser grid, so this loses no accuracy but sends less detail.
  double get requestLatitude => _round(latitude, 2);
  double get requestLongitude => _round(longitude, 2);

  /// Key used to decide whether a cached forecast belongs to this place.
  ///
  /// Device positions are rounded to one decimal (~11 km) so that the stored
  /// key never reveals a precise position. A move of that size counts as a
  /// location change and invalidates the cache.
  String get cacheKey {
    if (isDeviceLocation) {
      return 'device:${_round(latitude, 1).toStringAsFixed(1)},'
          '${_round(longitude, 1).toStringAsFixed(1)}';
    }
    return 'city:${latitude.toStringAsFixed(3)},'
        '${longitude.toStringAsFixed(3)}';
  }

  /// Only manually selected (public) city locations are serialisable.
  Map<String, dynamic> toJson() {
    if (isDeviceLocation) {
      throw StateError('Device locations must not be persisted');
    }
    return {
      'latitude': latitude,
      'longitude': longitude,
      'name': name,
      'admin1': admin1,
      'country': country,
      'countryCode': countryCode,
    };
  }

  /// Returns `null` for malformed records instead of throwing, so a corrupt
  /// preference never blocks the app.
  static WeatherLocation? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final latitude = json['latitude'];
    final longitude = json['longitude'];
    final name = json['name'];
    if (latitude is! num ||
        longitude is! num ||
        !latitude.toDouble().isFinite ||
        !longitude.toDouble().isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180 ||
        name is! String ||
        name.trim().isEmpty) {
      return null;
    }
    String? text(Object? value) =>
        value is String && value.trim().isNotEmpty ? value : null;
    return WeatherLocation(
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      name: name,
      admin1: text(json['admin1']),
      country: text(json['country']),
      countryCode: text(json['countryCode']),
    );
  }

  static double _round(double value, int digits) =>
      double.parse(value.toStringAsFixed(digits));

  @override
  bool operator ==(Object other) =>
      other is WeatherLocation &&
      other.isDeviceLocation == isDeviceLocation &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.name == name &&
      other.admin1 == admin1 &&
      other.country == country;

  @override
  int get hashCode =>
      Object.hash(isDeviceLocation, latitude, longitude, name, admin1, country);
}

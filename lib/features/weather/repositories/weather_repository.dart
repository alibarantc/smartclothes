import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartclothes/features/weather/models/weather_location.dart';
import 'package:smartclothes/features/weather/models/weather_model.dart';
import 'package:smartclothes/features/weather/services/weather_service.dart';

/// Weather plus where it came from.
class WeatherResult {
  const WeatherResult({
    required this.weather,
    required this.location,
    this.fromCache = false,
    this.isOffline = false,
  });

  final WeatherModel weather;
  final WeatherLocation location;

  /// Served from the local cache instead of a new request.
  final bool fromCache;

  /// A refresh failed because of connectivity, so the last successful data
  /// for the same place is shown instead.
  final bool isOffline;
}

/// One cached forecast per identity. Stores the location key (rounded for
/// device positions) and the weather values, never precise coordinates.
class WeatherCacheEntry {
  const WeatherCacheEntry({required this.locationKey, required this.weather});

  final String locationKey;
  final WeatherModel weather;
}

class WeatherCache {
  const WeatherCache();

  String storageKey(String identity) =>
      'smartclothes.weather.v1.${Uri.encodeComponent(identity)}.cache';

  Future<WeatherCacheEntry?> read(String identity) async {
    final storage = await SharedPreferences.getInstance();
    final raw = storage.getString(storageKey(identity));
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final locationKey = decoded['locationKey'];
      if (locationKey is! String || locationKey.isEmpty) return null;
      return WeatherCacheEntry(
        locationKey: locationKey,
        weather: WeatherModel.fromCacheJson(decoded['weather']),
      );
    } on FormatException {
      return null;
    } on WeatherDataException {
      return null;
    }
  }

  Future<void> write(String identity, WeatherCacheEntry entry) async {
    final storage = await SharedPreferences.getInstance();
    await storage.setString(
      storageKey(identity),
      jsonEncode({
        'locationKey': entry.locationKey,
        'weather': entry.weather.toCacheJson(),
      }),
    );
  }

  Future<void> clear(String identity) async {
    final storage = await SharedPreferences.getInstance();
    await storage.remove(storageKey(identity));
  }
}

/// Combines the API client with a 30-minute cache and offline fallback.
///
/// * A fresh cache entry for the same place is returned without a request.
/// * A different place (or forced refresh) always triggers a request.
/// * Identical concurrent requests share one in-flight future.
/// * Only the most recently requested place is written to the cache.
/// * When the network fails, the last data for the same place is returned
///   with [WeatherResult.isOffline] set.
class WeatherRepository {
  WeatherRepository({
    required WeatherService service,
    WeatherCache cache = const WeatherCache(),
    DateTime Function()? clock,
    this.cacheTtl = defaultCacheTtl,
  })  : _service = service,
        _cache = cache,
        _clock = clock ?? DateTime.now;

  static const Duration defaultCacheTtl = Duration(minutes: 30);

  final WeatherService _service;
  final WeatherCache _cache;
  final DateTime Function() _clock;
  final Duration cacheTtl;
  final Map<String, Future<WeatherResult>> _inFlight =
      <String, Future<WeatherResult>>{};

  /// Most recently requested place per identity. Only an answer for this
  /// place may be written to the (single-entry) cache, so a slow response
  /// for an older city cannot replace the newer city's entry.
  final Map<String, String> _latestLocationKey = <String, String>{};

  Future<WeatherResult> getWeather({
    required String identity,
    required WeatherLocation location,
    bool forceRefresh = false,
  }) {
    // A request already running for the same identity and place is fresh
    // data in the making, so it is shared even by a forced refresh.
    final key = '$identity|${location.cacheKey}';
    _latestLocationKey[identity] = location.cacheKey;
    final pending = _inFlight[key];
    if (pending != null) return pending;
    final future = _load(identity, location, forceRefresh);
    _inFlight[key] = future;
    // Remove the entry whatever the outcome; errors still reach callers.
    future.then<void>(
      (_) {
        _inFlight.remove(key);
      },
      onError: (Object _) {
        _inFlight.remove(key);
      },
    );
    return future;
  }

  Future<WeatherResult> _load(
    String identity,
    WeatherLocation location,
    bool forceRefresh,
  ) async {
    final cached = await _cache.read(identity);
    // Data cached for another place is never used, not even offline.
    final cachedWeather =
        cached != null && cached.locationKey == location.cacheKey
            ? cached.weather
            : null;
    if (!forceRefresh && cachedWeather != null && _isFresh(cachedWeather)) {
      return WeatherResult(
        weather: cachedWeather,
        location: location,
        fromCache: true,
      );
    }

    try {
      final weather = await _service.fetchCurrent(
        latitude: location.requestLatitude,
        longitude: location.requestLongitude,
      );
      if (_latestLocationKey[identity] == location.cacheKey) {
        try {
          await _cache.write(
            identity,
            WeatherCacheEntry(
              locationKey: location.cacheKey,
              weather: weather,
            ),
          );
        } catch (_) {
          // A full or unavailable cache must not hide fresh data.
        }
      }
      return WeatherResult(weather: weather, location: location);
    } on WeatherException catch (error) {
      final canFallBack = error.isConnectivityProblem ||
          (error.type == WeatherErrorType.http &&
              (error.statusCode ?? 0) >= 500);
      if (canFallBack && cachedWeather != null) {
        return WeatherResult(
          weather: cachedWeather,
          location: location,
          fromCache: true,
          isOffline: true,
        );
      }
      rethrow;
    }
  }

  bool _isFresh(WeatherModel weather) {
    final age = weather.age(_clock());
    return age >= const Duration(minutes: -10) && age < cacheTtl;
  }

  Future<void> clearCache(String identity) => _cache.clear(identity);
}
